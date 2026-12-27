import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/models/credential_model.dart';
import 'package:kover/models/server_registry.dart';
import 'package:kover/riverpod/managers/active_work_coordinator.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_worker.dart';
import 'package:kover/riverpod/providers/auth.dart';
import 'package:kover/riverpod/providers/connectivity.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/settings/download_settings.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

@GenerateNiceMocks([MockSpec<SyncWorker>()])
import 'sync_manager_test.mocks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockSyncWorker oldWorker;
  late MockSyncWorker newWorker;
  late StreamController<bool> connectivity;
  late LoginStatus loginStatus;
  late int activeAccountId;
  late int activeServerId;

  setUp(() {
    oldWorker = MockSyncWorker();
    newWorker = MockSyncWorker();
    when(oldWorker.close()).thenAnswer((_) async {});
    when(newWorker.close()).thenAnswer((_) async {});
    connectivity = StreamController<bool>.broadcast();
    loginStatus = LoginStatus.loading;
    activeAccountId = 1;
    activeServerId = 1;
    addTearDown(() {
      unawaited(connectivity.close());
    });
  });

  ProviderContainer createContainer() {
    final container = ProviderContainer.test(
      overrides: [
        activeLocalUserIdProvider.overrideWith((ref) => activeAccountId),
        activeServerInstanceIdProvider.overrideWith((ref) => activeServerId),
        loginStatusProvider.overrideWith((ref) => loginStatus),
        activeCredentialProvider.overrideWithValue(
          const CredentialModel(url: 'https://kavita.example', apiKey: 'key'),
        ),
        hasConnectionProvider.overrideWith((ref) => connectivity.stream),
        downloadSettingsProvider.overrideWithBuild(
          (_, _) => const DownloadSettingsState(downloadCovers: false),
        ),
        syncWorkerProvider.overrideWith((ref) async {
          ref.watch(activeLocalUserIdProvider);
          final worker = activeAccountId == 1 ? oldWorker : newWorker;
          ref.onDispose(() {
            unawaited(closeSyncWorker(worker));
          });
          return worker;
        }),
      ],
    );
    final connectionSub = container.listen(
      hasConnectionProvider,
      (_, _) {},
    );
    addTearDown(connectionSub.close);
    return container;
  }

  Future<void> switchAccount(ProviderContainer container, int accountId) async {
    activeAccountId = accountId;
    activeServerId = accountId;
    container.invalidate(activeLocalUserIdProvider);
    container.invalidate(activeServerInstanceIdProvider);
    expect(container.read(activeLocalUserIdProvider), accountId);
    expect(container.read(activeServerInstanceIdProvider), accountId);
    await pumpEventQueue();
  }

  Future<void> setLoginStatus(
    ProviderContainer container,
    LoginStatus next,
  ) async {
    loginStatus = next;
    container.invalidate(loginStatusProvider);
    expect(container.read(loginStatusProvider), next);
    await pumpEventQueue();
  }

  Future<void> waitForIdle(ProviderContainer container) async {
    for (var i = 0; i < 100; i++) {
      await pumpEventQueue();
      if (container.read(syncManagerProvider) is IdleState) return;
    }
  }

  test(
    'account switch cancels old sync and runs fresh full sync on target after auth',
    () async {
      final oldStarted = Completer<void>();
      final oldCompletion = Completer<void>();
      when(oldWorker.runPhase(any)).thenAnswer((invocation) {
        final phase = invocation.positionalArguments.single as SyncPhase;
        if (phase == const SyncPhase.libraries()) {
          oldStarted.complete();
          return oldCompletion.future;
        }
        return Future<void>.value();
      });
      final newPhases = <SyncPhase>[];
      when(newWorker.runPhase(any)).thenAnswer((invocation) async {
        newPhases.add(invocation.positionalArguments.single as SyncPhase);
      });

      final container = createContainer();
      container.read(syncManagerProvider.notifier);
      connectivity.add(true);
      await pumpEventQueue();
      await setLoginStatus(container, LoginStatus.loggedIn);
      await oldStarted.future;
      await pumpEventQueue();
      expect(container.read(syncManagerProvider), isA<SyncingState>());

      await setLoginStatus(container, LoginStatus.loading);
      await switchAccount(container, 2);
      expect(container.read(syncManagerProvider), isA<IdleState>());
      verify(oldWorker.close()).called(1);

      oldCompletion.completeError(StateError('old account failed'));
      await pumpEventQueue();
      expect(container.read(syncManagerProvider), isA<IdleState>());
      verifyNever(newWorker.runPhase(any));
      verifyNever(oldWorker.runPhase(const SyncPhase.progress()));

      await setLoginStatus(container, LoginStatus.loggedIn);
      await waitForIdle(container);
      expect(container.read(syncManagerProvider), isA<IdleState>());
      expect(newPhases, contains(const SyncPhase.libraries()));
      expect(newPhases, contains(const SyncPhase.allSeries()));
      expect(newPhases, contains(const SyncPhase.progress()));
      verifyNever(oldWorker.runPhase(const SyncPhase.progress()));
    },
  );

  test(
    'target login triggers full sync on the new account worker only',
    () async {
      final newPhases = <SyncPhase>[];
      when(newWorker.runPhase(any)).thenAnswer((invocation) async {
        newPhases.add(invocation.positionalArguments.single as SyncPhase);
      });

      final container = createContainer();
      container.read(syncManagerProvider.notifier);
      connectivity.add(true);
      await pumpEventQueue();

      await switchAccount(container, 2);
      await setLoginStatus(container, LoginStatus.loggedIn);
      await waitForIdle(container);

      expect(newPhases, contains(const SyncPhase.allSeries()));
      expect(newPhases, contains(const SyncPhase.libraries()));
      expect(container.read(syncManagerProvider), isA<IdleState>());
      verifyNever(oldWorker.runPhase(any));
    },
  );

  test(
    'quiesce awaits direct phase execution and awaitable worker shutdown',
    () async {
      final directStarted = Completer<void>();
      final directCompletion = Completer<void>();
      when(oldWorker.runPhase(any)).thenAnswer((invocation) {
        final phase = invocation.positionalArguments.single as SyncPhase;
        if (phase == const SyncPhase.refreshMetadata(seriesId: 7)) {
          directStarted.complete();
          return directCompletion.future;
        }
        return Future<void>.value();
      });
      final closeCompleter = Completer<void>();
      when(oldWorker.close()).thenAnswer((_) => closeCompleter.future);

      loginStatus = LoginStatus.loggedIn;
      final container = createContainer();
      final manager = container.read(syncManagerProvider.notifier);
      connectivity.add(true);
      await pumpEventQueue();
      await waitForIdle(container);

      manager.refreshMetadataAndDetails(seriesId: 7);
      await directStarted.future;
      await pumpEventQueue();
      expect(container.read(syncManagerProvider), isA<SyncingState>());

      var quiesced = false;
      final coordinator = container.read(activeWorkCoordinatorProvider);
      final quiesce = coordinator
          .quiesce(serverInstanceId: 1, accountIds: {1})
          .then((_) {
            quiesced = true;
          });
      await pumpEventQueue();
      expect(quiesced, isFalse);
      verify(oldWorker.close()).called(1);

      directCompletion.complete();
      await pumpEventQueue();
      expect(quiesced, isFalse);

      closeCompleter.complete();
      await quiesce;
      expect(quiesced, isTrue);
      expect(container.read(syncManagerProvider), isA<IdleState>());
    },
  );

  test('resume restarts paused sync after a failed quiesce', () async {
    var runCount = 0;
    final directStarted = Completer<void>();
    final directCompletion = Completer<void>();
    when(oldWorker.runPhase(any)).thenAnswer((invocation) {
      final phase = invocation.positionalArguments.single as SyncPhase;
      if (phase == const SyncPhase.refreshMetadata(seriesId: 7)) {
        directStarted.complete();
        return directCompletion.future;
      }
      runCount++;
      return Future<void>.value();
    });

    loginStatus = LoginStatus.loggedIn;
    final container = createContainer();
    final manager = container.read(syncManagerProvider.notifier);
    connectivity.add(true);
    await pumpEventQueue();
    await waitForIdle(container);
    final initialRuns = runCount;
    expect(initialRuns, greaterThan(0));

    manager.refreshMetadataAndDetails(seriesId: 7);
    await directStarted.future;
    await pumpEventQueue();

    when(oldWorker.close()).thenAnswer((_) async {
      throw StateError('close failed');
    });
    final coordinator = container.read(activeWorkCoordinatorProvider);
    await expectLater(
      coordinator.quiesce(serverInstanceId: 1, accountIds: {1}),
      throwsStateError,
    );
    expect(container.read(syncManagerProvider), isA<IdleState>());

    await coordinator.resume(serverInstanceId: 1, accountIds: {1});
    await waitForIdle(container);
    expect(runCount, greaterThan(initialRuns));
    directCompletion.complete();
  });

  test('idle quiesce resume does not refetch', () async {
    var runCount = 0;
    when(oldWorker.runPhase(any)).thenAnswer((_) async {
      runCount++;
    });

    loginStatus = LoginStatus.loggedIn;
    final container = createContainer();
    container.read(syncManagerProvider.notifier);
    connectivity.add(true);
    await pumpEventQueue();
    await waitForIdle(container);
    final initialRuns = runCount;
    expect(initialRuns, greaterThan(0));

    final coordinator = container.read(activeWorkCoordinatorProvider);
    await coordinator.quiesce(serverInstanceId: 1, accountIds: {1});
    await container.pump();
    await coordinator.resume(serverInstanceId: 1, accountIds: {1});
    await pumpEventQueue();

    expect(runCount, initialRuns);
    expect(container.read(syncManagerProvider), isA<IdleState>());
  });

  test('triggers during quiesce do not start new phases', () async {
    var runCount = 0;
    when(oldWorker.runPhase(any)).thenAnswer((_) async {
      runCount++;
    });

    loginStatus = LoginStatus.loggedIn;
    final container = createContainer();
    final manager = container.read(syncManagerProvider.notifier);
    connectivity.add(true);
    await pumpEventQueue();
    await waitForIdle(container);
    final initialRuns = runCount;

    final closeCompleter = Completer<void>();
    when(oldWorker.close()).thenAnswer((_) => closeCompleter.future);
    final coordinator = container.read(activeWorkCoordinatorProvider);
    var quiesced = false;
    final quiesce = coordinator
        .quiesce(serverInstanceId: 1, accountIds: {1})
        .then((_) {
          quiesced = true;
        });
    await pumpEventQueue();
    expect(quiesced, isFalse);
    expect(container.read(syncQuiesceGateProvider).isQuiesced(1), isTrue);

    await manager.fullSync();
    manager.syncLibraries();
    manager.refreshMetadataAndDetails(seriesId: 5);
    manager.syncProgress();
    connectivity.add(false);
    connectivity.add(true);
    await pumpEventQueue();

    expect(runCount, initialRuns);
    expect(container.read(syncManagerProvider), isA<IdleState>());

    closeCompleter.complete();
    await quiesce;
    await coordinator.resume(serverInstanceId: 1, accountIds: {1});
    await pumpEventQueue();
    expect(runCount, initialRuns);
    expect(container.read(syncQuiesceGateProvider).isQuiesced(1), isFalse);
  });

  test('syncWorkerProvider refuses to spawn for a quiesced account', () async {
    final now = DateTime.utc(2026);
    final container = ProviderContainer.test(
      overrides: [
        activeAccountProvider.overrideWithValue(
          AccountRecord(
            id: 1,
            serverInstanceId: 1,
            remoteUserId: 1,
            username: 'user',
            apiKey: 'key',
            createdAt: now,
            lastModified: now,
          ),
        ),
        activeCredentialProvider.overrideWithValue(
          const CredentialModel(url: 'https://kavita.example', apiKey: 'key'),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(syncQuiesceGateProvider).markQuiesced({1});

    await expectLater(
      container.read(syncWorkerProvider),
      throwsStateError,
    );
  });

  test(
    'quiesce cancels deferred worker spawn and closes late worker',
    () async {
      final workerCompleter = Completer<SyncWorker>();
      final lateWorker = MockSyncWorker();
      when(lateWorker.close()).thenAnswer((_) async {});
      final container = ProviderContainer.test(
        overrides: [
          activeLocalUserIdProvider.overrideWith((ref) => 1),
          activeServerInstanceIdProvider.overrideWith((ref) => 1),
          activeCredentialProvider.overrideWithValue(
            const CredentialModel(url: 'https://kavita.example', apiKey: 'key'),
          ),
          loginStatusProvider.overrideWithValue(LoginStatus.loggedIn),
          hasConnectionProvider.overrideWith((ref) => Stream.value(true)),
          downloadSettingsProvider.overrideWithBuild(
            (_, _) => const DownloadSettingsState(downloadCovers: false),
          ),
          syncWorkerProvider.overrideWith(
            (ref) async => workerCompleter.future,
          ),
        ],
      );
      final connSub = container.listen(hasConnectionProvider, (_, _) {});
      addTearDown(connSub.close);
      final manager = container.read(syncManagerProvider.notifier);
      await pumpEventQueue();
      await manager.fullSync();
      manager.refreshMetadataAndDetails(seriesId: 5);
      await pumpEventQueue();
      expect(container.read(syncManagerProvider), isA<SyncingState>());

      await container
          .read(activeWorkCoordinatorProvider)
          .quiesce(serverInstanceId: 1, accountIds: {1})
          .timeout(const Duration(seconds: 1));
      await pumpEventQueue();
      expect(container.read(syncManagerProvider), isA<IdleState>());

      workerCompleter.complete(lateWorker);
      await pumpEventQueue();
      verify(lateWorker.close()).called(1);
      verifyNever(lateWorker.runPhase(any));
    },
  );

  test(
    'scope switch cancels deferred worker spawn and closes late worker',
    () async {
      final firstWorkerCompleter = Completer<SyncWorker>();
      final firstWorker = MockSyncWorker();
      final secondWorker = MockSyncWorker();
      when(firstWorker.close()).thenAnswer((_) async {});
      when(secondWorker.close()).thenAnswer((_) async {});
      var secondRuns = 0;
      when(secondWorker.runPhase(any)).thenAnswer((_) async {
        secondRuns++;
      });
      final container = ProviderContainer.test(
        overrides: [
          activeLocalUserIdProvider.overrideWith((ref) => activeAccountId),
          activeServerInstanceIdProvider.overrideWith((ref) => activeServerId),
          activeCredentialProvider.overrideWithValue(
            const CredentialModel(url: 'https://kavita.example', apiKey: 'key'),
          ),
          loginStatusProvider.overrideWithValue(LoginStatus.loggedIn),
          hasConnectionProvider.overrideWith((ref) => Stream.value(true)),
          downloadSettingsProvider.overrideWithBuild(
            (_, _) => const DownloadSettingsState(downloadCovers: false),
          ),
          syncWorkerProvider.overrideWith((ref) async {
            return activeAccountId == 1
                ? firstWorkerCompleter.future
                : secondWorker;
          }),
        ],
      );
      final connSub = container.listen(hasConnectionProvider, (_, _) {});
      addTearDown(connSub.close);
      container.read(syncManagerProvider.notifier);
      await pumpEventQueue();
      await pumpEventQueue();
      expect(container.read(syncManagerProvider), isA<SyncingState>());

      await switchAccount(container, 2);
      await pumpEventQueue();
      firstWorkerCompleter.complete(firstWorker);
      await pumpEventQueue();

      verify(firstWorker.close()).called(1);
      verifyNever(firstWorker.runPhase(any));
      expect(secondRuns, greaterThan(0));
    },
  );

  test('quiesce awaits closing worker of removed non-active scope', () async {
    final oldClose = Completer<void>();
    when(oldWorker.close()).thenAnswer((_) => oldClose.future);
    when(newWorker.runPhase(any)).thenAnswer((_) async {});

    loginStatus = LoginStatus.loggedIn;
    final container = createContainer();
    container.read(syncManagerProvider.notifier);
    connectivity.add(true);
    await pumpEventQueue();
    await waitForIdle(container);

    await switchAccount(container, 2);
    await waitForIdle(container);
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
  });

  test(
    'clear-style pause resumes new same-server account after switch',
    () async {
      var newRuns = 0;
      when(newWorker.runPhase(any)).thenAnswer((_) async {
        newRuns++;
      });

      loginStatus = LoginStatus.loggedIn;
      final container = createContainer();
      container.read(syncManagerProvider.notifier);
      connectivity.add(true);
      await pumpEventQueue();
      await waitForIdle(container);

      final coordinator = container.read(activeWorkCoordinatorProvider);
      await coordinator.quiesce(serverInstanceId: 1, accountIds: {1, 2});
      expect(container.read(syncQuiesceGateProvider).isQuiesced(1), isTrue);
      expect(container.read(syncQuiesceGateProvider).isQuiesced(2), isTrue);

      await switchAccount(container, 2);
      await pumpEventQueue();
      expect(container.read(syncManagerProvider), isA<IdleState>());

      await coordinator.resume(serverInstanceId: 1, accountIds: {1, 2});
      await waitForIdle(container);
      expect(newRuns, greaterThan(0));
    },
  );

  test(
    'removal keeps old gate until forget after new state publishes',
    () async {
      var newRuns = 0;
      when(newWorker.runPhase(any)).thenAnswer((_) async {
        newRuns++;
      });

      loginStatus = LoginStatus.loggedIn;
      final container = createContainer();
      container.read(syncManagerProvider.notifier);
      connectivity.add(true);
      await pumpEventQueue();
      await waitForIdle(container);

      final coordinator = container.read(activeWorkCoordinatorProvider);
      await coordinator.quiesce(serverInstanceId: 1, accountIds: {1});
      expect(container.read(syncQuiesceGateProvider).isQuiesced(1), isTrue);

      await switchAccount(container, 2);
      await waitForIdle(container);
      expect(container.read(syncQuiesceGateProvider).isQuiesced(1), isTrue);
      expect(newRuns, greaterThan(0));

      await coordinator.forgetAccounts({1});
      expect(container.read(syncQuiesceGateProvider).isQuiesced(1), isFalse);
    },
  );

  test(
    'worker acquisition timeout recovers with fresh worker and closes late worker',
    () async {
      final hung = Completer<SyncWorker>();
      final lateWorker = MockSyncWorker();
      final freshWorker = MockSyncWorker();
      when(lateWorker.close()).thenAnswer((_) async {});
      when(freshWorker.close()).thenAnswer((_) async {});
      var freshRuns = 0;
      when(freshWorker.runPhase(any)).thenAnswer((_) async {
        freshRuns++;
      });
      var providerCalls = 0;
      final container = ProviderContainer.test(
        overrides: [
          activeLocalUserIdProvider.overrideWith((ref) => 1),
          activeServerInstanceIdProvider.overrideWith((ref) => 1),
          activeCredentialProvider.overrideWithValue(
            const CredentialModel(url: 'https://kavita.example', apiKey: 'key'),
          ),
          loginStatusProvider.overrideWithValue(LoginStatus.loggedIn),
          hasConnectionProvider.overrideWith((ref) => Stream.value(true)),
          downloadSettingsProvider.overrideWithBuild(
            (_, _) => const DownloadSettingsState(downloadCovers: false),
          ),
          syncWorkerAcquireTimeoutProvider.overrideWithValue(
            const Duration(milliseconds: 50),
          ),
          syncWorkerProvider.overrideWith((ref) {
            providerCalls++;
            return providerCalls == 1
                ? hung.future
                : Future<SyncWorker>.value(freshWorker);
          }),
        ],
      );
      final connSub = container.listen(hasConnectionProvider, (_, _) {});
      addTearDown(connSub.close);
      container.read(syncManagerProvider.notifier);
      await pumpEventQueue();
      for (var i = 0; i < 100 && freshRuns == 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await pumpEventQueue();
      }
      expect(providerCalls, greaterThanOrEqualTo(2));
      expect(freshRuns, greaterThan(0));

      hung.complete(lateWorker);
      await pumpEventQueue();
      verify(lateWorker.close()).called(1);
      verifyNever(lateWorker.runPhase(any));
      expect(
        container
            .read(syncManagerProvider.notifier)
            .debugWorkerFutureStateCount,
        0,
      );
    },
  );

  test(
    'acquisition timeout does not close worker accepted by concurrent acquisition',
    () async {
      final hung = Completer<SyncWorker>();
      final acceptedWorker = MockSyncWorker();
      when(acceptedWorker.close()).thenAnswer((_) async {});
      final phases = <SyncPhase>[];
      when(acceptedWorker.runPhase(any)).thenAnswer((invocation) async {
        phases.add(invocation.positionalArguments.single as SyncPhase);
      });
      var timeout = const Duration(milliseconds: 50);
      var providerCalls = 0;
      final container = ProviderContainer.test(
        overrides: [
          activeLocalUserIdProvider.overrideWith((ref) => 1),
          activeServerInstanceIdProvider.overrideWith((ref) => 1),
          activeCredentialProvider.overrideWithValue(
            const CredentialModel(url: 'https://kavita.example', apiKey: 'key'),
          ),
          loginStatusProvider.overrideWithValue(LoginStatus.loggedIn),
          hasConnectionProvider.overrideWith((ref) => Stream.value(true)),
          downloadSettingsProvider.overrideWithBuild(
            (_, _) => const DownloadSettingsState(downloadCovers: false),
          ),
          syncWorkerAcquireTimeoutProvider.overrideWith((ref) => timeout),
          syncWorkerProvider.overrideWith((ref) {
            providerCalls++;
            return hung.future;
          }),
        ],
      );
      final connSub = container.listen(hasConnectionProvider, (_, _) {});
      addTearDown(connSub.close);
      await pumpEventQueue();
      final manager = container.read(syncManagerProvider.notifier);

      manager.refreshMetadataAndDetails(seriesId: 1);
      timeout = const Duration(seconds: 1);
      container.invalidate(syncWorkerAcquireTimeoutProvider);
      final secondRun = manager.refreshChapterProgress(chapterId: 2);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await pumpEventQueue();

      hung.complete(acceptedWorker);
      await secondRun.timeout(const Duration(seconds: 1));
      await pumpEventQueue();

      expect(providerCalls, 1);
      verify(
        acceptedWorker.runPhase(
          const SyncPhase.refreshChapterProgress(chapterId: 2),
        ),
      ).called(1);
      verifyNever(acceptedWorker.close());
      expect(phases, [const SyncPhase.refreshChapterProgress(chapterId: 2)]);
      expect(
        container
            .read(syncManagerProvider.notifier)
            .debugWorkerFutureStateCount,
        0,
      );
    },
  );

  test('failed worker close can be retried by a later quiesce', () async {
    var attempts = 0;
    when(oldWorker.runPhase(any)).thenAnswer((_) async {});
    when(oldWorker.close()).thenAnswer((_) {
      attempts++;
      return attempts == 1
          ? Future<void>.error(StateError('close failed'))
          : Future<void>.value();
    });

    loginStatus = LoginStatus.loggedIn;
    final container = createContainer();
    container.read(syncManagerProvider.notifier);
    connectivity.add(true);
    await pumpEventQueue();
    await waitForIdle(container);

    final coordinator = container.read(activeWorkCoordinatorProvider);
    await expectLater(
      coordinator.quiesce(serverInstanceId: 1, accountIds: {1}),
      throwsStateError,
    );
    await coordinator.resume(serverInstanceId: 1, accountIds: {1});
    await pumpEventQueue();

    await coordinator.quiesce(serverInstanceId: 1, accountIds: {1});
    expect(attempts, 2);
    await coordinator.resume(serverInstanceId: 1, accountIds: {1});
    await coordinator.quiesce(serverInstanceId: 1, accountIds: {1});
    expect(attempts, 2);
  });

  test('worker spawn failure recovers with fresh worker', () async {
    final freshWorker = MockSyncWorker();
    when(freshWorker.close()).thenAnswer((_) async {});
    var freshRuns = 0;
    when(freshWorker.runPhase(any)).thenAnswer((_) async {
      freshRuns++;
    });
    var providerCalls = 0;
    final container = ProviderContainer.test(
      overrides: [
        activeLocalUserIdProvider.overrideWith((ref) => 1),
        activeServerInstanceIdProvider.overrideWith((ref) => 1),
        activeCredentialProvider.overrideWithValue(
          const CredentialModel(url: 'https://kavita.example', apiKey: 'key'),
        ),
        loginStatusProvider.overrideWithValue(LoginStatus.loggedIn),
        hasConnectionProvider.overrideWith((ref) => Stream.value(true)),
        downloadSettingsProvider.overrideWithBuild(
          (_, _) => const DownloadSettingsState(downloadCovers: false),
        ),
        syncWorkerProvider.overrideWith((ref) {
          providerCalls++;
          return providerCalls == 1
              ? Future<SyncWorker>.error(StateError('spawn failed'))
              : Future<SyncWorker>.value(freshWorker);
        }),
      ],
    );
    final connSub = container.listen(hasConnectionProvider, (_, _) {});
    addTearDown(connSub.close);
    container.read(syncManagerProvider.notifier);
    await pumpEventQueue();
    for (var i = 0; i < 100 && freshRuns == 0; i++) {
      await pumpEventQueue();
    }
    expect(providerCalls, greaterThanOrEqualTo(2));
    expect(freshRuns, greaterThan(0));
  });
}
