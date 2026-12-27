import 'dart:async';
import 'dart:io';

import 'package:chopper/chopper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/models/credential_model.dart';
import 'package:kover/models/server_registry.dart';
import 'package:kover/models/user_model.dart';
import 'package:kover/riverpod/providers/auth.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/repository/annotation_repository.dart';
import 'package:kover/riverpod/repository/auth_repository.dart';
import 'package:kover/riverpod/repository/server_registry_repository.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

@GenerateNiceMocks([
  MockSpec<Openapi>(),
  MockSpec<AnnotationRepository>(),
  MockSpec<AuthRepository>(),
  MockSpec<ServerRegistryRepository>(),
])
import 'auth_test.mocks.dart';

AccountRecord _account(
  int id, {
  required int serverInstanceId,
  required int remoteUserId,
  required String username,
  required String apiKey,
}) {
  final now = DateTime.utc(2026);
  return AccountRecord(
    id: id,
    serverInstanceId: serverInstanceId,
    remoteUserId: remoteUserId,
    username: username,
    apiKey: apiKey,
    createdAt: now,
    lastModified: now,
  );
}

ServerRecord _server(
  int id, {
  required String url,
  bool ignoreCertificateValidation = false,
  Map<String, String> customHeaders = const {},
}) {
  final now = DateTime.utc(2026);
  return ServerRecord(
    id: id,
    url: url,
    customHeaders: customHeaders,
    ignoreCertificateValidation: ignoreCertificateValidation,
    createdAt: now,
    lastModified: now,
  );
}

ServerRegistryState _registryWithAccount({
  String url = 'https://example.com',
  String apiKey = 'valid_api_key',
}) {
  return ServerRegistryState(
    servers: {1: _server(1, url: url)},
    accounts: {
      10: _account(
        10,
        serverInstanceId: 1,
        remoteUserId: 42,
        username: 'test_user',
        apiKey: apiKey,
      ),
    },
    selectedAccountId: 10,
    lastAccountIdByServer: {1: 10},
    nextServerId: 2,
    nextAccountId: 11,
  );
}

ServerRegistryState _registryWithTwoServersSameRemote() {
  return ServerRegistryState(
    servers: {
      1: _server(1, url: 'https://first.example'),
      2: _server(2, url: 'https://second.example'),
    },
    accounts: {
      10: _account(
        10,
        serverInstanceId: 1,
        remoteUserId: 42,
        username: 'test_user',
        apiKey: 'first-key',
      ),
      20: _account(
        20,
        serverInstanceId: 2,
        remoteUserId: 42,
        username: 'test_user',
        apiKey: 'second-key',
      ),
    },
    selectedAccountId: 10,
    lastAccountIdByServer: {1: 10, 2: 20},
    nextServerId: 3,
    nextAccountId: 21,
  );
}

ServerRegistryState _registryWithActiveAndInactiveAccounts() {
  return ServerRegistryState(
    servers: {
      1: _server(1, url: 'https://first.example'),
      2: _server(2, url: 'https://second.example'),
    },
    accounts: {
      10: _account(
        10,
        serverInstanceId: 1,
        remoteUserId: 42,
        username: 'active',
        apiKey: 'active-key',
      ),
      20: _account(
        20,
        serverInstanceId: 2,
        remoteUserId: 7,
        username: 'inactive',
        apiKey: 'inactive-key',
      ),
    },
    selectedAccountId: 10,
    lastAccountIdByServer: {1: 10, 2: 20},
    nextServerId: 3,
    nextAccountId: 21,
  );
}

