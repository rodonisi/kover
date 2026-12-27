import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/experimental/persist.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/credential_model.dart';
import 'package:kover/models/legacy_credentials_state.dart';
import 'package:kover/models/removal_cleanup_warning.dart';
import 'package:kover/models/server_registry.dart';
import 'package:kover/models/server_registry_exceptions.dart';
import 'package:kover/models/enums/format.dart';
import 'package:kover/models/enums/library_type.dart';
import 'package:kover/models/user_model.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/riverpod/repository/auth_repository.dart';
import 'package:kover/riverpod/repository/database_provider.dart';
import 'package:kover/riverpod/repository/download_queue_repository.dart';
import 'package:kover/riverpod/repository/secure_storage.dart';
import 'package:kover/riverpod/repository/server_registry_repository.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import '../../utils/storage/memory_storage_adapter.dart';

@GenerateNiceMocks([
  MockSpec<AuthRepository>(),
  MockSpec<DownloadQueueRepository>(),
  MockSpec<StorageAdapter>(),
])
import 'server_registry_test.mocks.dart';

Future<void> _insertIdentity(
  AppDatabase db, {
  required int serverId,
  required int accountId,
  DateTime? now,
}) async {
  final timestamp = now ?? DateTime(2026);
  await db
      .into(db.servers)
      .insert(
        ServersCompanion.insert(
          id: Value(serverId),
          created: Value(timestamp),
          lastModified: Value(timestamp),
        ),
      );
  await db
      .into(db.users)
      .insert(
        UsersCompanion.insert(
          id: Value(accountId),
          serverInstanceId: serverId,
          remoteId: 42,
          username: 'reader',
          created: Value(timestamp),
          lastModified: Value(timestamp),
        ),
      );
}

Future<void> _seedCatalog(
  AppDatabase db, {
  required int serverInstanceId,
}) async {
  final now = DateTime.utc(2026);
  await db
      .into(db.libraries)
      .insert(
        LibrariesCompanion.insert(
          serverInstanceId: serverInstanceId,
          id: 1,
          name: 'Library',
          type: LibraryType.manga,
        ),
      );
  await db
      .into(db.series)
      .insert(
        SeriesCompanion.insert(
          serverInstanceId: serverInstanceId,
          id: 1,
          libraryId: 1,
          name: 'Series',
          format: Format.image,
          created: now,
        ),
      );
  await db
      .into(db.volumes)
      .insert(
        VolumesCompanion.insert(
          serverInstanceId: serverInstanceId,
          id: 1,
          seriesId: 1,
          minNumber: 1,
          maxNumber: 1,
          pages: 1,
          created: now,
          lastModified: now,
        ),
      );
  await db
      .into(db.chapters)
      .insert(
        ChaptersCompanion.insert(
          serverInstanceId: serverInstanceId,
          id: 1,
          volumeId: 1,
          seriesId: 1,
          format: Format.image,
          minNumber: 1,
          maxNumber: 1,
          sortOrder: 1,
          ageRating: .unknown,
          publicationStatus: .unknown,
          wordCount: 0,
          releaseDate: now,
          created: now,
          lastModified: now,
          pages: 1,
        ),
      );
}

Future<void> _seedUserData(
  AppDatabase db, {
  required int serverInstanceId,
  required int userId,
}) async {
  await db
      .into(db.readingProgress)
      .insert(
        ReadingProgressCompanion.insert(
          userId: userId,
          serverInstanceId: serverInstanceId,
          chapterId: 1,
          volumeId: 1,
          seriesId: 1,
          libraryId: 1,
        ),
      );
  await db
      .into(db.userSettings)
      .insert(UserSettingsCompanion.insert(userId: Value(userId)));
  await db
      .into(db.highlightSlots)
      .insert(
        HighlightSlotsCompanion.insert(userId: userId, slotNumber: 1),
      );
}

