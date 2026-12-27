import 'package:drift/drift.dart' show DatabaseConnection, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/experimental/persist.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/generated/l10n/app_localizations.dart';
import 'package:kover/models/server_registry.dart';
import 'package:kover/pages/settings/data_management_settings.dart';
import 'package:kover/riverpod/managers/download_manager/download_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/settings/download_settings.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/riverpod/repository/download_queue_repository.dart';
import 'package:kover/riverpod/repository/secure_storage.dart';
import 'package:kover/riverpod/repository/storage_repository.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/database_scope.dart';
import '../../utils/storage/memory_storage_adapter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late MemoryStorageAdapter baseStorage;
  late Storage<String, String> deviceStorage;

  final now = DateTime.utc(2026);
  final server = ServerRecord(
    id: 1,
    name: 'Home',
    url: 'https://home.example',
    createdAt: now,
    lastModified: now,
  );

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await seedScope(
      db,
      serverInstanceId: 1,
      userId: 1,
      remoteUserId: 10,
      username: 'alice',
    );
    await seedScope(
      db,
      serverInstanceId: 1,
      userId: 2,
      remoteUserId: 11,
      username: 'bob',
    );
    await seedScope(
      db,
      serverInstanceId: 2,
      userId: 3,
      remoteUserId: 20,
      username: 'carol',
    );
    baseStorage = MemoryStorageAdapter();
    deviceStorage = Storage<String, String>.inMemory();
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> seedQueues(WidgetTester tester) async {
    await tester.runAsync(() async {
      final queueRepository = DownloadQueueRepository(storage: deviceStorage);
      await queueRepository.writeQueue(1, {10, 11});
      await queueRepository.writeQueue(2, {12});
      await queueRepository.writeQueue(3, {20});
    });
  }

  Future<Map<int, Set<int>>> readQueues(WidgetTester tester) async {
    return (await tester.runAsync(
      () => DownloadQueueRepository(storage: deviceStorage).readQueues(),
    ))!;
  }

  Future<void> pumpDataManagement(
    WidgetTester tester, {
    required ServerRecord? activeServer,
    SyncState syncState = const SyncState.idle(),
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          secureStorageProvider.overrideWithValue(
            Storage<String, String>.inMemory(),
          ),
          baseStorageAdapterProvider.overrideWithValue(baseStorage),
          storageProvider.overrideWith((ref) async => deviceStorage),
          activeServerProvider.overrideWith((ref) => activeServer),
          activeServerInstanceIdProvider.overrideWith(
            (ref) => activeServer?.id,
          ),
          activeLocalUserIdProvider.overrideWithValue(1),
          syncManagerProvider.overrideWithBuild((_, _) => syncState),
          downloadManagerProvider.overrideWithBuild(
            (_, _) async => const DownloadManagerState(activeAccountId: 1),
          ),
          downloadSettingsProvider.overrideWithBuild(
            (_, _) => const DownloadSettingsState(),
          ),
          databaseSizeProvider.overrideWith((ref) async => 2048),
        ],
        child: const MaterialApp(
          localizationsDelegates: [
            ...AppLocalizations.localizationsDelegates,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: DataManagementSettings()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapClearButton(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<void> confirmClearDialog(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(label),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets(
    'shows active server scope, shared database section and storage size',
    (tester) async {
      await pumpDataManagement(tester, activeServer: server);

      expect(
        find.text('Data actions apply to the active server: Home'),
        findsOneWidget,
      );
      expect(find.text('https://home.example'), findsOneWidget);
      expect(find.text('Clear Active Server Downloads'), findsOneWidget);
      expect(find.text('Clear Active Server Covers'), findsOneWidget);
      expect(find.text('Clear Active Server Data'), findsOneWidget);
      expect(
        find.text('Shared Database (All Servers)'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Compacts the shared database file used by all servers and reclaims unused disk space.',
        ),
        findsOneWidget,
      );
      final sharedSection = find.byKey(
        const ValueKey('shared-database-actions'),
      );
      expect(
        find.descendant(
          of: sharedSection,
          matching: find.text('Reclaim Space'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: sharedSection,
          matching: find.text('Clear Active Server Data'),
        ),
        findsNothing,
      );
      expect(find.text('Storage Size: '), findsOneWidget);
      expect(
        find.text(
          'Includes the shared database file for all servers plus files stored for the active server.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('clear downloads confirmation discloses all account queues', (
    tester,
  ) async {
    await seedQueues(tester);
    await pumpDataManagement(tester, activeServer: server);

    await tapClearButton(tester, 'Clear Active Server Downloads');

    expect(find.text('Clear active server downloads?'), findsOneWidget);
    expect(
      find.textContaining('all accounts on the active server'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Covers and fonts for the active server'),
      findsOneWidget,
    );
    expect(
      find.textContaining('all data for other servers, are kept'),
      findsOneWidget,
    );
  });

  testWidgets('cancelling clear downloads keeps all queues', (tester) async {
    await seedQueues(tester);
    await pumpDataManagement(tester, activeServer: server);

    await tapClearButton(tester, 'Clear Active Server Downloads');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(await readQueues(tester), {
      1: {10, 11},
      2: {12},
      3: {20},
    });
  });

  testWidgets(
    'confirming clear downloads clears queues for all active server accounts',
    (tester) async {
      await seedQueues(tester);
      await pumpDataManagement(tester, activeServer: server);

      await tapClearButton(tester, 'Clear Active Server Downloads');
      await confirmClearDialog(tester, 'Clear Active Server Downloads');

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(await readQueues(tester), {
        3: {20},
      });
    },
  );

  testWidgets('cancelling clear active server data keeps data and queues', (
    tester,
  ) async {
    await seedQueues(tester);
    await pumpDataManagement(tester, activeServer: server);

    await tapClearButton(tester, 'Clear Active Server Data');
    expect(find.text('Clear active server data?'), findsOneWidget);
    expect(
      find.textContaining('every account on this server'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(await readQueues(tester), {
      1: {10, 11},
      2: {12},
      3: {20},
    });
    expect(await db.select(db.users).get(), hasLength(3));
  });

  testWidgets('disables actions while a clear operation is busy', (
    tester,
  ) async {
    await pumpDataManagement(
      tester,
      activeServer: server,
      syncState: SyncState.syncing(phases: {const SyncPhase.covers()}),
    );

    for (final label in const [
      'Clear Active Server Downloads',
      'Clear Active Server Covers',
      'Clear Active Server Data',
      'Reclaim Space',
    ]) {
      final button = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text(label),
          matching: find.byType(FilledButton),
        ),
      );
      expect(button.onPressed, isNull, reason: label);
    }
    expect(find.byTooltip('Database busy…'), findsNWidgets(4));
  });

  testWidgets('disables server data actions when no server is active', (
    tester,
  ) async {
    await pumpDataManagement(tester, activeServer: null);

    expect(
      find.text(
        'No active server selected. Add or switch to a server in Settings to manage its data.',
      ),
      findsOneWidget,
    );
    for (final label in const [
      'Clear Active Server Downloads',
      'Clear Active Server Covers',
      'Clear Active Server Data',
    ]) {
      final button = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text(label),
          matching: find.byType(FilledButton),
        ),
      );
      expect(button.onPressed, isNull, reason: label);
    }
    final reclaim = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Reclaim Space'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(reclaim.onPressed, isNotNull);
  });
}
