import 'dart:async';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/experimental/persist.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/user_model.dart';
import 'package:kover/riverpod/managers/download_manager/download_manager.dart';
import 'package:kover/riverpod/managers/download_manager/download_worker.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_worker.dart';
import 'package:kover/riverpod/providers/auth.dart';
import 'package:kover/riverpod/providers/connectivity.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/settings/download_settings.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/riverpod/repository/auth_repository.dart';
import 'package:kover/riverpod/repository/database_provider.dart';
import 'package:kover/riverpod/repository/download_queue_repository.dart';
import 'package:kover/riverpod/repository/secure_storage.dart';
import 'package:kover/riverpod/repository/storage_repository.dart';
import 'package:kover/utils/cancellation_token.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import '../../utils/storage/memory_storage_adapter.dart';

@GenerateNiceMocks([
  MockSpec<AuthRepository>(),
  MockSpec<DownloadWorker>(),
  MockSpec<SyncWorker>(),
])
import 'active_work_removal_test.mocks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    provideDummy<UserModel>(const UserModel(id: 0, username: ''));
  });

  test(
    'server removal waits for in-flight sync and download before deleting storage',
    () async {
      final database = AppDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final baseStorage = MemoryStorageAdapter();
      final secureStorage = Storage<String, String>.inMemory();
      final auth = MockAuthRepository();
      when(
        auth.verifyAccount(
          url: anyNamed('url'),
          apiKey: anyNamed('apiKey'),
          customHeaders: anyNamed('customHeaders'),
          ignoreCertificateValidation: anyNamed(
            'ignoreCertificateValidation',
          ),
        ),
      ).thenAnswer((_) async => const UserModel(id: 42, username: 'user'));
      final downloadWorker = MockDownloadWorker();
      final syncWorker = MockSyncWorker();
      final connectivity = StreamController<bool>.broadcast();
      addTearDown(() {
        unawaited(connectivity.close());
      });
      var loginStatus = LoginStatus.loading;

      final container = ProviderContainer.test(
        overrides: [
          databaseProvider.overrideWithValue(database),
          baseStorageAdapterProvider.overrideWithValue(baseStorage),
          secureStorageProvider.overrideWithValue(secureStorage),
          authRepositoryProvider.overrideWithValue(auth),
          hasConnectionProvider.overrideWith((ref) => connectivity.stream),
          loginStatusProvider.overrideWith((ref) => loginStatus),
          downloadSettingsProvider.overrideWithBuild(
            (_, _) => const DownloadSettingsState(
              concurrentDownloads: 1,
              downloadCovers: false,
            ),
          ),
          downloadWorkerProvider.overrideWith((ref) async {
            ref.watch(activeAccountProvider);
            ref.watch(activeCredentialProvider);
            ref.onDispose(downloadWorker.close);
            return downloadWorker;
          }),
          syncWorkerProvider.overrideWith((ref) async {
            ref.watch(activeAccountProvider);
            ref.watch(activeCredentialProvider);
            ref.onDispose(() {
              unawaited(closeSyncWorker(syncWorker));
            });
            return syncWorker;
          }),
        ],
      );
      final connectionSub = container.listen(
        hasConnectionProvider,
        (_, _) {},
      );
      addTearDown(connectionSub.close);

      final registry = container.read(serverRegistryProvider.notifier);
      await registry.addServer(
        url: 'https://kavita.example',
        apiKey: 'key',
      );
      connectivity.add(true);
      await pumpEventQueue();
      await baseStorage.writeBytes(
        'servers/1/chapters/1/0',
        Uint8List.fromList([1, 2]),
      );

      final downloadStarted = Completer<void>();
      final downloadCompletion = Completer<void>();
      when(
        downloadWorker.downloadChapter(
          requestId: anyNamed('requestId'),
          chapterId: anyNamed('chapterId'),
        ),
      ).thenAnswer((_) {
        downloadStarted.complete();
        return downloadCompletion.future;
      });

      final syncStarted = Completer<void>();
      final syncCompletion = Completer<void>();
      final syncClose = Completer<void>();
      var syncPhaseCalls = 0;
      when(syncWorker.runPhase(any)).thenAnswer((invocation) async {
        syncPhaseCalls++;
        final phase = invocation.positionalArguments.single as SyncPhase;
        if (phase == const SyncPhase.libraries()) {
          syncStarted.complete();
          return syncCompletion.future;
        }
      });
      when(syncWorker.close()).thenAnswer((_) => syncClose.future);

      await container.read(downloadManagerProvider.future);
      final downloadManager = container.read(downloadManagerProvider.notifier);
      container.read(syncManagerProvider.notifier);

      await downloadManager.enqueue(1);
      await downloadStarted.future;
      await pumpEventQueue();

      loginStatus = LoginStatus.loggedIn;
      container.invalidate(loginStatusProvider);
      expect(container.read(loginStatusProvider), LoginStatus.loggedIn);
      await syncStarted.future;
      await pumpEventQueue();
      expect(container.read(syncManagerProvider), isA<SyncingState>());

      var removalCompleted = false;
      final removal = registry.removeServer(1).then((_) {
        removalCompleted = true;
      });
      await pumpEventQueue();

      expect(removalCompleted, isFalse);
      verify(downloadWorker.cancel(any)).called(1);
      verify(syncWorker.close()).called(1);
      expect(await baseStorage.exists('servers/1/chapters/1/0'), isTrue);

      final syncManager = container.read(syncManagerProvider.notifier);
      final phaseCallsBeforeTrigger = syncPhaseCalls;
      await syncManager.fullSync();
      syncManager.syncLibraries();
      connectivity.add(false);
      connectivity.add(true);
      await pumpEventQueue();
      expect(syncPhaseCalls, phaseCallsBeforeTrigger);

      downloadCompletion.completeError(CancellationException());
      await pumpEventQueue();
      expect(removalCompleted, isFalse);

      syncClose.complete();
      await pumpEventQueue();
      expect(removalCompleted, isFalse);

      syncCompletion.completeError(StateError('worker closed'));
      await removal;
      await pumpEventQueue();

      expect(removalCompleted, isTrue);
      expect(await baseStorage.exists('servers/1/chapters/1/0'), isFalse);
      expect(await database.select(database.servers).get(), isEmpty);
      expect(await database.select(database.users).get(), isEmpty);
      expect(
        await DownloadQueueRepository(
          storage: StorageRepository(db: database),
        ).readQueues(),
        isEmpty,
      );
      expect(container.read(activeAccountProvider), isNull);
    },
  );

  test(
    'account removal waits for in-flight download and keeps shared server files',
    () async {
      final database = AppDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final baseStorage = MemoryStorageAdapter();
      final secureStorage = Storage<String, String>.inMemory();
      final auth = MockAuthRepository();
      when(
        auth.verifyAccount(
          url: anyNamed('url'),
          apiKey: anyNamed('apiKey'),
          customHeaders: anyNamed('customHeaders'),
          ignoreCertificateValidation: anyNamed(
            'ignoreCertificateValidation',
          ),
        ),
      ).thenAnswer((invocation) async {
        final apiKey = invocation.namedArguments[#apiKey] as String;
        return apiKey == 'key'
            ? const UserModel(id: 42, username: 'alice')
            : const UserModel(id: 7, username: 'bob');
      });
      final downloadWorker = MockDownloadWorker();
      final connectivity = StreamController<bool>.broadcast();
      addTearDown(() {
        unawaited(connectivity.close());
      });

      final container = ProviderContainer.test(
        overrides: [
          databaseProvider.overrideWithValue(database),
          baseStorageAdapterProvider.overrideWithValue(baseStorage),
          secureStorageProvider.overrideWithValue(secureStorage),
          authRepositoryProvider.overrideWithValue(auth),
          hasConnectionProvider.overrideWith((ref) => connectivity.stream),
          loginStatusProvider.overrideWithValue(LoginStatus.noCredentials),
          downloadSettingsProvider.overrideWithBuild(
            (_, _) => const DownloadSettingsState(
              concurrentDownloads: 1,
              downloadCovers: false,
            ),
          ),
          downloadWorkerProvider.overrideWith((ref) async {
            ref.watch(activeAccountProvider);
            ref.watch(activeCredentialProvider);
            ref.onDispose(downloadWorker.close);
            return downloadWorker;
          }),
        ],
      );
      final connectionSub = container.listen(
        hasConnectionProvider,
        (_, _) {},
      );
      addTearDown(connectionSub.close);

      final registry = container.read(serverRegistryProvider.notifier);
      await registry.addServer(
        url: 'https://kavita.example',
        apiKey: 'key',
      );
      await registry.addAccount(serverInstanceId: 1, apiKey: 'bob-key');
      await registry.selectAccount(1);
      connectivity.add(true);
      await pumpEventQueue();
      await baseStorage.writeBytes(
        'servers/1/chapters/1/0',
        Uint8List.fromList([1, 2]),
      );

      final started = Completer<void>();
      final completion = Completer<void>();
      when(
        downloadWorker.downloadChapter(
          requestId: anyNamed('requestId'),
          chapterId: anyNamed('chapterId'),
        ),
      ).thenAnswer((_) {
        started.complete();
        return completion.future;
      });

      await container.read(downloadManagerProvider.future);
      final downloadManager = container.read(downloadManagerProvider.notifier);
      await downloadManager.enqueue(1);
      await started.future;
      await pumpEventQueue();

      var removalCompleted = false;
      final removal = registry.removeAccount(1).then((_) {
        removalCompleted = true;
      });
      await pumpEventQueue();

      expect(removalCompleted, isFalse);
      verify(downloadWorker.cancel(any)).called(1);
      expect(await baseStorage.exists('servers/1/chapters/1/0'), isTrue);

      completion.completeError(CancellationException());
      await removal;
      await pumpEventQueue();

      expect(removalCompleted, isTrue);
      expect(
        (await database.select(database.users).get()).map((row) => row.id),
        [2],
      );
      expect(await database.select(database.servers).get(), hasLength(1));
      expect(await baseStorage.exists('servers/1/chapters/1/0'), isTrue);
      expect(
        await DownloadQueueRepository(
          storage: StorageRepository(db: database),
        ).readQueues(),
        isEmpty,
      );
      final managerState = container.read(downloadManagerProvider).value;
      expect(managerState?.queues.containsKey(1), isFalse);
      expect(container.read(activeAccountProvider)?.id, 2);
    },
  );

  test(
    'removing inactive account on same server keeps active work and queue running',
    () async {
      final database = AppDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final baseStorage = MemoryStorageAdapter();
      final secureStorage = Storage<String, String>.inMemory();
      final auth = MockAuthRepository();
      when(
        auth.verifyAccount(
          url: anyNamed('url'),
          apiKey: anyNamed('apiKey'),
          customHeaders: anyNamed('customHeaders'),
          ignoreCertificateValidation: anyNamed(
            'ignoreCertificateValidation',
          ),
        ),
      ).thenAnswer((invocation) async {
        final apiKey = invocation.namedArguments[#apiKey] as String;
        return apiKey == 'alice-key'
            ? const UserModel(id: 42, username: 'alice')
            : const UserModel(id: 7, username: 'bob');
      });
      final downloadWorker = MockDownloadWorker();
      final syncWorker = MockSyncWorker();
      when(downloadWorker.close()).thenAnswer((_) async {});
      when(syncWorker.close()).thenAnswer((_) async {});
      final connectivity = StreamController<bool>.broadcast();
      addTearDown(() {
        unawaited(connectivity.close());
      });
      var loginStatus = LoginStatus.loading;

      final container = ProviderContainer.test(
        overrides: [
          databaseProvider.overrideWithValue(database),
          baseStorageAdapterProvider.overrideWithValue(baseStorage),
          secureStorageProvider.overrideWithValue(secureStorage),
          authRepositoryProvider.overrideWithValue(auth),
          hasConnectionProvider.overrideWith((ref) => connectivity.stream),
          loginStatusProvider.overrideWith((ref) => loginStatus),
          downloadSettingsProvider.overrideWithBuild(
            (_, _) => const DownloadSettingsState(
              concurrentDownloads: 1,
              downloadCovers: false,
            ),
          ),
          downloadWorkerProvider.overrideWith((ref) async {
            ref.watch(activeAccountProvider);
            ref.watch(activeCredentialProvider);
            ref.onDispose(downloadWorker.close);
            return downloadWorker;
          }),
          syncWorkerProvider.overrideWith((ref) async {
            ref.watch(activeAccountProvider);
            ref.watch(activeCredentialProvider);
            ref.onDispose(() {
              unawaited(closeSyncWorker(syncWorker));
            });
            return syncWorker;
          }),
        ],
      );
      final connectionSub = container.listen(
        hasConnectionProvider,
        (_, _) {},
      );
      addTearDown(connectionSub.close);

      final registry = container.read(serverRegistryProvider.notifier);
      await registry.addServer(
        url: 'https://kavita.example',
        apiKey: 'alice-key',
      );
      await registry.addAccount(serverInstanceId: 1, apiKey: 'bob-key');
      await registry.selectAccount(1);
      expect(container.read(activeLocalUserIdProvider), 1);

      final downloadStarted = Completer<void>();
      final downloadCompletion = Completer<void>();
      when(
        downloadWorker.downloadChapter(
          requestId: anyNamed('requestId'),
          chapterId: anyNamed('chapterId'),
        ),
      ).thenAnswer((invocation) {
        final chapterId = invocation.namedArguments[#chapterId] as int;
        if (chapterId == 1) {
          if (!downloadStarted.isCompleted) downloadStarted.complete();
          return downloadCompletion.future;
        }
        return Future<void>.value();
      });
      final syncStarted = Completer<void>();
      final syncCompletion = Completer<void>();
      final phases = <SyncPhase>[];
      when(syncWorker.runPhase(any)).thenAnswer((invocation) {
        final phase = invocation.positionalArguments.single as SyncPhase;
        phases.add(phase);
        if (phase == const SyncPhase.libraries()) {
          if (!syncStarted.isCompleted) syncStarted.complete();
          return syncCompletion.future;
        }
        return Future<void>.value();
      });

      await container.read(downloadManagerProvider.future);
      final downloadManager = container.read(
        downloadManagerProvider.notifier,
      );
      container.read(syncManagerProvider.notifier);
      connectivity.add(true);
      await pumpEventQueue();
      await downloadManager.enqueue(1);
      await downloadStarted.future;
      await pumpEventQueue();
      await downloadManager.enqueue(2);
      expect(
        container.read(downloadManagerProvider).value?.downloadQueue,
        {1, 2},
      );

      loginStatus = LoginStatus.loggedIn;
      container.invalidate(loginStatusProvider);
      expect(container.read(loginStatusProvider), LoginStatus.loggedIn);
      await syncStarted.future;
      await pumpEventQueue();
      expect(container.read(syncManagerProvider), isA<SyncingState>());
      clearInteractions(downloadWorker);
      clearInteractions(syncWorker);
      phases.clear();

      await registry.removeAccount(2).timeout(const Duration(seconds: 1));
      await pumpEventQueue();

      expect(container.read(syncManagerProvider), isA<SyncingState>());
      expect(container.read(activeLocalUserIdProvider), 1);
      verifyNever(syncWorker.close());
      expect(
        container.read(downloadManagerProvider).value?.downloadQueue,
        {1, 2},
      );
      verifyNever(downloadWorker.cancel(any));
      verifyNever(downloadWorker.close());
      final queueRepo = DownloadQueueRepository(
        storage: StorageRepository(db: database),
      );
      final persisted = await queueRepo.readQueues();
      expect(persisted[1], {1, 2});
      expect(persisted.containsKey(2), isFalse);

      downloadCompletion.complete();
      for (var i = 0; i < 100; i++) {
        await pumpEventQueue();
        if (container
                .read(downloadManagerProvider)
                .value
                ?.downloadQueue
                .isEmpty ??
            true) {
          break;
        }
      }
      syncCompletion.complete();
      for (var i = 0; i < 100; i++) {
        await pumpEventQueue();
        if (container.read(syncManagerProvider) is IdleState) break;
      }
      expect(phases, contains(const SyncPhase.allSeries()));
      verifyNever(syncWorker.close());
      verifyNever(downloadWorker.close());
    },
  );

  test(
    'removing inactive server keeps account work and queue on active server',
    () async {
      final database = AppDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final baseStorage = MemoryStorageAdapter();
      final secureStorage = Storage<String, String>.inMemory();
      final auth = MockAuthRepository();
      when(
        auth.verifyAccount(
          url: anyNamed('url'),
          apiKey: anyNamed('apiKey'),
          customHeaders: anyNamed('customHeaders'),
          ignoreCertificateValidation: anyNamed(
            'ignoreCertificateValidation',
          ),
        ),
      ).thenAnswer((invocation) async {
        final apiKey = invocation.namedArguments[#apiKey] as String;
        return apiKey == 'first-key'
            ? const UserModel(id: 42, username: 'alice')
            : const UserModel(id: 99, username: 'carol');
      });
      final downloadWorker = MockDownloadWorker();
      final syncWorker = MockSyncWorker();
      when(downloadWorker.close()).thenAnswer((_) async {});
      when(syncWorker.close()).thenAnswer((_) async {});
      final connectivity = StreamController<bool>.broadcast();
      addTearDown(() {
        unawaited(connectivity.close());
      });
      var loginStatus = LoginStatus.loading;

      final container = ProviderContainer.test(
        overrides: [
          databaseProvider.overrideWithValue(database),
          baseStorageAdapterProvider.overrideWithValue(baseStorage),
          secureStorageProvider.overrideWithValue(secureStorage),
          authRepositoryProvider.overrideWithValue(auth),
          hasConnectionProvider.overrideWith((ref) => connectivity.stream),
          loginStatusProvider.overrideWith((ref) => loginStatus),
          downloadSettingsProvider.overrideWithBuild(
            (_, _) => const DownloadSettingsState(
              concurrentDownloads: 1,
              downloadCovers: false,
            ),
          ),
          downloadWorkerProvider.overrideWith((ref) async {
            ref.watch(activeAccountProvider);
            ref.watch(activeCredentialProvider);
            ref.onDispose(downloadWorker.close);
            return downloadWorker;
          }),
          syncWorkerProvider.overrideWith((ref) async {
            ref.watch(activeAccountProvider);
            ref.watch(activeCredentialProvider);
            ref.onDispose(() {
              unawaited(closeSyncWorker(syncWorker));
            });
            return syncWorker;
          }),
        ],
      );
      final connectionSub = container.listen(
        hasConnectionProvider,
        (_, _) {},
      );
      addTearDown(connectionSub.close);

      final registry = container.read(serverRegistryProvider.notifier);
      await registry.addServer(
        url: 'https://first.example',
        apiKey: 'first-key',
      );
      await registry.addServer(
        url: 'https://second.example',
        apiKey: 'second-key',
      );
      expect(container.read(activeLocalUserIdProvider), 2);
      await baseStorage.writeBytes(
        'servers/2/chapters/2/0',
        Uint8List.fromList([1, 2]),
      );
      await baseStorage.writeBytes(
        'servers/1/chapters/1/0',
        Uint8List.fromList([3, 4]),
      );

      final downloadStarted = Completer<void>();
      final downloadCompletion = Completer<void>();
      when(
        downloadWorker.downloadChapter(
          requestId: anyNamed('requestId'),
          chapterId: anyNamed('chapterId'),
        ),
      ).thenAnswer((invocation) {
        final chapterId = invocation.namedArguments[#chapterId] as int;
        if (chapterId == 1) {
          if (!downloadStarted.isCompleted) downloadStarted.complete();
          return downloadCompletion.future;
        }
        return Future<void>.value();
      });
      final syncStarted = Completer<void>();
      final syncCompletion = Completer<void>();
      final phases = <SyncPhase>[];
      when(syncWorker.runPhase(any)).thenAnswer((invocation) {
        final phase = invocation.positionalArguments.single as SyncPhase;
        phases.add(phase);
        if (phase == const SyncPhase.libraries()) {
          if (!syncStarted.isCompleted) syncStarted.complete();
          return syncCompletion.future;
        }
        return Future<void>.value();
      });

      await container.read(downloadManagerProvider.future);
      final downloadManager = container.read(
        downloadManagerProvider.notifier,
      );
      container.read(syncManagerProvider.notifier);
      connectivity.add(true);
      await pumpEventQueue();
      await downloadManager.enqueue(1);
      await downloadStarted.future;
      await pumpEventQueue();

      loginStatus = LoginStatus.loggedIn;
      container.invalidate(loginStatusProvider);
      expect(container.read(loginStatusProvider), LoginStatus.loggedIn);
      await syncStarted.future;
      await pumpEventQueue();
      expect(container.read(syncManagerProvider), isA<SyncingState>());
      clearInteractions(downloadWorker);
      clearInteractions(syncWorker);
      phases.clear();

      await registry.removeServer(1).timeout(const Duration(seconds: 1));
      await pumpEventQueue();

      expect(container.read(activeLocalUserIdProvider), 2);
      expect(container.read(activeServerInstanceIdProvider), 2);
      expect(container.read(syncManagerProvider), isA<SyncingState>());
      verifyNever(syncWorker.close());
      expect(
        container.read(downloadManagerProvider).value?.downloadQueue,
        {1},
      );
      verifyNever(downloadWorker.cancel(any));
      verifyNever(downloadWorker.close());
      expect(await baseStorage.exists('servers/2/chapters/2/0'), isTrue);
      expect(await baseStorage.exists('servers/1/chapters/1/0'), isFalse);
      final queueRepo = DownloadQueueRepository(
        storage: StorageRepository(db: database),
      );
      final persisted = await queueRepo.readQueues();
      expect(persisted[2], {1});
      expect(persisted.containsKey(1), isFalse);

      downloadCompletion.complete();
      for (var i = 0; i < 100; i++) {
        await pumpEventQueue();
        if (container
                .read(downloadManagerProvider)
                .value
                ?.downloadQueue
                .isEmpty ??
            true) {
          break;
        }
      }
      syncCompletion.complete();
      for (var i = 0; i < 100; i++) {
        await pumpEventQueue();
        if (container.read(syncManagerProvider) is IdleState) break;
      }
      expect(phases, contains(const SyncPhase.allSeries()));
      verifyNever(syncWorker.close());
      verifyNever(downloadWorker.close());
    },
  );
}
