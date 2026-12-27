import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/experimental/persist.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/models/credential_model.dart';
import 'package:kover/riverpod/managers/active_work_coordinator.dart';
import 'package:kover/riverpod/managers/download_manager/download_manager.dart';
import 'package:kover/riverpod/managers/download_manager/download_worker.dart';
import 'package:kover/riverpod/providers/connectivity.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/settings/download_settings.dart';
import 'package:kover/riverpod/repository/download_queue_repository.dart';
import 'package:kover/riverpod/repository/download_repository.dart';
import 'package:kover/riverpod/repository/series_repository.dart';
import 'package:kover/riverpod/repository/storage_repository.dart';
import 'package:kover/riverpod/repository/volumes_repository.dart';
import 'package:kover/utils/cancellation_token.dart';
import 'package:mockito/mockito.dart';

import 'download_manager_test.mocks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Storage<String, String> storage;
  late MockDownloadWorker worker;
  late MockDownloadRepository repository;
  late MockSeriesRepository seriesRepository;
  late MockVolumesRepository volumesRepository;
  late StreamController<bool> connectivity;
  late int activeAccountId;
  late String credentialApiKey;

  setUp(() {
    storage = Storage<String, String>.inMemory();
    worker = MockDownloadWorker();
    repository = MockDownloadRepository();
    seriesRepository = MockSeriesRepository();
    volumesRepository = MockVolumesRepository();
    connectivity = StreamController<bool>();
    activeAccountId = 1;
    credentialApiKey = 'first-key';
    addTearDown(() {
      unawaited(connectivity.close());
    });

    when(
      repository.deleteChapter(chapterId: anyNamed('chapterId')),
    ).thenAnswer((_) async {});
    when(repository.deleteVolume(any)).thenAnswer((_) async {});
    when(
      repository.deleteSeries(seriesId: anyNamed('seriesId')),
    ).thenAnswer((_) async {});
    when(
      volumesRepository.getChapterIds(volumeId: anyNamed('volumeId')),
    ).thenAnswer((_) async => [1]);
    when(
      seriesRepository.allChapterIds(seriesId: anyNamed('seriesId')),
    ).thenAnswer((_) async => [1]);
  });

  ProviderContainer createContainer() {
    final container = ProviderContainer.test(
      overrides: [
        activeLocalUserIdProvider.overrideWith((ref) => activeAccountId),
        activeServerInstanceIdProvider.overrideWithValue(1),
        activeCredentialProvider.overrideWith(
          (ref) => CredentialModel(
            url: 'https://kavita.example',
            apiKey: credentialApiKey,
          ),
        ),
        storageProvider.overrideWith((ref) => storage),
        hasConnectionProvider.overrideWith((ref) => connectivity.stream),
        downloadSettingsProvider.overrideWithBuild(
          (_, _) => const DownloadSettingsState(concurrentDownloads: 1),
        ),
        downloadWorkerProvider.overrideWith((ref) async => worker),
        downloadRepositoryProvider.overrideWithValue(repository),
        seriesRepositoryProvider.overrideWithValue(seriesRepository),
        volumesRepositoryProvider.overrideWithValue(volumesRepository),
      ],
    );
    final connectionSubscription = container.listen(
      hasConnectionProvider,
      (_, _) {},
    );
    addTearDown(connectionSubscription.close);
    return container;
  }

  Future<void> switchAccount(ProviderContainer container, int accountId) async {
    activeAccountId = accountId;
    container.invalidate(activeLocalUserIdProvider);
    expect(container.read(activeLocalUserIdProvider), accountId);
    await pumpEventQueue();
  }

  test(
    'account switch cancels in-flight download and keeps old queue persisted',
    () async {
      final started = Completer<void>();
      final completion = Completer<void>();
      when(
        worker.downloadChapter(
          requestId: anyNamed('requestId'),
          chapterId: anyNamed('chapterId'),
        ),
      ).thenAnswer((_) {
        started.complete();
        return completion.future;
      });

      final container = createContainer();
      final manager = container.read(downloadManagerProvider.notifier);
      await container.read(downloadManagerProvider.future);
      connectivity.add(true);
      await container.pump();

      await manager.enqueue(1);
      await started.future;
      await container.pump();
      expect(container.read(downloadManagerProvider).value?.downloadQueue, {
        1,
      });

      await switchAccount(container, 2);
      expect(
        container.read(downloadManagerProvider).value?.activeAccountId,
        2,
      );
      expect(
        container.read(downloadManagerProvider).value?.downloadQueue,
        isEmpty,
      );
      verify(worker.cancel(any)).called(1);

      completion.completeError(CancellationException());
      await container.pump();

      final persisted = await DownloadQueueRepository(
        storage: storage,
      ).readQueues();
      expect(persisted, {
        1: {1},
      });
      expect(
        container.read(downloadManagerProvider).value?.queues[1],
        {1},
      );
    },
  );

  test(
    'switching account resumes target queue and only active queue runs',
    () async {
      final queueRepo = DownloadQueueRepository(storage: storage);
      await queueRepo.writeQueue(1, {1});
      await queueRepo.writeQueue(2, {2});

      final firstDownload = Completer<void>();
      final secondStarted = Completer<void>();
      final secondDownload = Completer<void>();
      when(
        worker.downloadChapter(
          requestId: anyNamed('requestId'),
          chapterId: anyNamed('chapterId'),
        ),
      ).thenAnswer((invocation) {
        final chapterId = invocation.namedArguments[#chapterId] as int;
        if (chapterId == 1) return firstDownload.future;
        secondStarted.complete();
        return secondDownload.future;
      });

      final container = createContainer();
      await container.read(downloadManagerProvider.future);
      connectivity.add(true);
      await pumpEventQueue();
      expect(
        container.read(downloadManagerProvider).value?.downloadQueue,
        {1},
      );
      verify(
        worker.downloadChapter(requestId: anyNamed('requestId'), chapterId: 1),
      ).called(1);
      verifyNever(
        worker.downloadChapter(requestId: anyNamed('requestId'), chapterId: 2),
      );

      await switchAccount(container, 2);
      await secondStarted.future;
      await pumpEventQueue();
      expect(
        container.read(downloadManagerProvider).value?.downloadQueue,
        {2},
      );

      secondDownload.complete();
      await pumpEventQueue();

      expect(
        container.read(downloadManagerProvider).value?.downloadQueue,
        isEmpty,
      );
      expect(await queueRepo.readQueues(), {
        1: {1},
      });
    },
  );

  test(
    'persists queues per account in device storage across rebuilds',
    () async {
      connectivity.add(false);
      final container = createContainer();
      final manager = container.read(downloadManagerProvider.notifier);
      await container.read(downloadManagerProvider.future);
      await container.pump();

      await manager.enqueue(5);
      expect(await DownloadQueueRepository(storage: storage).readQueues(), {
        1: {5},
      });
      container.dispose();

      final restored = createContainer();
      final state = await restored.read(downloadManagerProvider.future);
      expect(state.downloadQueue, {5});
      expect(state.queues, {
        1: {5},
      });
    },
  );

  test('parses fresh queue map shape and ignores legacy queue shape', () {
    final fresh = DownloadManagerState.fromJson({
      'queues': {
        '1': [2, 3],
      },
      'activeAccountId': 1,
    });
    expect(fresh.queues, {
      1: {2, 3},
    });
    expect(fresh.downloadQueue, {2, 3});

    final legacy = DownloadManagerState.fromJson({
      'downloadQueue': [1, 2],
    });
    expect(legacy.queues, isEmpty);
    expect(legacy.downloadQueue, isEmpty);
  });

  test('cancelAll only clears the active account queue', () async {
    final queueRepo = DownloadQueueRepository(storage: storage);
    await queueRepo.writeQueue(1, {1});
    await queueRepo.writeQueue(2, {2});
    connectivity.add(false);

    final container = createContainer();
    final manager = container.read(downloadManagerProvider.notifier);
    await container.read(downloadManagerProvider.future);
    await container.pump();

    await manager.cancelAll();

    expect(
      container.read(downloadManagerProvider).value?.downloadQueue,
      isEmpty,
    );
    expect(await queueRepo.readQueues(), {
      2: {2},
    });
  });

  test(
    'credential change cancels active download without dropping its queue',
    () async {
      final queueRepo = DownloadQueueRepository(storage: storage);
      await queueRepo.writeQueue(1, {1});
      final firstDownload = Completer<void>();
      final secondStarted = Completer<void>();
      final secondDownload = Completer<void>();
      var calls = 0;
      when(
        worker.downloadChapter(
          requestId: anyNamed('requestId'),
          chapterId: anyNamed('chapterId'),
        ),
      ).thenAnswer((_) {
        calls++;
        if (calls == 1) return firstDownload.future;
        secondStarted.complete();
        return secondDownload.future;
      });

      final container = createContainer();
      await container.read(downloadManagerProvider.future);
      connectivity.add(true);
      await pumpEventQueue();
      expect(calls, 1);

      credentialApiKey = 'second-key';
      container.invalidate(activeCredentialProvider);
      expect(container.read(activeCredentialProvider)?.apiKey, 'second-key');
      await pumpEventQueue();

      verify(worker.cancel(any)).called(1);
      expect(
        container.read(downloadManagerProvider).value?.downloadQueue,
        {1},
      );
      await secondStarted.future;
      await pumpEventQueue();
      expect(calls, 2);

      firstDownload.completeError(CancellationException());
      secondDownload.complete();
      await pumpEventQueue();

      expect(
        container.read(downloadManagerProvider).value?.downloadQueue,
        isEmpty,
      );
      expect(await queueRepo.readQueues(), isEmpty);
    },
  );

  test('pending enqueue is discarded after account switch', () async {
    final fetch = Completer<List<int>>();
    when(
      volumesRepository.fetchChapterIds(volumeId: anyNamed('volumeId')),
    ).thenAnswer((_) => fetch.future);
    connectivity.add(false);
    final container = createContainer();
    final manager = container.read(downloadManagerProvider.notifier);
    await container.read(downloadManagerProvider.future);
    await pumpEventQueue();

    final pending = manager.enqueueVolume(1);
    await pumpEventQueue();
    await switchAccount(container, 2);
    fetch.complete([1, 2]);
    await pending;
    await pumpEventQueue();

    final state = container.read(downloadManagerProvider).value!;
    expect(state.activeAccountId, 2);
    expect(state.queues.containsKey(1), isFalse);
    expect(state.queues[2] ?? const <int>{}, isEmpty);
    expect(
      await DownloadQueueRepository(storage: storage).readQueues(),
      isEmpty,
    );
  });

  test(
    'pending enqueue cannot resurrect a removed account queue',
    () async {
      final queueRepo = DownloadQueueRepository(storage: storage);
      await queueRepo.writeQueue(1, {5});
      final fetch = Completer<List<int>>();
      when(
        seriesRepository.fetchChapterIds(seriesId: anyNamed('seriesId')),
      ).thenAnswer((_) => fetch.future);
      connectivity.add(false);
      final container = createContainer();
      final manager = container.read(downloadManagerProvider.notifier);
      await container.read(downloadManagerProvider.future);
      await pumpEventQueue();

      final pending = manager.enqueueSeries(1);
      await pumpEventQueue();
      final coordinator = container.read(activeWorkCoordinatorProvider);
      await coordinator.quiesce(serverInstanceId: 1, accountIds: {1});
      await manager.clearQueuesForAccounts([1]);
      expect(await queueRepo.readQueues(), isEmpty);

      await switchAccount(container, 2);
      fetch.complete([9]);
      await pending;
      await pumpEventQueue();

      final state = container.read(downloadManagerProvider).value!;
      expect(state.activeAccountId, 2);
      expect(state.queues.containsKey(1), isFalse);
      expect(await queueRepo.readQueues(), isEmpty);
    },
  );

  test(
    'account switch during queue load uses the final active account',
    () async {
      final storageCompleter = Completer<Storage<String, String>>();
      final container = ProviderContainer.test(
        overrides: [
          activeLocalUserIdProvider.overrideWith((ref) => activeAccountId),
          activeServerInstanceIdProvider.overrideWithValue(1),
          activeCredentialProvider.overrideWith(
            (ref) => CredentialModel(
              url: 'https://kavita.example',
              apiKey: credentialApiKey,
            ),
          ),
          storageProvider.overrideWith((ref) => storageCompleter.future),
          hasConnectionProvider.overrideWith((ref) => connectivity.stream),
          downloadSettingsProvider.overrideWithBuild(
            (_, _) => const DownloadSettingsState(concurrentDownloads: 1),
          ),
        ],
      );
      final connectionSub = container.listen(hasConnectionProvider, (_, _) {});
      addTearDown(connectionSub.close);

      final pending = container.read(downloadManagerProvider.future);
      await pumpEventQueue();
      await switchAccount(container, 2);

      final seeded = Storage<String, String>.inMemory();
      final queueRepo = DownloadQueueRepository(storage: seeded);
      await queueRepo.writeQueue(1, {1});
      await queueRepo.writeQueue(2, {2});
      storageCompleter.complete(seeded);

      final state = await pending;
      expect(state.activeAccountId, 2);
      expect(state.downloadQueue, {2});
    },
  );

  test(
    'quiesce cancels deferred download worker spawn and closes late worker',
    () async {
      final queueRepo = DownloadQueueRepository(storage: storage);
      await queueRepo.writeQueue(1, {1});
      final spawnStarted = Completer<void>();
      final workerCompleter = Completer<DownloadWorker>();
      final lateWorker = MockDownloadWorker();
      connectivity.add(true);
      final container = ProviderContainer.test(
        overrides: [
          activeLocalUserIdProvider.overrideWith((ref) => activeAccountId),
          activeServerInstanceIdProvider.overrideWithValue(1),
          activeCredentialProvider.overrideWith(
            (ref) => CredentialModel(
              url: 'https://kavita.example',
              apiKey: credentialApiKey,
            ),
          ),
          storageProvider.overrideWith((ref) => storage),
          hasConnectionProvider.overrideWith((ref) => connectivity.stream),
          downloadSettingsProvider.overrideWithBuild(
            (_, _) => const DownloadSettingsState(concurrentDownloads: 1),
          ),
          downloadWorkerProvider.overrideWith((ref) async {
            ref.watch(activeLocalUserIdProvider);
            spawnStarted.complete();
            return workerCompleter.future;
          }),
          downloadRepositoryProvider.overrideWithValue(repository),
          seriesRepositoryProvider.overrideWithValue(seriesRepository),
          volumesRepositoryProvider.overrideWithValue(volumesRepository),
        ],
      );
      final connSub = container.listen(hasConnectionProvider, (_, _) {});
      addTearDown(connSub.close);

      await container.read(downloadManagerProvider.future);
      await spawnStarted.future.timeout(const Duration(seconds: 1));

      await container
          .read(activeWorkCoordinatorProvider)
          .quiesce(serverInstanceId: 1, accountIds: {1})
          .timeout(const Duration(seconds: 1));
      await pumpEventQueue();

      workerCompleter.complete(lateWorker);
      await pumpEventQueue();

      verify(lateWorker.close()).called(1);
      verifyNever(
        lateWorker.downloadChapter(
          requestId: anyNamed('requestId'),
          chapterId: anyNamed('chapterId'),
        ),
      );
      expect(await queueRepo.readQueues(), {
        1: {1},
      });
    },
  );

  test(
    'download worker timeout recovers with fresh worker and closes late worker',
    () async {
      final queueRepo = DownloadQueueRepository(storage: storage);
      await queueRepo.writeQueue(1, {1});
      final hung = Completer<DownloadWorker>();
      final lateWorker = MockDownloadWorker();
      final freshWorker = MockDownloadWorker();
      var freshDownloads = 0;
      when(
        freshWorker.downloadChapter(
          requestId: anyNamed('requestId'),
          chapterId: anyNamed('chapterId'),
        ),
      ).thenAnswer((_) async {
        freshDownloads++;
      });
      when(freshWorker.close()).thenAnswer((_) async {});
      var providerCalls = 0;
      connectivity.add(true);
      final container = ProviderContainer.test(
        overrides: [
          activeLocalUserIdProvider.overrideWith((ref) => activeAccountId),
          activeServerInstanceIdProvider.overrideWithValue(1),
          activeCredentialProvider.overrideWith(
            (ref) => CredentialModel(
              url: 'https://kavita.example',
              apiKey: credentialApiKey,
            ),
          ),
          storageProvider.overrideWith((ref) => storage),
          hasConnectionProvider.overrideWith((ref) => connectivity.stream),
          downloadSettingsProvider.overrideWithBuild(
            (_, _) => const DownloadSettingsState(concurrentDownloads: 1),
          ),
          downloadWorkerAcquireTimeoutProvider.overrideWithValue(
            const Duration(milliseconds: 50),
          ),
          downloadWorkerProvider.overrideWith((ref) {
            providerCalls++;
            return providerCalls == 1
                ? hung.future
                : Future<DownloadWorker>.value(freshWorker);
          }),
          downloadRepositoryProvider.overrideWithValue(repository),
          seriesRepositoryProvider.overrideWithValue(seriesRepository),
          volumesRepositoryProvider.overrideWithValue(volumesRepository),
        ],
      );
      final connSub = container.listen(hasConnectionProvider, (_, _) {});
      addTearDown(connSub.close);
      await container.read(downloadManagerProvider.future);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await pumpEventQueue();

      final manager = container.read(downloadManagerProvider.notifier);
      await manager.enqueue(2);
      for (var i = 0; i < 100 && freshDownloads == 0; i++) {
        await pumpEventQueue();
      }
      expect(providerCalls, greaterThanOrEqualTo(2));
      expect(freshDownloads, greaterThan(0));

      hung.complete(lateWorker);
      await pumpEventQueue();
      verify(lateWorker.close()).called(1);
      verifyNever(
        lateWorker.downloadChapter(
          requestId: anyNamed('requestId'),
          chapterId: anyNamed('chapterId'),
        ),
      );
      expect(
        container
            .read(downloadManagerProvider.notifier)
            .debugWorkerFutureStateCount,
        0,
      );
    },
  );

  test(
    'quiesce awaits closing worker of removed non-active download scope',
    () async {
      final queueRepo = DownloadQueueRepository(storage: storage);
      await queueRepo.writeQueue(1, {1});
      final oldClose = Completer<void>();
      final oldWorker = MockDownloadWorker();
      final newWorker = MockDownloadWorker();
      when(oldWorker.close()).thenAnswer((_) => oldClose.future);
      when(
        oldWorker.downloadChapter(
          requestId: anyNamed('requestId'),
          chapterId: anyNamed('chapterId'),
        ),
      ).thenAnswer((_) async {});
      when(newWorker.close()).thenAnswer((_) async {});
      when(
        newWorker.downloadChapter(
          requestId: anyNamed('requestId'),
          chapterId: anyNamed('chapterId'),
        ),
      ).thenAnswer((_) async {});
      connectivity.add(true);
      var account = 1;
      var server = 1;
      final container = ProviderContainer.test(
        overrides: [
          activeLocalUserIdProvider.overrideWith((ref) => account),
          activeServerInstanceIdProvider.overrideWith((ref) => server),
          activeCredentialProvider.overrideWith(
            (ref) => CredentialModel(
              url: 'https://kavita.example',
              apiKey: credentialApiKey,
            ),
          ),
          storageProvider.overrideWith((ref) => storage),
          hasConnectionProvider.overrideWith((ref) => connectivity.stream),
          downloadSettingsProvider.overrideWithBuild(
            (_, _) => const DownloadSettingsState(concurrentDownloads: 1),
          ),
          downloadWorkerProvider.overrideWith((ref) {
            ref.watch(activeLocalUserIdProvider);
            return Future<DownloadWorker>.value(
              account == 1 ? oldWorker : newWorker,
            );
          }),
          downloadRepositoryProvider.overrideWithValue(repository),
          seriesRepositoryProvider.overrideWithValue(seriesRepository),
          volumesRepositoryProvider.overrideWithValue(volumesRepository),
        ],
      );
      final connSub = container.listen(hasConnectionProvider, (_, _) {});
      addTearDown(connSub.close);
      await container.read(downloadManagerProvider.future);
      await pumpEventQueue();
      verify(
        oldWorker.downloadChapter(
          requestId: anyNamed('requestId'),
          chapterId: anyNamed('chapterId'),
        ),
      ).called(1);

      account = 2;
      server = 2;
      container.invalidate(activeLocalUserIdProvider);
      container.invalidate(activeServerInstanceIdProvider);
      await pumpEventQueue();
      verify(oldWorker.close()).called(1);

      var quiesced = false;
      final quiesce = container
          .read(activeWorkCoordinatorProvider)
          .quiesce(serverInstanceId: 1, accountIds: {1})
          .then((_) {
            quiesced = true;
          });
      await pumpEventQueue();
      expect(quiesced, isFalse);

      oldClose.complete();
      await quiesce;
      expect(quiesced, isTrue);
    },
  );
}