void main() {
  late MockAnnotationRepository mockAnnotationRepository;
  late MockAuthRepository mockAuthRepository;

  setUpAll(() {
    provideDummy<Response<UserDto>>(
      Response(http.Response('', 200), const UserDto()),
    );
    provideDummy<UserModel>(const UserModel(id: 0, username: ''));
    provideDummy<ServerRegistryState>(const ServerRegistryState());
  });

  setUp(() {
    mockAnnotationRepository = MockAnnotationRepository();
    when(mockAnnotationRepository.replaceHighlightSlots(any))
        .thenAnswer((_) async {});

    mockAuthRepository = MockAuthRepository();
    when(
      mockAuthRepository.verifyAccount(
        url: anyNamed('url'),
        apiKey: anyNamed('apiKey'),
        customHeaders: anyNamed('customHeaders'),
        ignoreCertificateValidation: anyNamed(
          'ignoreCertificateValidation',
        ),
      ),
    ).thenAnswer((_) async => const UserModel(id: 42, username: 'test_user'));
  });

  MockServerRegistryRepository mockRepository(
    ServerRegistryState registry,
  ) {
    final repository = MockServerRegistryRepository();
    when(repository.loadOrSeed()).thenAnswer((_) async => registry);
    when(repository.writeRegistry(any)).thenAnswer((_) async {});
    when(repository.transaction<void>(any)).thenAnswer((invocation) {
      final action =
          invocation.positionalArguments.single as Future<dynamic> Function();
      return action().then<Null>((_) => null);
    });
    when(
      repository.updateAccountRow(
        id: anyNamed('id'),
        username: anyNamed('username'),
        lastModified: anyNamed('lastModified'),
      ),
    ).thenAnswer((_) async {});
    when(
      repository.updateServerRow(
        id: anyNamed('id'),
        name: anyNamed('name'),
        lastModified: anyNamed('lastModified'),
      ),
    ).thenAnswer((_) async {});
    return repository;
  }

  ProviderContainer buildContainer({
    required ServerRegistryState registry,
    required MockOpenapi client,
    MockServerRegistryRepository? repository,
  }) {
    return ProviderContainer.test(
      overrides: [
        serverRegistryRepositoryProvider.overrideWithValue(
          repository ?? mockRepository(registry),
        ),
        authRepositoryProvider.overrideWithValue(mockAuthRepository),
        restClientProvider.overrideWith((_) => client),
        annotationRepositoryProvider.overrideWithValue(
          mockAnnotationRepository,
        ),
      ],
    );
  }

  UserPreferencesDto preferences({List<HighlightSlot> slots = const []}) {
    return UserPreferencesDto(
      theme: const SiteThemeDto(),
      blurUnreadSummaries: false,
      promptForDownloadSize: false,
      noTransitions: false,
      collapseSeriesRelationships: false,
      locale: 'en',
      colorScapeEnabled: false,
      dataSaver: false,
      promptForRereadsAfter: 0,
      onDeckProgressDays: 0,
      onDeckUpdateDays: 0,
      customKeyBinds: const UserPreferencesDto$CustomKeyBinds(),
      bookReaderHighlightSlots: slots,
      socialPreferences: const AppUserSocialPreferences(),
      opdsPreferences: const AppUserOpdsPreferences(),
      koboSyncPreferences: const AppUserKoboSyncPreferences(),
    );
  }

  test('without an active account, login status is noCredentials', () async {
    final client = MockOpenapi();
    final container = buildContainer(
      registry: const ServerRegistryState(),
      client: client,
    );
    addTearDown(container.dispose);
    await container.read(serverRegistryProvider.future);

    expect(container.read(activeAccountProvider), isNull);
    expect(container.read(activeCredentialProvider), isNull);
    expect(container.read(loginStatusProvider), LoginStatus.noCredentials);
    verifyNever(client.apiAccountGet());
  });

  test(
    'active credential combines the active server and account key',
    () async {
      final client = MockOpenapi();
      final container = buildContainer(
        registry: _registryWithAccount(
          url: 'https://kavita.example',
          apiKey: 'active-key',
        ),
        client: client,
      );
      addTearDown(container.dispose);
      await container.read(serverRegistryProvider.future);

      expect(
        container.read(activeCredentialProvider),
        const CredentialModel(
          url: 'https://kavita.example',
          apiKey: 'active-key',
        ),
      );
      expect(container.read(activeRemoteUserIdProvider), 42);
      expect(container.read(apiKeyProvider), 'active-key');
    },
  );

  test(
    'valid active account fetches user and stores highlight slots',
    () async {
      final client = MockOpenapi();
      const slot = HighlightSlot(
        id: 1,
        slotNumber: 0,
        color: RgbaColor(r: 255, g: 0, b: 0, a: 1),
      );
      final userDto = UserDto(
        id: 42,
        username: 'test_user',
        preferences: preferences(slots: const [slot]),
      );
      when(client.apiAccountGet()).thenAnswer(
        (_) async => Response(http.Response('', 200), userDto),
      );
      final container = buildContainer(
        registry: _registryWithAccount(),
        client: client,
      );
      addTearDown(container.dispose);

      final future = container.read(activeSessionProvider.future);
      expect(container.read(loginStatusProvider), LoginStatus.loading);

      expect(
        await future,
        UserModel.fromUserDto(userDto),
      );
      expect(container.read(loginStatusProvider), LoginStatus.loggedIn);

      final stored = verify(
        mockAnnotationRepository.replaceHighlightSlots(captureAny),
      ).captured.single;
      expect(stored, [slot]);
    },
  );

  test(
    'stale active session response does not write slots to switched account',
    () async {
      final client = MockOpenapi();
      const slot = HighlightSlot(
        id: 1,
        slotNumber: 0,
        color: RgbaColor(r: 255, g: 0, b: 0, a: 1),
      );
      final firstResponse = Completer<Response<UserDto>>();
      var calls = 0;
      final oldUser = UserDto(
        id: 42,
        username: 'first',
        preferences: preferences(slots: const [slot]),
      );
      const secondUser = UserDto(id: 42, username: 'second');
      when(client.apiAccountGet()).thenAnswer((_) {
        calls++;
        if (calls == 1) return firstResponse.future;
        return Future.value(Response(http.Response('', 200), secondUser));
      });
      final container = buildContainer(
        registry: _registryWithTwoServersSameRemote(),
        client: client,
      );
      addTearDown(container.dispose);
      await container.read(serverRegistryProvider.future);

      final firstFuture = container.read(activeSessionProvider.future);
      await pumpEventQueue();
      await container.read(serverRegistryProvider.notifier).selectAccount(20);
      expect(
        await container.read(activeSessionProvider.future),
        UserModel.fromUserDto(secondUser),
      );

      firstResponse.complete(Response(http.Response('', 200), oldUser));
      await firstFuture.then((_) {}, onError: (_) {});
      await pumpEventQueue();

      verifyNever(mockAnnotationRepository.replaceHighlightSlots(any));
    },
  );

  test('highlight slot storage failure does not prevent login', () async {
    final client = MockOpenapi();
    const userDto = UserDto(id: 42, username: 'test_user');
    when(client.apiAccountGet()).thenAnswer(
      (_) async => Response(http.Response('', 200), userDto),
    );
    when(mockAnnotationRepository.replaceHighlightSlots(any))
        .thenAnswer((_) async => throw Exception('db'));
    final container = buildContainer(
      registry: _registryWithAccount(),
      client: client,
    );
    addTearDown(container.dispose);

    expect(
      await container.read(activeSessionProvider.future),
      UserModel.fromUserDto(userDto),
    );
    expect(container.read(loginStatusProvider), LoginStatus.loggedIn);
  });

  test('validates only the active account', () async {
    final client = MockOpenapi();
    when(client.apiAccountGet()).thenAnswer(
      (_) async => Response(
        http.Response('', 200),
        const UserDto(id: 42, username: 'active'),
      ),
    );
    final container = buildContainer(
      registry: _registryWithActiveAndInactiveAccounts(),
      client: client,
    );
    addTearDown(container.dispose);

    expect(
      await container.read(activeSessionProvider.future),
      const UserModel(id: 42, username: 'active'),
    );
    expect(container.read(loginStatusProvider), LoginStatus.loggedIn);
    expect(container.read(activeAccountProvider)?.id, 10);
    verify(client.apiAccountGet()).called(1);
  });

  test(
    'switching to another server with the same remote id revalidates',
    () async {
      final client = MockOpenapi();
      final secondResponse = Completer<Response<UserDto>>();
      var calls = 0;
      when(client.apiAccountGet()).thenAnswer((_) {
        calls++;
        if (calls == 1) {
          return Future.value(
            Response(
              http.Response('', 200),
              const UserDto(id: 42, username: 'first'),
            ),
          );
        }
        return secondResponse.future;
      });
      final container = buildContainer(
        registry: _registryWithTwoServersSameRemote(),
        client: client,
      );
      addTearDown(container.dispose);

      expect(
        (await container.read(activeSessionProvider.future)).username,
        'first',
      );
      expect(container.read(loginStatusProvider), LoginStatus.loggedIn);

      await container.read(serverRegistryProvider.notifier).selectAccount(20);

      final secondFuture = container.read(activeSessionProvider.future);
      expect(container.read(loginStatusProvider), LoginStatus.loading);

      secondResponse.complete(
        Response(
          http.Response('', 200),
          const UserDto(id: 42, username: 'second'),
        ),
      );
      expect((await secondFuture).username, 'second');
      expect(container.read(loginStatusProvider), LoginStatus.loggedIn);
      expect(calls, 2);
    },
  );

  test('changing the active account API key revalidates', () async {
    final client = MockOpenapi();
    final secondResponse = Completer<Response<UserDto>>();
    var calls = 0;
    when(client.apiAccountGet()).thenAnswer((_) {
      calls++;
      if (calls == 1) {
        return Future.value(
          Response(
            http.Response('', 200),
            const UserDto(id: 42, username: 'test_user'),
          ),
        );
      }
      return secondResponse.future;
    });
    final container = buildContainer(
      registry: _registryWithAccount(apiKey: 'old-key'),
      client: client,
    );
    addTearDown(container.dispose);

    await container.read(activeSessionProvider.future);
    expect(container.read(loginStatusProvider), LoginStatus.loggedIn);

    await container
        .read(serverRegistryProvider.notifier)
        .addAccount(serverInstanceId: 1, apiKey: 'new-key');
    expect(container.read(activeAccountProvider)?.apiKey, 'new-key');

    final secondFuture = container.read(activeSessionProvider.future);
    expect(container.read(loginStatusProvider), LoginStatus.loading);

    secondResponse.complete(
      Response(
        http.Response('', 200),
        const UserDto(id: 42, username: 'test_user'),
      ),
    );
    await secondFuture;
    expect(container.read(loginStatusProvider), LoginStatus.loggedIn);
    expect(calls, 2);
  });

  test('changing server transport settings revalidates', () async {
    final client = MockOpenapi();
    final secondResponse = Completer<Response<UserDto>>();
    var calls = 0;
    when(client.apiAccountGet()).thenAnswer((_) {
      calls++;
      if (calls == 1) {
        return Future.value(
          Response(
            http.Response('', 200),
            const UserDto(id: 42, username: 'test_user'),
          ),
        );
      }
      return secondResponse.future;
    });
    final container = buildContainer(
      registry: _registryWithAccount(url: 'https://old.example'),
      client: client,
    );
    addTearDown(container.dispose);

    await container.read(activeSessionProvider.future);
    expect(container.read(loginStatusProvider), LoginStatus.loggedIn);

    await container
        .read(serverRegistryProvider.notifier)
        .updateServer(
          serverInstanceId: 1,
          url: 'https://new.example',
          name: null,
          customHeaders: const {'X-New': '1'},
          ignoreCertificateValidation: true,
        );

    final secondFuture = container.read(activeSessionProvider.future);
    expect(container.read(loginStatusProvider), LoginStatus.loading);

    secondResponse.complete(
      Response(
        http.Response('', 200),
        const UserDto(id: 42, username: 'test_user'),
      ),
    );
    await secondFuture;
    expect(container.read(loginStatusProvider), LoginStatus.loggedIn);
    expect(calls, 2);
  });

  test('rejected API key reports invalidCredentials', () async {
    final client = MockOpenapi();
    when(client.apiAccountGet()).thenAnswer(
      (_) async => Response(http.Response('', 401), null),
    );
    final container = buildContainer(
      registry: _registryWithAccount(),
      client: client,
    );
    addTearDown(container.dispose);

    final future = container.read(activeSessionProvider.future);
    expect(container.read(loginStatusProvider), LoginStatus.loading);
    await expectLater(future, throwsA(isA<InvalidCredentialsException>()));
    expect(container.read(loginStatusProvider), LoginStatus.invalidCredentials);
    expect(container.read(activeAccountProvider)?.id, 10);
  });

  test('invalid HTTPS certificate reports certificateError', () async {
    final client = MockOpenapi();
    when(
      client.apiAccountGet(),
    ).thenAnswer(
      (_) async => throw const HandshakeException('Certificate is invalid'),
    );
    final container = buildContainer(
      registry: _registryWithAccount(),
      client: client,
    );
    addTearDown(container.dispose);

    final future = container.read(activeSessionProvider.future);
    expect(container.read(loginStatusProvider), LoginStatus.loading);
    await expectLater(future, throwsA(isA<CertificateValidationException>()));
    expect(container.read(loginStatusProvider), LoginStatus.certificateError);
    verify(client.apiAccountGet()).called(1);
  });

  test('connection failure reports connection error', () async {
    final client = MockOpenapi();
    when(
      client.apiAccountGet(),
    ).thenAnswer((_) async => throw const SocketException('offline'));
    final container = buildContainer(
      registry: _registryWithAccount(),
      client: client,
    );
    addTearDown(container.dispose);

    final future = container.read(activeSessionProvider.future);
    expect(container.read(loginStatusProvider), LoginStatus.loading);
    await expectLater(future, throwsA(isA<SocketException>()));
    expect(container.read(loginStatusProvider), LoginStatus.error);
  });

  test('registry load failure reports registryError', () async {
    final repository = MockServerRegistryRepository();
    when(repository.loadOrSeed()).thenAnswer((_) async {
      throw StateError('registry failed');
    });
    final container = ProviderContainer.test(
      overrides: [
        serverRegistryRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);

    await expectLater(
      container.read(serverRegistryProvider.future),
      throwsA(isA<StateError>()),
    );
    expect(container.read(loginStatusProvider), LoginStatus.registryError);
  });
}