Future<void> _insertLegacyCurrentUser(AppDatabase db) {
  return db.storageDao.write(
    RiverpodStorageCompanion.insert(
      key: legacyCurrentUserStorageKey,
      data: jsonEncode({'id': 42, 'username': 'reader'}),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late Storage<String, String> secureStorage;
  late MemoryStorageAdapter baseStorage;
  late MockAuthRepository auth;

  setUpAll(() {
    provideDummy<UserModel>(const UserModel(id: 0, username: ''));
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
    auth = MockAuthRepository();
  });

  tearDown(() async {
    await db.close();
  });

  ProviderContainer buildContainer({
    List<Override> overrides = const [],
    StorageAdapter? storageAdapter,
  }) {
    return ProviderContainer.test(
      overrides: [
        databaseProvider.overrideWithValue(db),
        baseStorageAdapterProvider.overrideWithValue(
          storageAdapter ?? baseStorage,
        ),
        secureStorageProvider.overrideWithValue(secureStorage),
        authRepositoryProvider.overrideWithValue(auth),
        ...overrides,
      ],
    );
  }

  void stubVerify(UserModel user) {
    when(
      auth.verifyAccount(
        url: anyNamed('url'),
        apiKey: anyNamed('apiKey'),
        customHeaders: anyNamed('customHeaders'),
        ignoreCertificateValidation: anyNamed(
          'ignoreCertificateValidation',
        ),
      ),
    ).thenAnswer((_) async => user);
  }

  Future<ServerRegistryState> settle(ProviderContainer container) {
    return container.read(serverRegistryProvider.future);
  }

  test(
    'addServer validates, normalizes and stores synchronized server and account rows',
    () async {
      stubVerify(const UserModel(id: 42, username: 'alice'));
      final container = buildContainer();

      final account = await container
          .read(serverRegistryProvider.notifier)
          .addServer(
            url: ' HTTPS://Example.COM:443/kavita/// ',
            apiKey: ' secret-key ',
            customHeaders: {' X-Test ': ' value ', '': 'ignored'},
            ignoreCertificateValidation: true,
            name: ' My Server ',
          );

      expect(account.id, 1);
      expect(account.serverInstanceId, 1);
      expect(account.remoteUserId, 42);
      expect(account.username, 'alice');
      expect(account.apiKey, 'secret-key');

      verify(
        auth.verifyAccount(
          url: 'https://example.com/kavita',
          apiKey: 'secret-key',
          customHeaders: {'X-Test': 'value'},
          ignoreCertificateValidation: true,
        ),
      ).called(1);

      final state = container.read(serverRegistryProvider).requireValue;
      expect(state.selectedAccountId, 1);
      expect(state.lastAccountIdByServer, {1: 1});
      expect(state.nextServerId, 2);
      expect(state.nextAccountId, 2);
      expect(state.servers[1]?.url, 'https://example.com/kavita');
      expect(state.servers[1]?.name, 'My Server');
      expect(state.servers[1]?.customHeaders, {'X-Test': 'value'});
      expect(state.servers[1]?.ignoreCertificateValidation, isTrue);

      final servers = await db.select(db.servers).get();
      expect(servers, hasLength(1));
      expect(servers.single.id, 1);
      expect(servers.single.name, 'My Server');

      final users = await db.select(db.users).get();
      expect(users, hasLength(1));
      expect(users.single.id, 1);
      expect(users.single.serverInstanceId, 1);
      expect(users.single.remoteId, 42);
      expect(users.single.username, 'alice');

      expect(
        container.read(activeCredentialProvider),
        const CredentialModel(
          url: 'https://example.com/kavita',
          apiKey: 'secret-key',
          customHeaders: {'X-Test': 'value'},
          ignoreCertificateValidation: true,
        ),
      );
    },
  );

  test(
    'adding a duplicate account updates key and username without touching server settings',
    () async {
      stubVerify(const UserModel(id: 42, username: 'alice'));
      final container = buildContainer();
      final notifier = container.read(serverRegistryProvider.notifier);
      await notifier.addServer(
        url: 'https://kavita.example',
        apiKey: 'first-key',
        customHeaders: {'X-Original': 'yes'},
        ignoreCertificateValidation: true,
        name: 'Original',
      );

      stubVerify(const UserModel(id: 42, username: 'alice-renamed'));
      final updated = await notifier.addServer(
        url: 'https://kavita.example/',
        apiKey: 'second-key',
        customHeaders: {'X-Other': 'no'},
        ignoreCertificateValidation: false,
        name: 'Changed',
      );

      expect(updated.id, 1);
      expect(updated.apiKey, 'second-key');
      expect(updated.username, 'alice-renamed');

      final state = container.read(serverRegistryProvider).requireValue;
      expect(state.servers, hasLength(1));
      expect(state.accounts, hasLength(1));
      expect(state.servers[1]?.name, 'Original');
      expect(state.servers[1]?.customHeaders, {'X-Original': 'yes'});
      expect(state.servers[1]?.ignoreCertificateValidation, isTrue);

      final users = await db.select(db.users).get();
      expect(users, hasLength(1));
      expect(users.single.id, 1);
      expect(users.single.username, 'alice-renamed');
    },
  );

  test(
    'addAccount reuses existing server transport config and asks only for the key',
    () async {
      stubVerify(const UserModel(id: 42, username: 'alice'));
      final container = buildContainer();
      final notifier = container.read(serverRegistryProvider.notifier);
      await notifier.addServer(
        url: 'https://kavita.example',
        apiKey: 'alice-key',
        customHeaders: {'X-Shared': 'header'},
        ignoreCertificateValidation: true,
      );

      stubVerify(const UserModel(id: 7, username: 'bob'));
      final account = await notifier.addAccount(
        serverInstanceId: 1,
        apiKey: 'bob-key',
      );

      expect(account.id, 2);
      expect(account.remoteUserId, 7);
      expect(account.username, 'bob');
      verify(
        auth.verifyAccount(
          url: 'https://kavita.example',
          apiKey: 'bob-key',
          customHeaders: {'X-Shared': 'header'},
          ignoreCertificateValidation: true,
        ),
      ).called(1);

      final state = container.read(serverRegistryProvider).requireValue;
      expect(state.accounts, hasLength(2));
      expect(state.selectedAccountId, 2);
      expect(state.lastAccountIdByServer, {1: 2});
      final users = await db.select(db.users).get();
      expect(users.map((row) => row.id), [1, 2]);
    },
  );

  test(
    'updateAccountApiKey updates the matching account without changing selection',
    () async {
      stubVerify(const UserModel(id: 42, username: 'alice'));
      final container = buildContainer();
      final notifier = container.read(serverRegistryProvider.notifier);
      await notifier.addServer(
        url: 'https://kavita.example',
        apiKey: 'alice-key',
        customHeaders: {'X-Shared': 'header'},
        ignoreCertificateValidation: true,
      );
      stubVerify(const UserModel(id: 7, username: 'bob'));
      await notifier.addAccount(serverInstanceId: 1, apiKey: 'bob-key');
      clearInteractions(auth);
      stubVerify(const UserModel(id: 42, username: 'alice-renamed'));

      final updated = await notifier.updateAccountApiKey(
        accountId: 1,
        apiKey: ' new-alice-key ',
      );

      expect(updated.id, 1);
      expect(updated.apiKey, 'new-alice-key');
      expect(updated.username, 'alice-renamed');
      verify(
        auth.verifyAccount(
          url: 'https://kavita.example',
          apiKey: 'new-alice-key',
          customHeaders: {'X-Shared': 'header'},
          ignoreCertificateValidation: true,
        ),
      ).called(1);

      final state = container.read(serverRegistryProvider).requireValue;
      expect(state.selectedAccountId, 2);
      expect(state.accounts[1]?.apiKey, 'new-alice-key');
      expect(container.read(activeCredentialProvider)?.apiKey, 'bob-key');
      final users = await db.select(db.users).get();
      final alice = users.firstWhere((row) => row.id == 1);
      expect(alice.username, 'alice-renamed');
    },
  );

  test(
    'updateAccountApiKey rejects a key for a different remote user',
    () async {
      stubVerify(const UserModel(id: 42, username: 'alice'));
      final container = buildContainer();
      final notifier = container.read(serverRegistryProvider.notifier);
      await notifier.addServer(
        url: 'https://kavita.example',
        apiKey: 'alice-key',
      );
      final before = container.read(serverRegistryProvider).requireValue;
      stubVerify(const UserModel(id: 7, username: 'bob'));

      await expectLater(
        notifier.updateAccountApiKey(accountId: 1, apiKey: 'bob-key'),
        throwsA(isA<AccountMismatchException>()),
      );

      expect(container.read(serverRegistryProvider).requireValue, before);
      expect(before.accounts[1]?.apiKey, 'alice-key');
      expect((await db.select(db.users).get()).single.username, 'alice');
    },
  );

  test('failed validation leaves registry and selection unchanged', () async {
    stubVerify(const UserModel(id: 42, username: 'alice'));
    final container = buildContainer();
    final notifier = container.read(serverRegistryProvider.notifier);
    await notifier.addServer(
      url: 'https://existing.example',
      apiKey: 'alice-key',
    );
    final before = container.read(serverRegistryProvider).requireValue;

    when(
      auth.verifyAccount(
        url: anyNamed('url'),
        apiKey: anyNamed('apiKey'),
        customHeaders: anyNamed('customHeaders'),
        ignoreCertificateValidation: anyNamed(
          'ignoreCertificateValidation',
        ),
      ),
    ).thenThrow(InvalidCredentialsException());

    await expectLater(
      notifier.addServer(
        url: 'https://new.example',
        apiKey: 'wrong-key',
      ),
      throwsA(isA<InvalidCredentialsException>()),
    );

    expect(container.read(serverRegistryProvider).requireValue, before);
    expect(container.read(activeAccountProvider)?.id, 1);
    expect(await db.select(db.servers).get(), hasLength(1));
    expect(await db.select(db.users).get(), hasLength(1));
  });

  test('concurrent mutations are serialized and allocate unique ids', () async {
    final callOrder = <String>[];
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
      final key = invocation.namedArguments[#apiKey] as String;
      callOrder.add(key);
      if (key == 'first') {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      return UserModel(id: key == 'first' ? 1 : 2, username: key);
    });

    final container = buildContainer();
    final notifier = container.read(serverRegistryProvider.notifier);
    final results = await Future.wait([
      notifier.addServer(url: 'https://first.example', apiKey: 'first'),
      notifier.addServer(url: 'https://second.example', apiKey: 'second'),
    ]);

    expect(callOrder, ['first', 'second']);
    expect(results[0].id, 1);
    expect(results[1].id, 2);
    expect(results[0].serverInstanceId, 1);
    expect(results[1].serverInstanceId, 2);
    final state = container.read(serverRegistryProvider).requireValue;
    expect(state.servers, hasLength(2));
    expect(state.accounts, hasLength(2));
    expect(state.selectedAccountId, 2);
    expect(await db.select(db.servers).get(), hasLength(2));
    expect(await db.select(db.users).get(), hasLength(2));
  });

  test(
    'switching uses lastAccountIdByServer when selecting a server',
    () async {
      stubVerify(const UserModel(id: 42, username: 'alice'));
      final container = buildContainer();
      final notifier = container.read(serverRegistryProvider.notifier);
      await notifier.addServer(
        url: 'https://kavita.example',
        apiKey: 'alice-key',
      );
      stubVerify(const UserModel(id: 7, username: 'bob'));
      await notifier.addAccount(serverInstanceId: 1, apiKey: 'bob-key');

      await notifier.selectAccount(1);
      expect(container.read(activeAccountProvider)?.id, 1);
      expect(
        container
            .read(serverRegistryProvider)
            .requireValue
            .lastAccountIdByServer,
        {1: 1},
      );

      await notifier.selectServer(1);
      expect(container.read(activeAccountProvider)?.id, 1);
      expect(container.read(activeCredentialProvider)?.apiKey, 'alice-key');
    },
  );

  test(
    'removing the active account falls back to the last remaining account',
    () async {
      stubVerify(const UserModel(id: 42, username: 'alice'));
      final container = buildContainer();
      final notifier = container.read(serverRegistryProvider.notifier);
      await notifier.addServer(
        url: 'https://kavita.example',
        apiKey: 'alice-key',
      );
      stubVerify(const UserModel(id: 7, username: 'bob'));
      await notifier.addAccount(serverInstanceId: 1, apiKey: 'bob-key');

      await notifier.removeAccount(2);

      final state = container.read(serverRegistryProvider).requireValue;
      expect(state.accounts.keys, [1]);
      expect(state.selectedAccountId, 1);
      expect(state.lastAccountIdByServer, {1: 1});
      expect(container.read(activeAccountProvider)?.id, 1);
      expect((await db.select(db.users).get()).map((row) => row.id), [1]);
    },
  );

  test(
    'removing the last account removes its server and selection',
    () async {
      stubVerify(const UserModel(id: 42, username: 'alice'));
      final container = buildContainer();
      final notifier = container.read(serverRegistryProvider.notifier);
      await notifier.addServer(
        url: 'https://kavita.example',
        apiKey: 'alice-key',
      );

      await notifier.removeAccount(1);

      final state = container.read(serverRegistryProvider).requireValue;
      expect(state.servers, isEmpty);
      expect(state.accounts, isEmpty);
      expect(state.selectedAccountId, isNull);
      expect(state.lastAccountIdByServer, isEmpty);
      expect(container.read(activeAccountProvider), isNull);
      expect(await db.select(db.servers).get(), isEmpty);
      expect(await db.select(db.users).get(), isEmpty);
    },
  );

  test('removing a server removes its accounts and rows and falls back to remaining account', () async {
    stubVerify(const UserModel(id: 42, username: 'alice'));
    final container = buildContainer();
    final notifier = container.read(serverRegistryProvider.notifier);
    await notifier.addServer(
      url: 'https://first.example',
      apiKey: 'alice-key',
    );
    stubVerify(const UserModel(id: 7, username: 'bob'));
    await notifier.addServer(
      url: 'https://second.example',
      apiKey: 'bob-key',
    );
    await notifier.selectAccount(1);

    await notifier.removeServer(1);

    final state = container.read(serverRegistryProvider).requireValue;
    expect(state.servers.keys, [2]);
    expect(state.accounts.keys, [2]);
    expect(state.selectedAccountId, 2);
    expect(state.lastAccountIdByServer, {2: 2});
    expect(container.read(activeAccountProvider)?.id, 2);
    expect(
      (await db.select(db.servers).get()).map((row) => row.id),
      [2],
    );
    expect((await db.select(db.users).get()).map((row) => row.id), [2]);
  });

  test(
    'updateServer normalizes transport settings without network validation',
    () async {
      stubVerify(const UserModel(id: 42, username: 'alice'));
      final container = buildContainer();
      final notifier = container.read(serverRegistryProvider.notifier);
      await notifier.addServer(
        url: 'https://first.example',
        apiKey: 'first-key',
      );
      clearInteractions(auth);

      final updated = await notifier.updateServer(
        serverInstanceId: 1,
        url: 'HTTPS://FIRST.EXAMPLE/',
        name: 'Renamed',
        customHeaders: {' X-New ': ' value '},
        ignoreCertificateValidation: true,
      );

      expect(updated.url, 'https://first.example');
      expect(updated.name, 'Renamed');
      expect(updated.customHeaders, {'X-New': 'value'});
      expect(updated.ignoreCertificateValidation, isTrue);
      expect(updated.id, 1);
      verifyNever(
        auth.verifyAccount(
          url: anyNamed('url'),
          apiKey: anyNamed('apiKey'),
          customHeaders: anyNamed('customHeaders'),
          ignoreCertificateValidation: anyNamed(
            'ignoreCertificateValidation',
          ),
        ),
      );
      expect(
        (await db.select(db.servers).get())
            .firstWhere((row) => row.id == 1)
            .name,
        'Renamed',
      );
    },
  );

  test('updateServer rejects duplicate URL without validating', () async {
    stubVerify(const UserModel(id: 42, username: 'alice'));
    final container = buildContainer();
    final notifier = container.read(serverRegistryProvider.notifier);
    await notifier.addServer(
      url: 'https://first.example',
      apiKey: 'first-key',
    );
    stubVerify(const UserModel(id: 7, username: 'bob'));
    await notifier.addServer(
      url: 'https://second.example',
      apiKey: 'second-key',
    );
    clearInteractions(auth);

    await expectLater(
      notifier.updateServer(
        serverInstanceId: 1,
        url: 'https://second.example/',
        name: 'Duplicate',
        customHeaders: const {},
        ignoreCertificateValidation: false,
      ),
      throwsA(isA<ServerUrlAlreadyExistsException>()),
    );

    verifyNever(
      auth.verifyAccount(
        url: anyNamed('url'),
        apiKey: anyNamed('apiKey'),
        customHeaders: anyNamed('customHeaders'),
        ignoreCertificateValidation: anyNamed(
          'ignoreCertificateValidation',
        ),
      ),
    );
    final state = container.read(serverRegistryProvider).requireValue;
    expect(state.servers[1]?.url, 'https://first.example');
    expect(state.servers[1]?.name, isNull);
    expect(
      (await db.select(db.servers).get()).firstWhere((row) => row.id == 1).name,
      isNull,
    );
  });

  test(
    'updateServer recovers from invalid certificate and allows updating an invalid key',
    () async {
      stubVerify(const UserModel(id: 42, username: 'alice'));
      final container = buildContainer();
      final notifier = container.read(serverRegistryProvider.notifier);
      await notifier.addServer(
        url: 'https://first.example',
        apiKey: 'old-key',
        customHeaders: {'X-Old': 'yes'},
      );
      clearInteractions(auth);
      when(
        auth.verifyAccount(
          url: anyNamed('url'),
          apiKey: anyNamed('apiKey'),
          customHeaders: anyNamed('customHeaders'),
          ignoreCertificateValidation: anyNamed(
            'ignoreCertificateValidation',
          ),
        ),
      ).thenThrow(CertificateValidationException(StateError('cert')));

      final updated = await notifier.updateServer(
        serverInstanceId: 1,
        url: 'https://fixed.example/kavita',
        name: 'Fixed',
        customHeaders: {'X-New': 'yes'},
        ignoreCertificateValidation: true,
      );

      expect(updated.id, 1);
      expect(updated.url, 'https://fixed.example/kavita');
      expect(updated.name, 'Fixed');
      expect(updated.ignoreCertificateValidation, isTrue);
      expect(
        container.read(serverRegistryProvider).requireValue.accounts[1]?.apiKey,
        'old-key',
      );
      verifyNever(
        auth.verifyAccount(
          url: anyNamed('url'),
          apiKey: anyNamed('apiKey'),
          customHeaders: anyNamed('customHeaders'),
          ignoreCertificateValidation: anyNamed(
            'ignoreCertificateValidation',
          ),
        ),
      );

      clearInteractions(auth);
      stubVerify(const UserModel(id: 42, username: 'alice'));
      final account = await notifier.updateAccountApiKey(
        accountId: 1,
        apiKey: 'new-key',
      );

      expect(account.apiKey, 'new-key');
      expect(container.read(activeCredentialProvider)?.apiKey, 'new-key');
      verify(
        auth.verifyAccount(
          url: 'https://fixed.example/kavita',
          apiKey: 'new-key',
          customHeaders: {'X-New': 'yes'},
          ignoreCertificateValidation: true,
        ),
      ).called(1);
    },
  );

  test(
    'removeAccount returns a warning when queue cleanup fails and retries',
    () async {
      stubVerify(const UserModel(id: 42, username: 'alice'));
      final queueRepository = MockDownloadQueueRepository();
      var removeCalls = 0;
      when(queueRepository.removeAccounts(any)).thenAnswer((_) async {
        removeCalls++;
        if (removeCalls == 1) throw StateError('queue failure');
      });
      final container = buildContainer(
        overrides: [
          downloadQueueRepositoryProvider.overrideWith(
            (ref) async => queueRepository,
          ),
        ],
      );
      final notifier = container.read(serverRegistryProvider.notifier);
      await notifier.addServer(
        url: 'https://kavita.example',
        apiKey: 'alice-key',
      );

      final warnings = await notifier.removeAccount(1);

      expect(warnings, hasLength(1));
      expect(warnings.single.target, RemovalCleanupTarget.downloadQueues);
      expect(warnings.single.serverInstanceId, 1);
      expect(warnings.single.accountIds, {1});
      expect(
        container.read(serverRegistryProvider).requireValue.accounts,
        isEmpty,
      );

      final remaining = await notifier.retryCleanup(warnings);
      expect(remaining, isEmpty);
      expect(removeCalls, 2);
    },
  );

  test(
    'removeServer returns a warning when storage cleanup fails and retries',
    () async {
      stubVerify(const UserModel(id: 42, username: 'alice'));
      final queueRepository = MockDownloadQueueRepository();
      when(queueRepository.removeAccounts(any)).thenAnswer((_) async {});
      final storage = MockStorageAdapter();
      var deleteCalls = 0;
      when(storage.deletePrefix(any)).thenAnswer((_) async {
        deleteCalls++;
        if (deleteCalls == 1) throw StateError('storage failure');
      });
      final container = buildContainer(
        storageAdapter: storage,
        overrides: [
          downloadQueueRepositoryProvider.overrideWith(
            (ref) async => queueRepository,
          ),
        ],
      );
      final notifier = container.read(serverRegistryProvider.notifier);
      await notifier.addServer(
        url: 'https://kavita.example',
        apiKey: 'alice-key',
      );

      final warnings = await notifier.removeServer(1);

      expect(warnings, hasLength(1));
      expect(warnings.single.target, RemovalCleanupTarget.serverStorage);
      expect(warnings.single.serverInstanceId, 1);
      expect(await db.select(db.servers).get(), isEmpty);

      final remaining = await notifier.retryCleanup(warnings);
      expect(remaining, isEmpty);
      expect(deleteCalls, 2);
      verify(storage.deletePrefix('servers/1')).called(2);
    },
  );

  test(
    'updateAccount overrides the key and server transport settings',
    () async {
      stubVerify(const UserModel(id: 42, username: 'alice'));
      final container = buildContainer();
      final notifier = container.read(serverRegistryProvider.notifier);
      await notifier.addServer(
        url: 'https://first.example',
        apiKey: 'old-key',
      );
      clearInteractions(auth);
      stubVerify(const UserModel(id: 42, username: 'alice-renamed'));

      final updated = await notifier.updateAccount(
        accountId: 1,
        url: 'HTTPS://First.Example/',
        apiKey: 'new-key',
        customHeaders: const {' X-New ': ' value '},
        ignoreCertificateValidation: true,
      );

      expect(updated.apiKey, 'new-key');
      expect(updated.username, 'alice-renamed');
      expect(container.read(activeCredentialProvider)?.apiKey, 'new-key');
      final state = container.read(serverRegistryProvider).requireValue;
      expect(state.servers[1]?.url, 'https://first.example');
      expect(state.servers[1]?.customHeaders, {'X-New': 'value'});
      expect(state.servers[1]?.ignoreCertificateValidation, isTrue);
      verify(
        auth.verifyAccount(
          url: 'https://first.example',
          apiKey: 'new-key',
          customHeaders: const {'X-New': 'value'},
          ignoreCertificateValidation: true,
        ),
      ).called(1);
      expect(
        (await db.select(db.users).get()).single.username,
        'alice-renamed',
      );
    },
  );

  test(
    'updateAccount with blank key keeps current key and updates transport',
    () async {
      stubVerify(const UserModel(id: 42, username: 'alice'));
      final container = buildContainer();
      final notifier = container.read(serverRegistryProvider.notifier);
      await notifier.addServer(
        url: 'https://first.example',
        apiKey: 'old-key',
      );
      clearInteractions(auth);
      when(
        auth.verifyAccount(
          url: anyNamed('url'),
          apiKey: anyNamed('apiKey'),
          customHeaders: anyNamed('customHeaders'),
          ignoreCertificateValidation: anyNamed(
            'ignoreCertificateValidation',
          ),
        ),
      ).thenAnswer((_) async => const UserModel(id: 42, username: 'alice'));

      final updated = await notifier.updateAccount(
        accountId: 1,
        url: 'https://fixed.example/kavita',
        apiKey: '   ',
        customHeaders: const {'X-New': 'yes'},
        ignoreCertificateValidation: true,
      );

      expect(updated.apiKey, 'old-key');
      expect(container.read(activeCredentialProvider)?.apiKey, 'old-key');
      final state = container.read(serverRegistryProvider).requireValue;
      expect(state.servers[1]?.url, 'https://fixed.example/kavita');
      expect(state.servers[1]?.ignoreCertificateValidation, isTrue);
      verify(
        auth.verifyAccount(
          url: 'https://fixed.example/kavita',
          apiKey: 'old-key',
          customHeaders: const {'X-New': 'yes'},
          ignoreCertificateValidation: true,
        ),
      ).called(1);
    },
  );

  test('updateAccount rejects duplicate URL without validating', () async {
    stubVerify(const UserModel(id: 42, username: 'alice'));
    final container = buildContainer();
    final notifier = container.read(serverRegistryProvider.notifier);
    await notifier.addServer(
      url: 'https://first.example',
      apiKey: 'first-key',
    );
    stubVerify(const UserModel(id: 7, username: 'bob'));
    await notifier.addServer(
      url: 'https://second.example',
      apiKey: 'second-key',
    );
    clearInteractions(auth);

    await expectLater(
      notifier.updateAccount(
        accountId: 1,
        url: 'https://second.example/',
        apiKey: '',
        customHeaders: const {},
        ignoreCertificateValidation: false,
      ),
      throwsA(isA<ServerUrlAlreadyExistsException>()),
    );

    verifyNever(
      auth.verifyAccount(
        url: anyNamed('url'),
        apiKey: anyNamed('apiKey'),
        customHeaders: anyNamed('customHeaders'),
        ignoreCertificateValidation: anyNamed(
          'ignoreCertificateValidation',
        ),
      ),
    );
    expect(
      container.read(serverRegistryProvider).requireValue.servers[1]?.url,
      'https://first.example',
    );
  });

  test(
    'updateAccount rejects a key belonging to another remote user',
    () async {
      stubVerify(const UserModel(id: 42, username: 'alice'));
      final container = buildContainer();
      final notifier = container.read(serverRegistryProvider.notifier);
      await notifier.addServer(
        url: 'https://first.example',
        apiKey: 'old-key',
      );
      clearInteractions(auth);
      stubVerify(const UserModel(id: 99, username: 'other'));

      await expectLater(
        notifier.updateAccount(
          accountId: 1,
          url: 'https://first.example',
          apiKey: 'other-key',
          customHeaders: const {},
          ignoreCertificateValidation: false,
        ),
        throwsA(isA<AccountMismatchException>()),
      );

      final state = container.read(serverRegistryProvider).requireValue;
      expect(state.accounts[1]?.apiKey, 'old-key');
      expect(state.accounts[1]?.username, 'alice');
    },
  );

  test('load clears a missing selected account', () async {
    final now = DateTime.utc(2026);
    final stored = ServerRegistryState(
      servers: {
        1: ServerRecord(
          id: 1,
          url: 'https://kavita.example',
          createdAt: now,
          lastModified: now,
        ),
      },
      selectedAccountId: 99,
      lastAccountIdByServer: {1: 99},
      nextServerId: 2,
      nextAccountId: 2,
    );
    await secureStorage.write(
      ServerRegistryRepository.registryKey,
      jsonEncode(stored.toJson()),
      const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
    );

    final container = buildContainer();
    final state = await settle(container);

    expect(state.selectedAccountId, isNull);
    expect(state.lastAccountIdByServer, isEmpty);
    expect(state.servers, hasLength(1));
  });

  test('corrupt registry surfaces an error without overwriting it', () async {
    await secureStorage.write(
      ServerRegistryRepository.registryKey,
      '{not valid json',
      const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
    );
    final container = buildContainer();

    await expectLater(
      container.read(serverRegistryProvider.future),
      throwsA(isA<CorruptServerRegistryException>()),
    );

    expect(container.read(serverRegistryProvider).hasError, isTrue);
    expect(
      (await secureStorage.read(ServerRegistryRepository.registryKey))?.data,
      '{not valid json',
    );
  });

  test(
    'legacy current user seeds the registry from migrated identity rows and expires legacy credentials',
    () async {
      final now = DateTime(2026, 1, 2, 3, 4);
      await db
          .into(db.servers)
          .insert(
            ServersCompanion.insert(
              id: const Value(5),
              name: const Value('Migrated'),
              created: Value(now),
              lastModified: Value(now),
            ),
          );
      await db
          .into(db.users)
          .insert(
            UsersCompanion.insert(
              id: const Value(7),
              serverInstanceId: 5,
              remoteId: 42,
              username: 'reader',
              created: Value(now),
              lastModified: Value(now),
            ),
          );
      await db.storageDao.write(
        RiverpodStorageCompanion.insert(
          key: 'CurrentUser',
          data: jsonEncode({'id': 42, 'username': 'reader'}),
        ),
      );
      await db.storageDao.write(
        RiverpodStorageCompanion.insert(
          key: 'selected_user',
          data: '7',
        ),
      );
      await db.storageDao.write(
        RiverpodStorageCompanion.insert(
          key: 'GeneralSettings',
          data: '{"theme":"dark"}',
        ),
      );
      await secureStorage.write(
        legacyCredentialsStorageKey,
        jsonEncode(
          const LegacyCredentialsState(
            url: 'HTTPS://Kavita.Example/',
            apiKey: 'legacy-key',
            customHeaders: {'X-Legacy': 'yes'},
            ignoreCertificateValidation: true,
          ).toJson(),
        ),
        const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
      );
      await secureStorage.write(
        legacyUserCredentialsStorageKey,
        '{}',
        const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
      );

      final container = buildContainer();
      final state = await settle(container);

      expect(state.servers.keys, [5]);
      expect(state.servers[5]?.name, 'Migrated');
      expect(state.servers[5]?.url, 'https://kavita.example');
      expect(state.servers[5]?.customHeaders, {'X-Legacy': 'yes'});
      expect(state.servers[5]?.ignoreCertificateValidation, isTrue);
      expect(state.servers[5]?.createdAt, now);
      expect(state.accounts.keys, [7]);
      expect(state.accounts[7]?.serverInstanceId, 5);
      expect(state.accounts[7]?.remoteUserId, 42);
      expect(state.accounts[7]?.username, 'reader');
      expect(state.accounts[7]?.apiKey, 'legacy-key');
      expect(state.selectedAccountId, 7);
      expect(state.lastAccountIdByServer, {5: 7});
      expect(state.nextServerId, 6);
      expect(state.nextAccountId, 8);
      expect(container.read(activeCredentialProvider)?.apiKey, 'legacy-key');

      expect(await db.select(db.servers).get(), hasLength(1));
      expect(await db.select(db.users).get(), hasLength(1));

      final legacyCredentials = await secureStorage.read(
        legacyCredentialsStorageKey,
      );
      expect(legacyCredentials, isNotNull);
      final decoded = LegacyCredentialsState.fromJson(
        jsonDecode(legacyCredentials!.data) as Map<String, dynamic>,
      );
      expect(decoded.seeded, isTrue);
      expect(decoded.url, 'HTTPS://Kavita.Example/');
      expect(legacyCredentials.expireAt, isNotNull);

      expect(
        await secureStorage.read(legacyUserCredentialsStorageKey),
        isNull,
      );
      expect(
        await db.storageDao.read(legacyCurrentUserStorageKey),
        isNull,
      );
      expect(
        await db.storageDao.read(legacySelectedUserStorageKey),
        isNull,
      );
      final settings = await db.storageDao.read('GeneralSettings');
      expect(settings?.data, '{"theme":"dark"}');
      expect(
        (await secureStorage.read(ServerRegistryRepository.registryKey))
            ?.expireAt,
        isNull,
      );
    },
  );

  test(
    'no legacy user preserves legacy keys and leaves credentials unseeded',
    () async {
      await db.storageDao.write(
        RiverpodStorageCompanion.insert(
          key: 'GeneralSettings',
          data: '{"theme":"dark"}',
        ),
      );
      await db.storageDao.write(
        RiverpodStorageCompanion.insert(
          key: 'selected_user',
          data: '42',
        ),
      );
      await secureStorage.write(
        legacyCredentialsStorageKey,
        jsonEncode(
          const LegacyCredentialsState(
            url: 'https://kavita.example',
            apiKey: 'legacy-key',
          ).toJson(),
        ),
        const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
      );
      await secureStorage.write(
        legacyUserCredentialsStorageKey,
        '{}',
        const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
      );

      final container = buildContainer();
      final state = await settle(container);

      expect(state.servers, isEmpty);
      expect(state.accounts, isEmpty);
      expect(await db.select(db.servers).get(), isEmpty);
      expect(await db.select(db.users).get(), isEmpty);
      expect(
        (await secureStorage.read(legacyUserCredentialsStorageKey))?.data,
        '{}',
      );
      expect(
        (await db.storageDao.read(legacySelectedUserStorageKey))?.data,
        '42',
      );
      final legacyCredentials = await secureStorage.read(
        legacyCredentialsStorageKey,
      );
      expect(legacyCredentials?.expireAt, isNull);
      expect(
        LegacyCredentialsState.fromJson(
          jsonDecode(legacyCredentials!.data) as Map<String, dynamic>,
        ).seeded,
        isFalse,
      );
      expect(
        (await db.storageDao.read('GeneralSettings'))?.data,
        '{"theme":"dark"}',
      );
    },
  );

  test(
    'legacy user with missing credentials preserves legacy state for retry',
    () async {
      await _insertIdentity(db, serverId: 1, accountId: 1);
      await _insertLegacyCurrentUser(db);
      await db.storageDao.write(
        RiverpodStorageCompanion.insert(
          key: 'selected_user',
          data: '1',
        ),
      );
      await secureStorage.write(
        legacyUserCredentialsStorageKey,
        '{}',
        const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
      );

      final container = buildContainer();
      final state = await settle(container);

      expect(state.servers, isEmpty);
      expect(state.accounts, isEmpty);
      expect(
        await db.storageDao.read(legacyCurrentUserStorageKey),
        isNotNull,
      );
      expect(
        await db.storageDao.read(legacySelectedUserStorageKey),
        isNotNull,
      );
      expect(
        await secureStorage.read(legacyUserCredentialsStorageKey),
        isNotNull,
      );
      expect(await secureStorage.read(legacyCredentialsStorageKey), isNull);
      expect(
        await secureStorage.read(ServerRegistryRepository.registryKey),
        isNull,
      );
      expect(await db.select(db.servers).get(), hasLength(1));
      expect(await db.select(db.users).get(), hasLength(1));
    },
  );

  test(
    'legacy user with incomplete credentials preserves legacy state for retry',
    () async {
      await _insertIdentity(db, serverId: 1, accountId: 1);
      await _insertLegacyCurrentUser(db);
      await secureStorage.write(
        legacyUserCredentialsStorageKey,
        '{}',
        const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
      );
      await secureStorage.write(
        legacyCredentialsStorageKey,
        jsonEncode(
          const LegacyCredentialsState(
            url: 'https://kavita.example',
            apiKey: '   ',
          ).toJson(),
        ),
        const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
      );

      final container = buildContainer();
      final state = await settle(container);

      expect(state.servers, isEmpty);
      expect(state.accounts, isEmpty);
      expect(
        await db.storageDao.read(legacyCurrentUserStorageKey),
        isNotNull,
      );
      expect(
        await secureStorage.read(legacyUserCredentialsStorageKey),
        isNotNull,
      );
      final legacyCredentials = await secureStorage.read(
        legacyCredentialsStorageKey,
      );
      expect(legacyCredentials?.expireAt, isNull);
      expect(
        LegacyCredentialsState.fromJson(
          jsonDecode(legacyCredentials!.data) as Map<String, dynamic>,
        ).seeded,
        isFalse,
      );
    },
  );

  test(
    'legacy user with invalid credentials preserves legacy state for retry',
    () async {
      await _insertIdentity(db, serverId: 1, accountId: 1);
      await _insertLegacyCurrentUser(db);
      await secureStorage.write(
        legacyUserCredentialsStorageKey,
        '{}',
        const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
      );
      await secureStorage.write(
        legacyCredentialsStorageKey,
        jsonEncode(
          const LegacyCredentialsState(
            url: 'not a server url',
            apiKey: 'legacy-key',
          ).toJson(),
        ),
        const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
      );

      final container = buildContainer();
      final state = await settle(container);

      expect(state.servers, isEmpty);
      expect(state.accounts, isEmpty);
      expect(
        await db.storageDao.read(legacyCurrentUserStorageKey),
        isNotNull,
      );
      expect(
        await secureStorage.read(legacyUserCredentialsStorageKey),
        isNotNull,
      );
      final legacyCredentials = await secureStorage.read(
        legacyCredentialsStorageKey,
      );
      expect(legacyCredentials?.expireAt, isNull);
      expect(
        LegacyCredentialsState.fromJson(
          jsonDecode(legacyCredentials!.data) as Map<String, dynamic>,
        ).seeded,
        isFalse,
      );
    },
  );

  test(
    'legacy user without migrated identity rows does not create rows or clean up',
    () async {
      await _insertLegacyCurrentUser(db);
      await secureStorage.write(
        legacyUserCredentialsStorageKey,
        '{}',
        const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
      );
      await secureStorage.write(
        legacyCredentialsStorageKey,
        jsonEncode(
          const LegacyCredentialsState(
            url: 'https://kavita.example',
            apiKey: 'legacy-key',
          ).toJson(),
        ),
        const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
      );

      final container = buildContainer();
      final state = await settle(container);

      expect(state.servers, isEmpty);
      expect(state.accounts, isEmpty);
      expect(await db.select(db.servers).get(), isEmpty);
      expect(await db.select(db.users).get(), isEmpty);
      expect(
        await db.storageDao.read(legacyCurrentUserStorageKey),
        isNotNull,
      );
      expect(
        await secureStorage.read(legacyUserCredentialsStorageKey),
        isNotNull,
      );
      final legacyCredentials = await secureStorage.read(
        legacyCredentialsStorageKey,
      );
      expect(legacyCredentials?.expireAt, isNull);
      expect(
        LegacyCredentialsState.fromJson(
          jsonDecode(legacyCredentials!.data) as Map<String, dynamic>,
        ).seeded,
        isFalse,
      );
    },
  );

  test(
    'interrupted cleanup after seeded registry persistence is completed on restart',
    () async {
      final now = DateTime.utc(2026);
      await _insertIdentity(db, serverId: 1, accountId: 1, now: now);
      final seededState = ServerRegistryState(
        servers: {
          1: ServerRecord(
            id: 1,
            url: 'https://kavita.example',
            createdAt: now,
            lastModified: now,
          ),
        },
        accounts: {
          1: AccountRecord(
            id: 1,
            serverInstanceId: 1,
            remoteUserId: 42,
            username: 'reader',
            apiKey: 'legacy-key',
            createdAt: now,
            lastModified: now,
          ),
        },
        selectedAccountId: 1,
        lastAccountIdByServer: {1: 1},
        nextServerId: 2,
        nextAccountId: 2,
      );
      await secureStorage.write(
        ServerRegistryRepository.registryKey,
        jsonEncode(seededState.toJson()),
        const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
      );
      await _insertLegacyCurrentUser(db);
      await secureStorage.write(
        legacyUserCredentialsStorageKey,
        '{}',
        const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
      );
      await secureStorage.write(
        legacyCredentialsStorageKey,
        jsonEncode(
          const LegacyCredentialsState(
            url: 'https://kavita.example',
            apiKey: 'legacy-key',
          ).toJson(),
        ),
        const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
      );

      final container = buildContainer();
      final state = await settle(container);

      expect(state, seededState);
      expect(
        await db.storageDao.read(legacyCurrentUserStorageKey),
        isNull,
      );
      expect(
        await secureStorage.read(legacyUserCredentialsStorageKey),
        isNull,
      );
      final legacyCredentials = await secureStorage.read(
        legacyCredentialsStorageKey,
      );
      expect(legacyCredentials?.expireAt, isNotNull);
      expect(
        LegacyCredentialsState.fromJson(
          jsonDecode(legacyCredentials!.data) as Map<String, dynamic>,
        ).seeded,
        isTrue,
      );
    },
  );

  test(
    'persisted registry finishes cleanup after CurrentUser was already deleted',
    () async {
      final now = DateTime.utc(2026);
      await _insertIdentity(db, serverId: 1, accountId: 1, now: now);
      final seededState = ServerRegistryState(
        servers: {
          1: ServerRecord(
            id: 1,
            url: 'https://kavita.example',
            createdAt: now,
            lastModified: now,
          ),
        },
        accounts: {
          1: AccountRecord(
            id: 1,
            serverInstanceId: 1,
            remoteUserId: 42,
            username: 'reader',
            apiKey: 'legacy-key',
            createdAt: now,
            lastModified: now,
          ),
        },
        selectedAccountId: 1,
        lastAccountIdByServer: {1: 1},
        nextServerId: 2,
        nextAccountId: 2,
      );
      await secureStorage.write(
        ServerRegistryRepository.registryKey,
        jsonEncode(seededState.toJson()),
        const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
      );
      // Simulate an earlier interrupted cleanup where CurrentUser was already
      // removed but selection/WIP keys and unseeded credentials remain.
      await db.storageDao.write(
        RiverpodStorageCompanion.insert(
          key: legacySelectedUserStorageKey,
          data: '1',
        ),
      );
      await db.storageDao.write(
        RiverpodStorageCompanion.insert(
          key: legacyUserCredentialsStorageKey,
          data: '{}',
        ),
      );
      await secureStorage.write(
        legacyUserCredentialsStorageKey,
        '{}',
        const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
      );
      await secureStorage.write(
        legacyCredentialsStorageKey,
        jsonEncode(
          const LegacyCredentialsState(
            url: 'https://unrelated.example',
            apiKey: 'legacy-key',
          ).toJson(),
        ),
        const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
      );

      final container = buildContainer();
      final state = await settle(container);

      expect(state, seededState);
      expect(
        await db.storageDao.read(legacyCurrentUserStorageKey),
        isNull,
      );
      expect(
        await db.storageDao.read(legacySelectedUserStorageKey),
        isNull,
      );
      expect(
        await db.storageDao.read(legacyUserCredentialsStorageKey),
        isNull,
      );
      expect(
        await secureStorage.read(legacyUserCredentialsStorageKey),
        isNull,
      );
      final legacyCredentials = await secureStorage.read(
        legacyCredentialsStorageKey,
      );
      expect(legacyCredentials?.expireAt, isNotNull);
      expect(
        LegacyCredentialsState.fromJson(
          jsonDecode(legacyCredentials!.data) as Map<String, dynamic>,
        ).seeded,
        isTrue,
      );
    },
  );

  test('seeding is idempotent on restart', () async {
    final now = DateTime.utc(2026);
    await db
        .into(db.servers)
        .insert(
          ServersCompanion.insert(
            id: const Value(1),
            created: Value(now),
            lastModified: Value(now),
          ),
        );
    await db
        .into(db.users)
        .insert(
          UsersCompanion.insert(
            id: const Value(1),
            serverInstanceId: 1,
            remoteId: 42,
            username: 'reader',
            created: Value(now),
            lastModified: Value(now),
          ),
        );
    await db.storageDao.write(
      RiverpodStorageCompanion.insert(
        key: 'CurrentUser',
        data: jsonEncode({'id': 42, 'username': 'reader'}),
      ),
    );
    await secureStorage.write(
      legacyCredentialsStorageKey,
      jsonEncode(
        const LegacyCredentialsState(
          url: 'https://kavita.example',
          apiKey: 'legacy-key',
        ).toJson(),
      ),
      const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
    );

    final first = buildContainer();
    final seeded = await settle(first);
    final expiry = (await secureStorage.read(
      legacyCredentialsStorageKey,
    ))!.expireAt;
    first.dispose();

    final second = buildContainer();
    final reloaded = await settle(second);

    expect(reloaded, seeded);
    expect(await db.select(db.servers).get(), hasLength(1));
    expect(await db.select(db.users).get(), hasLength(1));
    expect(
      (await secureStorage.read(legacyCredentialsStorageKey))?.expireAt,
      expiry,
    );
  });

  test('already-seeded legacy credentials keep their expiry', () async {
    await secureStorage.write(
      legacyCredentialsStorageKey,
      jsonEncode(
        const LegacyCredentialsState(
          url: 'https://kavita.example',
          apiKey: 'legacy-key',
          seeded: true,
        ).toJson(),
      ),
      const StorageOptions(cacheTime: StorageCacheTime(Duration(hours: 1))),
    );
    final before = await secureStorage.read(legacyCredentialsStorageKey);

    final container = buildContainer();
    await settle(container);

    final after = await secureStorage.read(legacyCredentialsStorageKey);
    expect(after?.expireAt, before?.expireAt);
    expect(after?.data, before?.data);
  });

  test(
    'removing an account cascades user data and queue while keeping shared server data and files',
    () async {
      stubVerify(const UserModel(id: 42, username: 'alice'));
      final container = buildContainer();
      final notifier = container.read(serverRegistryProvider.notifier);
      await notifier.addServer(
        url: 'https://kavita.example',
        apiKey: 'alice-key',
      );
      stubVerify(const UserModel(id: 7, username: 'bob'));
      await notifier.addAccount(serverInstanceId: 1, apiKey: 'bob-key');

      await _seedCatalog(db, serverInstanceId: 1);
      await _seedUserData(db, serverInstanceId: 1, userId: 1);
      await _seedUserData(db, serverInstanceId: 1, userId: 2);
      await baseStorage.writeBytes(
        'servers/1/chapters/1/0',
        Uint8List.fromList([1, 2]),
      );
      await baseStorage.writeBytes(
        'servers/1/covers/series/1',
        Uint8List.fromList([3]),
      );
      final queueRepository = await container.read(
        downloadQueueRepositoryProvider.future,
      );
      await queueRepository.writeQueue(1, {10});
      await queueRepository.writeQueue(2, {20});

      await notifier.removeAccount(1);

      expect((await db.select(db.users).get()).map((row) => row.id), [2]);
      expect(
        (await db.select(db.userSettings).get()).map((row) => row.userId),
        [2],
      );
      expect(
        (await db.select(db.highlightSlots).get()).map((row) => row.userId),
        [2],
      );
      expect(
        (await db.select(db.readingProgress).get()).map((row) => row.userId),
        [2],
      );
      expect(await db.select(db.series).get(), hasLength(1));
      expect(await baseStorage.exists('servers/1/chapters/1/0'), isTrue);
      expect(await baseStorage.exists('servers/1/covers/series/1'), isTrue);
      expect(await queueRepository.readQueues(), {
        2: {20},
      });
    },
  );

  test(
    'removing the active server cascades its rows, namespace and queues and switches selection',
    () async {
      stubVerify(const UserModel(id: 42, username: 'alice'));
      final container = buildContainer();
      final notifier = container.read(serverRegistryProvider.notifier);
      await notifier.addServer(
        url: 'https://first.example',
        apiKey: 'first-key',
      );
      stubVerify(const UserModel(id: 7, username: 'bob'));
      await notifier.addServer(
        url: 'https://second.example',
        apiKey: 'second-key',
      );

      await _seedCatalog(db, serverInstanceId: 1);
      await _seedCatalog(db, serverInstanceId: 2);
      await _seedUserData(db, serverInstanceId: 1, userId: 1);
      await _seedUserData(db, serverInstanceId: 2, userId: 2);
      await baseStorage.writeBytes(
        'servers/1/chapters/1/0',
        Uint8List.fromList([1]),
      );
      await baseStorage.writeBytes(
        'servers/2/chapters/1/0',
        Uint8List.fromList([2]),
      );
      final queueRepository = await container.read(
        downloadQueueRepositoryProvider.future,
      );
      await queueRepository.writeQueue(1, {1});
      await queueRepository.writeQueue(2, {2});

      await notifier.selectAccount(1);
      await notifier.removeServer(1);

      final state = container.read(serverRegistryProvider).requireValue;
      expect(state.servers.keys, [2]);
      expect(state.accounts.keys, [2]);
      expect(state.selectedAccountId, 2);
      expect(container.read(activeAccountProvider)?.id, 2);

      expect(
        (await db.select(db.servers).get()).map((row) => row.id),
        [2],
      );
      expect((await db.select(db.users).get()).map((row) => row.id), [2]);
      expect(
        (await db.select(db.series).get()).map(
          (row) => row.serverInstanceId,
        ),
        [2],
      );
      expect(
        (await db.select(db.readingProgress).get()).map(
          (row) => row.serverInstanceId,
        ),
        [2],
      );
      expect(
        (await db.select(db.userSettings).get()).map((row) => row.userId),
        [2],
      );
      expect(
        (await db.select(db.highlightSlots).get()).map((row) => row.userId),
        [2],
      );

      expect(await baseStorage.exists('servers/1/chapters/1/0'), isFalse);
      expect(await baseStorage.exists('servers/2/chapters/1/0'), isTrue);
      expect(await queueRepository.readQueues(), {
        2: {2},
      });
    },
  );
}
