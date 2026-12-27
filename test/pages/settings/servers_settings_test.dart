import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/experimental/persist.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/generated/l10n/app_localizations.dart';
import 'package:kover/models/server_registry.dart';
import 'package:kover/models/server_registry_exceptions.dart';
import 'package:kover/models/user_model.dart';
import 'package:kover/pages/settings/servers_settings.dart';
import 'package:kover/riverpod/managers/download_manager/download_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/providers/auth.dart';
import 'package:kover/riverpod/providers/package_info.dart';
import 'package:kover/riverpod/providers/router.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/server_settings.dart';
import 'package:kover/riverpod/providers/settings/download_settings.dart';
import 'package:kover/riverpod/providers/settings/oneoffs.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/riverpod/repository/auth_repository.dart';
import 'package:kover/riverpod/repository/secure_storage.dart';
import 'package:kover/riverpod/repository/server_registry_repository.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mockito/annotations.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:mockito/mockito.dart';

import '../../utils/storage/memory_storage_adapter.dart';

@GenerateNiceMocks([
  MockSpec<AuthRepository>(),
  MockSpec<ServerRegistryRepository>(),
  MockSpec<StorageAdapter>(),
])
import 'servers_settings_test.mocks.dart';

class _RouterSettingsApp extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      routerConfig: ref.watch(routerProvider),
      localizationsDelegates: const [
        ...AppLocalizations.localizationsDelegates,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late Storage<String, String> secureStorage;
  late MemoryStorageAdapter baseStorage;

  setUpAll(() {
    provideDummy<UserModel>(const UserModel(id: 0, username: ''));
    provideDummy<ServerRegistryState>(const ServerRegistryState());
  });

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    secureStorage = Storage<String, String>.inMemory();
    baseStorage = MemoryStorageAdapter();
  });

  tearDown(() async {
    await db.close();
  });

  ServerRecord serverRecord({
    required int id,
    String? name,
    required String url,
    Map<String, String> customHeaders = const {},
    bool ignoreCertificateValidation = false,
  }) {
    final now = DateTime.utc(2026);
    return ServerRecord(
      id: id,
      name: name,
      url: url,
      customHeaders: customHeaders,
      ignoreCertificateValidation: ignoreCertificateValidation,
      createdAt: now,
      lastModified: now,
    );
  }

  AccountRecord accountRecord({
    required int id,
    required int serverId,
    required int remoteId,
    required String username,
    required String apiKey,
  }) {
    final now = DateTime.utc(2026);
    return AccountRecord(
      id: id,
      serverInstanceId: serverId,
      remoteUserId: remoteId,
      username: username,
      apiKey: apiKey,
      createdAt: now,
      lastModified: now,
    );
  }

  ServerRegistryState registryState() {
    return ServerRegistryState(
      servers: {
        1: serverRecord(id: 1, name: 'Home', url: 'https://home.example'),
        2: serverRecord(id: 2, url: 'https://other.example'),
      },
      accounts: {
        1: accountRecord(
          id: 1,
          serverId: 1,
          remoteId: 10,
          username: 'alice',
          apiKey: 'alice-key',
        ),
        2: accountRecord(
          id: 2,
          serverId: 1,
          remoteId: 11,
          username: 'bob',
          apiKey: 'bob-key',
        ),
        3: accountRecord(
          id: 3,
          serverId: 2,
          remoteId: 20,
          username: 'carol',
          apiKey: 'carol-key',
        ),
      },
      selectedAccountId: 1,
      lastAccountIdByServer: {1: 1, 2: 3},
      nextServerId: 3,
      nextAccountId: 4,
    );
  }

  Future<void> seedRegistry([ServerRegistryState? state]) async {
    final registry = state ?? registryState();
    for (final server in registry.servers.values) {
      await db
          .into(db.servers)
          .insert(
            ServersCompanion.insert(
              id: Value(server.id),
              name: Value(server.name),
              created: Value(server.createdAt),
              lastModified: Value(server.lastModified),
            ),
          );
    }
    for (final account in registry.accounts.values) {
      await db
          .into(db.users)
          .insert(
            UsersCompanion.insert(
              id: Value(account.id),
              serverInstanceId: account.serverInstanceId,
              remoteId: account.remoteUserId,
              username: account.username,
              created: Value(account.createdAt),
              lastModified: Value(account.lastModified),
            ),
          );
    }
    await secureStorage.write(
      ServerRegistryRepository.registryKey,
      jsonEncode(registry.toJson()),
      const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
    );
  }

  Future<ProviderContainer> pumpSettings(
    WidgetTester tester, {
    List<Override> overrides = const [],
    StorageAdapter? storage,
  }) async {
    final container = ProviderContainer.test(
      overrides: [
        databaseProvider.overrideWithValue(db),
        secureStorageProvider.overrideWithValue(secureStorage),
        baseStorageAdapterProvider.overrideWithValue(storage ?? baseStorage),
        ...overrides,
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: [
            ...AppLocalizations.localizationsDelegates,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: ServersSettings()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> openAccountAction(
    WidgetTester tester,
    Finder accountTile,
    String actionLabel,
  ) async {
    await tester.tap(
      find.descendant(
        of: accountTile,
        matching: find.byTooltip('Account actions'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(actionLabel));
    await tester.pumpAndSettle();
  }

  Finder tileFor(String username) {
    return find.ancestor(
      of: find.text(username),
      matching: find.byType(ListTile),
    );
  }

  void stubVerify(MockAuthRepository auth, UserModel user) {
    when(
      auth.verifyAccount(
        url: anyNamed('url'),
        apiKey: anyNamed('apiKey'),
        customHeaders: anyNamed('customHeaders'),
        ignoreCertificateValidation: anyNamed('ignoreCertificateValidation'),
      ),
    ).thenAnswer((_) async => user);
  }

  testWidgets('shows only users with schemeless server subtitles', (
    tester,
  ) async {
    await seedRegistry();
    await pumpSettings(tester);

    expect(find.text('Users'), findsOneWidget);
    expect(find.text('alice'), findsOneWidget);
    expect(find.text('bob'), findsOneWidget);
    expect(find.text('carol'), findsOneWidget);
    expect(find.text('home.example'), findsNWidgets(2));
    expect(find.text('other.example'), findsOneWidget);
    expect(find.text('Home'), findsNothing);
    expect(find.text('https://home.example'), findsNothing);
  });

  testWidgets('switches active account', (tester) async {
    await seedRegistry();
    final container = await pumpSettings(tester);

    final bobTile = tileFor('bob');
    await tester.tap(
      find.descendant(of: bobTile, matching: find.text('Switch')),
    );
    await tester.pumpAndSettle();

    expect(container.read(activeAccountProvider)?.id, 2);
    expect(
      find.descendant(of: bobTile, matching: find.text('Active')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tileFor('alice'), matching: find.text('Active')),
      findsNothing,
    );
  });

  testWidgets('removing an account warns about unsynced data', (
    tester,
  ) async {
    await seedRegistry();
    final container = await pumpSettings(tester);

    await openAccountAction(tester, tileFor('bob'), 'Remove User');
    expect(find.text('Remove user?'), findsOneWidget);
    expect(find.textContaining('unsynced'), findsOneWidget);
    expect(
      find.textContaining(
        'Downloaded files and catalog data for the server are kept.',
      ),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Remove User'),
      ),
    );
    await tester.pumpAndSettle();

    expect(container.read(activeAccountProvider)?.id, 1);
    expect(
      container.read(serverRegistryProvider).requireValue.accounts.keys,
      [1, 3],
    );
    expect((await db.select(db.users).get()).map((row) => row.id), [1, 3]);
  });

  testWidgets('removing the last account on a server removes its data', (
    tester,
  ) async {
    await seedRegistry();
    final container = await pumpSettings(tester);

    await openAccountAction(tester, tileFor('carol'), 'Remove User');
    expect(
      find.textContaining('all local data for its server'),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Remove User'),
      ),
    );
    await tester.pumpAndSettle();

    final state = container.read(serverRegistryProvider).requireValue;
    expect(state.servers.keys, [1]);
    expect(state.accounts.keys, [1, 2]);
    expect(container.read(activeAccountProvider)?.id, 1);
    expect((await db.select(db.servers).get()).map((row) => row.id), [1]);
  });

  testWidgets('empty state opens the add user sheet', (tester) async {
    await pumpSettings(tester);

    expect(find.text('No users added yet.'), findsOneWidget);
    await tester.tap(find.text('Add User'));
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Add User'), findsWidgets);
    expect(find.text('Base URL'), findsOneWidget);
    expect(find.text('API Key'), findsOneWidget);
    expect(find.text('Manage Headers'), findsOneWidget);
    expect(find.byTooltip('Show API key'), findsOneWidget);
    expect(find.byType(SliverAppBar), findsOneWidget);
  });

  testWidgets('add user sheet suggests known servers and their transport', (
    tester,
  ) async {
    final auth = MockAuthRepository();
    stubVerify(auth, const UserModel(id: 12, username: 'dave'));
    await seedRegistry(
      ServerRegistryState(
        servers: {
          1: serverRecord(
            id: 1,
            name: 'Home',
            url: 'https://home.example',
            customHeaders: const {'X-Test': '1'},
            ignoreCertificateValidation: true,
          ),
          2: serverRecord(id: 2, url: 'https://other.example'),
        },
        accounts: {
          1: accountRecord(
            id: 1,
            serverId: 1,
            remoteId: 10,
            username: 'alice',
            apiKey: 'alice-key',
          ),
        },
        selectedAccountId: 1,
        lastAccountIdByServer: {1: 1},
        nextServerId: 3,
        nextAccountId: 2,
      ),
    );
    final container = await pumpSettings(
      tester,
      overrides: [authRepositoryProvider.overrideWithValue(auth)],
    );

    await tester.tap(find.text('Add User'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField).at(0));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Other'), findsNothing);
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    expect(
      tester.widget<TextField>(fields.at(0)).controller?.text,
      'https://home.example',
    );
    await tester.enterText(fields.at(1), 'dave-key');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    verify(
      auth.verifyAccount(
        url: 'https://home.example',
        apiKey: 'dave-key',
        customHeaders: const {'X-Test': '1'},
        ignoreCertificateValidation: true,
      ),
    ).called(1);
    final state = container.read(serverRegistryProvider).requireValue;
    expect(state.servers.keys, [1, 2]);
    expect(state.accounts[2]?.username, 'dave');
    expect(state.accounts[2]?.serverInstanceId, 1);
  });

  testWidgets('edit user sheet hides current key and overrides it', (
    tester,
  ) async {
    final auth = MockAuthRepository();
    stubVerify(auth, const UserModel(id: 11, username: 'bob'));
    await seedRegistry();
    final container = await pumpSettings(
      tester,
      overrides: [authRepositoryProvider.overrideWithValue(auth)],
    );

    await openAccountAction(tester, tileFor('bob'), 'Edit User');
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Edit User'),
      ),
      findsOneWidget,
    );
    final fields = find.byType(TextField);
    expect(
      tester.widget<TextField>(fields.at(0)).controller?.text,
      'https://home.example',
    );
    expect(tester.widget<TextField>(fields.at(1)).controller?.text, isEmpty);
    expect(find.text('Leave blank to keep current'), findsOneWidget);
    expect(find.text('bob-key'), findsNothing);

    await tester.enterText(fields.at(1), 'new-bob-key');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
    expect(container.read(activeAccountProvider)?.id, 1);
    final state = container.read(serverRegistryProvider).requireValue;
    expect(state.accounts[2]?.apiKey, 'new-bob-key');
    verify(
      auth.verifyAccount(
        url: 'https://home.example',
        apiKey: 'new-bob-key',
        customHeaders: const <String, String>{},
        ignoreCertificateValidation: false,
      ),
    ).called(1);
  });

  testWidgets('edit user blank key keeps current key while updating server', (
    tester,
  ) async {
    final auth = MockAuthRepository();
    stubVerify(auth, const UserModel(id: 11, username: 'bob'));
    await seedRegistry();
    final container = await pumpSettings(
      tester,
      overrides: [authRepositoryProvider.overrideWithValue(auth)],
    );

    await openAccountAction(tester, tileFor('bob'), 'Edit User');
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'HTTPS://Moved.Example/');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    verify(
      auth.verifyAccount(
        url: 'https://moved.example',
        apiKey: 'bob-key',
        customHeaders: const <String, String>{},
        ignoreCertificateValidation: false,
      ),
    ).called(1);
    final state = container.read(serverRegistryProvider).requireValue;
    expect(state.servers[1]?.url, 'https://moved.example');
    expect(state.accounts[2]?.apiKey, 'bob-key');
  });

  testWidgets('edit user shows duplicate URL error', (tester) async {
    await seedRegistry();
    final container = await pumpSettings(tester);

    await openAccountAction(tester, tileFor('carol'), 'Edit User');
    await tester.enterText(
      find.byType(TextField).at(0),
      'https://home.example',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('A server with this URL already exists.'), findsOneWidget);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(
      container.read(serverRegistryProvider).requireValue.servers[2]?.url,
      'https://other.example',
    );
  });

  testWidgets('updating an account API key shows an account mismatch error', (
    tester,
  ) async {
    final auth = MockAuthRepository();
    stubVerify(auth, const UserModel(id: 99, username: 'other'));
    await seedRegistry();
    final container = await pumpSettings(
      tester,
      overrides: [authRepositoryProvider.overrideWithValue(auth)],
    );

    await openAccountAction(tester, tileFor('bob'), 'Edit User');
    await tester.enterText(find.byType(TextField).at(1), 'other-key');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(
      find.text('This API key belongs to a different account on this server.'),
      findsOneWidget,
    );
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(
      container.read(serverRegistryProvider).requireValue.accounts[2]?.apiKey,
      'bob-key',
    );
  });

  testWidgets('switch action disables while working and shows errors', (
    tester,
  ) async {
    final state = registryState();
    final repository = MockServerRegistryRepository();
    final writeCompleter = Completer<void>();
    when(repository.loadOrSeed()).thenAnswer((_) async => state);
    when(repository.writeRegistry(any))
        .thenAnswer((_) => writeCompleter.future);
    final container = await pumpSettings(
      tester,
      overrides: [
        serverRegistryRepositoryProvider.overrideWithValue(repository),
      ],
    );
    await tester.pumpAndSettle();

    final bobTile = tileFor('bob');
    await tester.tap(
      find.descendant(of: bobTile, matching: find.text('Switch')),
    );
    await tester.pump();

    final pendingButton = tester.widget<TextButton>(
      find.descendant(
        of: bobTile,
        matching: find.widgetWithText(TextButton, 'Switch'),
      ),
    );
    expect(pendingButton.onPressed, isNull);
    expect(find.text('Connection Error'), findsNothing);

    writeCompleter.completeError(StateError('write failed'));
    await tester.pumpAndSettle();

    expect(find.text('Connection Error'), findsOneWidget);
    expect(container.read(activeAccountProvider)?.id, 1);
    final retryButton = tester.widget<TextButton>(
      find.descendant(
        of: bobTile,
        matching: find.widgetWithText(TextButton, 'Switch'),
      ),
    );
    expect(retryButton.onPressed, isNotNull);
  });

  testWidgets('shows the active server version badge', (tester) async {
    await seedRegistry();
    await pumpSettings(
      tester,
      overrides: [
        serverVersionProvider.overrideWith(
          (ref) => Stream<String?>.value('0.9.2'),
        ),
      ],
    );

    expect(find.text('v0.9.2'), findsOneWidget);
  });

  testWidgets('shows unsupported server version warning tooltip', (
    tester,
  ) async {
    await seedRegistry();
    await pumpSettings(
      tester,
      overrides: [
        serverVersionProvider.overrideWith(
          (ref) => Stream<String?>.value('0.9.0'),
        ),
      ],
    );

    expect(find.text('v0.9.0'), findsOneWidget);
    expect(
      find.byTooltip(
        'This version of Kover uses the API definition for Kavita 0.9.2. Some features may not work as expected.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('corrupt registry shows registry error and recovers on retry', (
    tester,
  ) async {
    final repository = MockServerRegistryRepository();
    var loadCalls = 0;
    when(repository.loadOrSeed()).thenAnswer((_) async {
      loadCalls++;
      if (loadCalls == 1) {
        throw CorruptServerRegistryException(StateError('corrupt'));
      }
      return registryState();
    });
    await pumpSettings(
      tester,
      overrides: [
        serverRegistryRepositoryProvider.overrideWithValue(repository),
      ],
    );

    expect(find.text('Server List Corrupted'), findsOneWidget);
    expect(find.textContaining('corrupted'), findsOneWidget);
    expect(find.text('Connection Error'), findsNothing);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('alice'), findsOneWidget);
    expect(loadCalls, 2);
  });

  testWidgets('adds an account for a new server and selects it', (
    tester,
  ) async {
    final auth = MockAuthRepository();
    stubVerify(auth, const UserModel(id: 42, username: 'alice'));
    final container = await pumpSettings(
      tester,
      overrides: [authRepositoryProvider.overrideWithValue(auth)],
    );

    await tester.tap(find.text('Add User'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'HTTPS://New.Example/kavita/');
    await tester.enterText(fields.at(1), 'secret-key');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
    final state = container.read(serverRegistryProvider).requireValue;
    expect(state.servers[1]?.url, 'https://new.example/kavita');
    expect(state.servers[1]?.name, isNull);
    expect(container.read(activeAccountProvider)?.username, 'alice');
    expect(container.read(activeServerProvider)?.id, 1);
    expect(await db.select(db.servers).get(), hasLength(1));
    expect(await db.select(db.users).get(), hasLength(1));
  });

  testWidgets('add user shows invalid credentials error', (tester) async {
    final auth = MockAuthRepository();
    when(
      auth.verifyAccount(
        url: anyNamed('url'),
        apiKey: anyNamed('apiKey'),
        customHeaders: anyNamed('customHeaders'),
        ignoreCertificateValidation: anyNamed('ignoreCertificateValidation'),
      ),
    ).thenThrow(InvalidCredentialsException());
    final container = await pumpSettings(
      tester,
      overrides: [authRepositoryProvider.overrideWithValue(auth)],
    );

    await tester.tap(find.text('Add User'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'https://bad.example');
    await tester.enterText(fields.at(1), 'wrong-key');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Invalid API Key'), findsOneWidget);
    expect(
      container.read(serverRegistryProvider).requireValue.servers,
      isEmpty,
    );
    expect(await db.select(db.servers).get(), isEmpty);
  });

  testWidgets('surfaces cleanup warning and retries removal cleanup', (
    tester,
  ) async {
    final storage = MockStorageAdapter();
    var deleteCalls = 0;
    when(storage.deletePrefix(any)).thenAnswer((_) async {
      deleteCalls++;
      if (deleteCalls == 1) throw StateError('disk');
    });
    await seedRegistry();
    await pumpSettings(tester, storage: storage);

    await openAccountAction(tester, tileFor('carol'), 'Remove User');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Remove User'),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Removed, but some local files could not be deleted.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(deleteCalls, 2);
    expect(find.text('Cleanup completed.'), findsOneWidget);
  });

  testWidgets('shows full URL for unnamed subpath server', (tester) async {
    await seedRegistry(
      ServerRegistryState(
        servers: {
          1: serverRecord(id: 1, url: 'https://example.com/kavita'),
        },
        accounts: {
          1: accountRecord(
            id: 1,
            serverId: 1,
            remoteId: 10,
            username: 'alice',
            apiKey: 'alice-key',
          ),
        },
        selectedAccountId: 1,
        lastAccountIdByServer: {1: 1},
        nextServerId: 2,
        nextAccountId: 2,
      ),
    );
    await pumpSettings(tester);

    expect(find.text('example.com/kavita'), findsOneWidget);
    await openAccountAction(tester, tileFor('alice'), 'Edit User');
    expect(
      tester.widget<TextField>(find.byType(TextField).at(0)).controller?.text,
      'https://example.com/kavita',
    );
  });

  testWidgets('disables API key visibility toggle while saving', (
    tester,
  ) async {
    final auth = MockAuthRepository();
    final verification = Completer<UserModel>();
    when(
      auth.verifyAccount(
        url: anyNamed('url'),
        apiKey: anyNamed('apiKey'),
        customHeaders: anyNamed('customHeaders'),
        ignoreCertificateValidation: anyNamed('ignoreCertificateValidation'),
      ),
    ).thenAnswer((_) => verification.future);
    await pumpSettings(
      tester,
      overrides: [authRepositoryProvider.overrideWithValue(auth)],
    );

    await tester.tap(find.text('Add User'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'https://new.example');
    await tester.enterText(fields.at(1), 'secret-key');
    await tester.tap(find.text('Save'));
    await tester.pump();

    final toggle = tester.widget<IconButton>(
      find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == 'Show API key',
      ),
    );
    expect(toggle.onPressed, isNull);

    verification.complete(const UserModel(id: 42, username: 'alice'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('active removal warning survives router reset and retries', (
    tester,
  ) async {
    final storage = MockStorageAdapter();
    var deleteCalls = 0;
    when(storage.deletePrefix(any)).thenAnswer((_) async {
      deleteCalls++;
      if (deleteCalls == 1) throw StateError('disk');
    });
    await seedRegistry(
      ServerRegistryState(
        servers: {
          1: serverRecord(id: 1, name: 'Home', url: 'https://home.example'),
          2: serverRecord(id: 2, url: 'https://other.example'),
        },
        accounts: {
          1: accountRecord(
            id: 1,
            serverId: 1,
            remoteId: 10,
            username: 'alice',
            apiKey: 'alice-key',
          ),
          2: accountRecord(
            id: 2,
            serverId: 2,
            remoteId: 20,
            username: 'carol',
            apiKey: 'carol-key',
          ),
        },
        selectedAccountId: 1,
        lastAccountIdByServer: {1: 1, 2: 2},
        nextServerId: 3,
        nextAccountId: 3,
      ),
    );
    final container = ProviderContainer.test(
      overrides: [
        databaseProvider.overrideWithValue(db),
        secureStorageProvider.overrideWithValue(secureStorage),
        baseStorageAdapterProvider.overrideWithValue(storage),
        loginStatusProvider.overrideWith(
          (ref) => LoginStatus.noCredentials,
        ),
        oneOffsProvider.overrideWithBuild(
          (_, _) => const OneOffsState(
            monitoringOptOutPopupShown: true,
            downloadClearedPopupShown: true,
          ),
        ),
        packageInfoProvider.overrideWith(
          (ref) async => PackageInfo(
            appName: 'Kover',
            packageName: 'kover',
            version: '1.0.0',
            buildNumber: '1',
          ),
        ),
        databaseSizeProvider.overrideWith((ref) async => 0),
        syncManagerProvider.overrideWithBuild(
          (_, _) => const SyncState.idle(),
        ),
        downloadManagerProvider.overrideWithBuild(
          (_, _) async => const DownloadManagerState(activeAccountId: 1),
        ),
        downloadSettingsProvider.overrideWithBuild(
          (_, _) => const DownloadSettingsState(),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const _RouterSettingsApp(),
      ),
    );
    await tester.pumpAndSettle();
    container.read(routerProvider).go('/menu/settings');
    await tester.pumpAndSettle();
    expect(find.text('home.example'), findsOneWidget);

    await openAccountAction(tester, tileFor('alice'), 'Remove User');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Remove User'),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find
          .text('Removed, but some local files could not be deleted.')
          .evaluate()
          .isNotEmpty) {
        break;
      }
    }

    expect(find.text('home.example'), findsNothing);
    expect(container.read(activeServerProvider)?.id, 2);
    expect(
      find.text('Removed, but some local files could not be deleted.'),
      findsOneWidget,
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    await tester.tap(find.text('Retry'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('Cleanup completed.').evaluate().isNotEmpty) break;
    }
    expect(deleteCalls, 2);
    expect(find.text('Cleanup completed.'), findsOneWidget);
  });
}
