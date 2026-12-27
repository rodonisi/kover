import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/credential_model.dart';
import 'package:kover/models/server_registry.dart';
import 'package:kover/riverpod/managers/download_manager/download_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_worker.dart';
import 'package:kover/riverpod/providers/auth.dart';
import 'package:kover/riverpod/providers/connectivity.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/settings/download_settings.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import '../../helpers/database_scope.dart';

@GenerateNiceMocks([MockSpec<SyncWorker>()])
import 'clear_sync_resume_test.mocks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase database;
  late MockSyncWorker syncWorker;
  late StreamController<bool> connectivity;
  late int runCount;

  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    await seedScope(database);
    syncWorker = MockSyncWorker();
    when(syncWorker.close()).thenAnswer((_) async {});
    runCount = 0;
    when(syncWorker.runPhase(any)).thenAnswer((_) async {
      runCount++;
    });
    connectivity = StreamController<bool>.broadcast();
  });

  tearDown(() async {
    unawaited(connectivity.close());
    await database.close();
  });

  Future<ProviderContainer> buildContainer() async {
    final now = DateTime.utc(2026);
    final container = ProviderContainer.test(
      overrides: [
        databaseProvider.overrideWithValue(database),
        activeLocalUserIdProvider.overrideWithValue(1),
        activeServerInstanceIdProvider.overrideWithValue(1),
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
        loginStatusProvider.overrideWithValue(LoginStatus.loggedIn),
        hasConnectionProvider.overrideWith((ref) => connectivity.stream),
        downloadSettingsProvider.overrideWithBuild(
          (_, _) => const DownloadSettingsState(downloadCovers: false),
        ),
        downloadManagerProvider.overrideWithBuild(
          (_, _) async => const DownloadManagerState(activeAccountId: 1),
        ),
        syncWorkerProvider.overrideWith((ref) async => syncWorker),
      ],
    );
    container.listen(hasConnectionProvider, (_, _) {});
    connectivity.add(true);
    await pumpEventQueue();
    container.read(syncManagerProvider.notifier);
    await pumpEventQueue();
    if (runCount == 0) {
      await container.read(syncManagerProvider.notifier).fullSync();
    }
    for (
      var i = 0;
      i < 50 && container.read(syncManagerProvider) is! IdleState;
      i++
    ) {
      await pumpEventQueue();
    }
    return container;
  }

  test('clear covers does not auto-refetch cleared data', () async {
    final container = await buildContainer();
    final before = runCount;
    expect(before, greaterThan(0));
    final sub = container.listen(clearCoversProvider, (_, _) {});
    addTearDown(sub.close);

    await container.read(clearCoversProvider.notifier).clearCovers();
    await pumpEventQueue();

    expect(runCount, before);
    expect(await container.read(clearCoversProvider.future), isNotNull);
  });

  test('clear database does not auto-refetch cleared data', () async {
    final container = await buildContainer();
    final before = runCount;
    expect(before, greaterThan(0));
    final sub = container.listen(clearDatabaseProvider, (_, _) {});
    addTearDown(sub.close);

    await container.read(clearDatabaseProvider.notifier).clearDatabase();
    await pumpEventQueue();

    expect(runCount, before);
  });
}
