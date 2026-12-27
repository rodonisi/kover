import 'dart:io';

import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/generated/l10n/app_localizations.dart';
import 'package:kover/models/server_registry.dart';
import 'package:kover/models/server_registry_exceptions.dart';
import 'package:kover/riverpod/providers/auth.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/repository/server_registry_repository.dart';
import 'package:kover/widgets/util/login_guard.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

@GenerateNiceMocks([MockSpec<Openapi>(), MockSpec<ServerRegistryRepository>()])
import 'login_guard_test.mocks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime.utc(2026);
  final serverRecord = ServerRecord(
    id: 1,
    name: 'Home',
    url: 'https://home.example',
    createdAt: now,
    lastModified: now,
  );
  final account = AccountRecord(
    id: 1,
    serverInstanceId: 1,
    remoteUserId: 42,
    username: 'alice',
    apiKey: 'bad-key',
    createdAt: now,
    lastModified: now,
  );

  setUpAll(() {
    provideDummy<Response<UserDto>>(
      Response(http.Response('', 200), const UserDto()),
    );
    provideDummy<ServerRegistryState>(const ServerRegistryState());
  });

  List<Override> throwingActiveOverrides() => [
    activeServerProvider.overrideWith(
      (ref) => throw StateError('activeServerProvider read'),
    ),
    activeAccountProvider.overrideWith(
      (ref) => throw StateError('activeAccountProvider read'),
    ),
    activeCredentialProvider.overrideWith(
      (ref) => throw StateError('activeCredentialProvider read'),
    ),
    activeLocalUserIdProvider.overrideWith(
      (ref) => throw StateError('activeLocalUserIdProvider read'),
    ),
    activeServerInstanceIdProvider.overrideWith(
      (ref) => throw StateError('activeServerInstanceIdProvider read'),
    ),
    activeRemoteUserIdProvider.overrideWith(
      (ref) => throw StateError('activeRemoteUserIdProvider read'),
    ),
    apiKeyProvider.overrideWith(
      (ref) => throw StateError('apiKeyProvider read'),
    ),
  ];

  ServerRegistryState registryWithAccount() {
    return ServerRegistryState(
      servers: {1: serverRecord},
      accounts: {1: account},
      selectedAccountId: 1,
      lastAccountIdByServer: {1: 1},
      nextServerId: 2,
      nextAccountId: 2,
    );
  }

  Future<void> pumpGuard(
    WidgetTester tester,
    ProviderContainer container,
  ) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: [
            ...AppLocalizations.localizationsDelegates,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: LoginGuard(child: Text('Protected content')),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> pumpUntilFound(
    WidgetTester tester,
    Finder finder, {
    int attempts = 40,
  }) async {
    for (var i = 0; i < attempts; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (finder.evaluate().isNotEmpty) return;
    }
    fail('Timed out waiting for $finder');
  }

  testWidgets('renders the child when logged in without reading active data', (
    tester,
  ) async {
    final container = ProviderContainer.test(
      overrides: [
        loginStatusProvider.overrideWith(
          (ref) => LoginStatus.loggedIn,
        ),
        ...throwingActiveOverrides(),
      ],
    );
    addTearDown(container.dispose);

    await pumpGuard(tester, container);

    expect(find.text('Protected content'), findsOneWidget);
  });

  testWidgets(
    'shows a loading indicator without reading active data',
    (tester) async {
      final container = ProviderContainer.test(
        overrides: [
          loginStatusProvider.overrideWith(
            (ref) => LoginStatus.loading,
          ),
          ...throwingActiveOverrides(),
        ],
      );
      addTearDown(container.dispose);

      await pumpGuard(tester, container);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Protected content'), findsNothing);
    },
  );

  testWidgets('no credentials state opens the add user sheet', (
    tester,
  ) async {
    final repository = MockServerRegistryRepository();
    when(repository.loadOrSeed()).thenAnswer(
      (_) async => const ServerRegistryState(),
    );
    final container = ProviderContainer.test(
      overrides: [
        serverRegistryRepositoryProvider.overrideWithValue(repository),
        loginStatusProvider.overrideWith(
          (ref) => LoginStatus.noCredentials,
        ),
        ...throwingActiveOverrides(),
      ],
    );
    addTearDown(container.dispose);

    await pumpGuard(tester, container);

    expect(
      find.text(
        'No active user. Add a user or choose one in Settings.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Add User'));
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Add User'),
      ),
      findsOneWidget,
    );
    expect(find.text('Base URL'), findsOneWidget);
  });

  testWidgets(
    'invalid credentials opens update API key for the active account',
    (
      tester,
    ) async {
      final container = ProviderContainer.test(
        overrides: [
          loginStatusProvider.overrideWith(
            (ref) => LoginStatus.invalidCredentials,
          ),
          activeServerProvider.overrideWith((ref) => serverRecord),
          activeAccountProvider.overrideWith((ref) => account),
          activeCredentialProvider.overrideWith(
            (ref) => throw StateError('activeCredentialProvider read'),
          ),
        ],
      );
      addTearDown(container.dispose);
      await pumpGuard(tester, container);

      expect(find.text('Invalid API Key'), findsOneWidget);
      await tester.tap(find.text('Update API Key'));
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Edit User'),
        ),
        findsOneWidget,
      );
      expect(find.text('API Key'), findsOneWidget);
      expect(find.text('Leave blank to keep current'), findsOneWidget);
      expect(find.text('alice'), findsOneWidget);
    },
  );

  testWidgets('certificate error opens edit user for the active account', (
    tester,
  ) async {
    final container = ProviderContainer.test(
      overrides: [
        loginStatusProvider.overrideWith(
          (ref) => LoginStatus.certificateError,
        ),
        activeServerProvider.overrideWith((ref) => serverRecord),
        activeAccountProvider.overrideWith((ref) => account),
      ],
    );
    addTearDown(container.dispose);
    await pumpGuard(tester, container);

    expect(find.text('Invalid Certificate'), findsOneWidget);
    await tester.tap(find.text('Edit User'));
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Edit User'),
      ),
      findsOneWidget,
    );
    expect(find.text('Base URL'), findsOneWidget);
  });

  testWidgets(
    'corrupt registry error shows registry copy and recovers on retry',
    (
      tester,
    ) async {
      final repository = MockServerRegistryRepository();
      var loadCalls = 0;
      when(repository.loadOrSeed()).thenAnswer((_) async {
        loadCalls++;
        if (loadCalls == 1) {
          throw CorruptServerRegistryException(StateError('corrupt'));
        }
        return registryWithAccount();
      });
      final client = MockOpenapi();
      when(client.apiAccountGet()).thenAnswer(
        (_) async => Response(
          http.Response('', 200),
          const UserDto(id: 42, username: 'alice'),
        ),
      );
      final container = ProviderContainer.test(
        overrides: [
          serverRegistryRepositoryProvider.overrideWithValue(repository),
          restClientProvider.overrideWith((ref) => client),
        ],
      );
      addTearDown(container.dispose);
      await pumpGuard(tester, container);
      await pumpUntilFound(tester, find.text('Server List Corrupted'));

      expect(
        find.textContaining('saved server list is corrupted'),
        findsOneWidget,
      );
      expect(find.text('Connection Error'), findsNothing);

      await tester.tap(find.text('Retry'));
      await pumpUntilFound(tester, find.text('Protected content'));

      expect(loadCalls, 2);
    },
  );

  testWidgets('connection error retry reloads registry and recovers', (
    tester,
  ) async {
    final repository = MockServerRegistryRepository();
    var loadCalls = 0;
    when(repository.loadOrSeed()).thenAnswer((_) async {
      loadCalls++;
      return registryWithAccount();
    });
    final client = MockOpenapi();
    var apiCalls = 0;
    when(client.apiAccountGet()).thenAnswer((_) async {
      apiCalls++;
      if (apiCalls == 1) throw const SocketException('offline');
      return Response(
        http.Response('', 200),
        const UserDto(id: 42, username: 'alice'),
      );
    });
    final container = ProviderContainer.test(
      overrides: [
        serverRegistryRepositoryProvider.overrideWithValue(repository),
        restClientProvider.overrideWith((ref) => client),
      ],
    );
    addTearDown(container.dispose);
    await pumpGuard(tester, container);
    await pumpUntilFound(tester, find.text('Connection Error'));

    await tester.tap(find.text('Retry'));
    await pumpUntilFound(tester, find.text('Protected content'));

    expect(loadCalls, 2);
    expect(apiCalls, 2);
  });
}
