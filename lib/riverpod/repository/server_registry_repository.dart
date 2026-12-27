import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart' show Value;
import 'package:hooks_riverpod/experimental/persist.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/legacy_credentials_state.dart';
import 'package:kover/models/server_registry.dart';
import 'package:kover/models/server_registry_exceptions.dart';
import 'package:kover/riverpod/repository/database_provider.dart';
import 'package:kover/riverpod/repository/secure_storage.dart';
import 'package:kover/utils/logging.dart';
import 'package:kover/utils/server_url.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'server_registry_repository.g.dart';

@Riverpod(keepAlive: true)
ServerRegistryRepository serverRegistryRepository(Ref ref) {
  return ServerRegistryRepository(
    db: ref.watch(databaseProvider),
    secureStorage: ref.watch(secureStorageProvider),
  );
}

/// Persists the secure server/account registry and keeps the relational
/// `Servers`/`Users` identity rows in sync with its local ids.
class const ServerRegistryRepository({
  required final AppDatabase _db,
  required final Storage<String, String> _secureStorage,
}) {
  static const registryKey = serverRegistryStorageKey;
  static const _foreverOptions = StorageOptions(
    cacheTime: StorageCacheTime.unsafe_forever,
  );
  static const _defaultOptions = StorageOptions();

  /// Load the registry, seeding it from legacy single-server auth state when
  /// the registry is still empty.
  Future<ServerRegistryState> loadOrSeed() async {
    final stored = await readRegistry();
    var state = _normalize(stored ?? const ServerRegistryState());
    final snapshot = await _readIdentitySnapshot();
    state = _withSupportedIds(state, snapshot);

    final credentials = await _readLegacyCredentials();
    final legacyUser = await _readLegacyUser();

    if (state.servers.isNotEmpty || state.accounts.isNotEmpty) {
      // A non-empty registry is safely persisted. Finish cleanup
      // independently of the current legacy user/credentials state so an
      // interrupted cleanup can complete even if CurrentUser was already
      // deleted or keys no longer match this registry.
      await _markSeededAndCleanup();
      return state;
    }

    if (legacyUser != null && credentials != null) {
      final seeded = await _trySeed(
        credentials: credentials,
        legacyUser: legacyUser,
        snapshot: snapshot,
      );
      if (seeded != null) {
        await writeRegistry(seeded);
        // Only mark/cleanup after the registry has been safely persisted.
        await _markSeededAndCleanup();
        return seeded;
      }
    }

    // Legacy input is missing, incomplete or does not match migrated rows.
    // Leave all legacy state untouched so a later startup can retry.
    return state;
  }

  /// Read the persisted registry, or null when nothing has been stored yet.
  ///
  /// Throws [CorruptServerRegistryException] when an entry exists but cannot
  /// be decoded, so callers never overwrite it with an empty registry.
  Future<ServerRegistryState?> readRegistry() async {
    final entry = await _secureStorage.read(registryKey);
    if (entry == null) return null;
    try {
      final decoded = jsonDecode(entry.data);
      if (decoded is! Map) {
        throw const FormatException('Registry is not a JSON object');
      }
      return ServerRegistryState.fromJson(Map<String, dynamic>.from(decoded));
    } catch (error) {
      log.warning(
        'could not decode server registry',
        attributes: {'error': error},
      );
      throw CorruptServerRegistryException(error);
    }
  }

  /// Persist [state] indefinitely in secure storage.
  Future<void> writeRegistry(ServerRegistryState state) async {
    await _secureStorage.write(
      registryKey,
      jsonEncode(state.toJson()),
      _foreverOptions,
    );
  }

  /// Run [action] inside a database transaction.
  Future<T> transaction<T>(Future<T> Function() action) {
    return _db.transaction(action);
  }

  Future<List<Server>> readServers() => _db.usersDao.getServers();

  Future<List<User>> readUsers() => _db.usersDao.getUsers();

  Future<void> insertServerRow({
    required int id,
    required String? name,
    required DateTime createdAt,
    required DateTime lastModified,
  }) {
    return _db.usersDao.insertServer(
      ServersCompanion.insert(
        id: Value(id),
        name: Value(name),
        created: Value(createdAt),
        lastModified: Value(lastModified),
      ),
    );
  }

  Future<void> updateServerRow({
    required int id,
    required String? name,
    required DateTime lastModified,
  }) {
    return _db.usersDao.updateServer(
      id,
      ServersCompanion(
        name: Value(name),
        lastModified: Value(lastModified),
      ),
    );
  }

  Future<void> deleteServerRow(int id) => _db.usersDao.deleteServer(id);

  Future<void> insertAccountRow({
    required int id,
    required int serverInstanceId,
    required int remoteUserId,
    required String username,
    required DateTime createdAt,
    required DateTime lastModified,
  }) {
    return _db.usersDao.insertUser(
      UsersCompanion.insert(
        id: Value(id),
        serverInstanceId: serverInstanceId,
        remoteId: remoteUserId,
        username: username,
        created: Value(createdAt),
        lastModified: Value(lastModified),
      ),
    );
  }

  Future<void> updateAccountRow({
    required int id,
    required String username,
    required DateTime lastModified,
  }) {
    return _db.usersDao.updateUser(
      id,
      UsersCompanion(
        username: Value(username),
        lastModified: Value(lastModified),
      ),
    );
  }

  Future<void> deleteAccountRow(int id) => _db.usersDao.deleteUser(id);

  /// Mark the legacy credentials entry as seeded with the default expiry so
  /// it returns to normal cleanup.
  ///
  /// Returns whether the legacy credentials entry is safely marked as seeded.
  Future<bool> markLegacyCredentialsSeeded() async {
    final entry = await _secureStorage.read(legacyCredentialsStorageKey);
    if (entry == null) return false;

    try {
      final decoded = jsonDecode(entry.data);
      if (decoded is! Map) return false;
      final legacy = LegacyCredentialsState.fromJson(
        Map<String, dynamic>.from(decoded),
      );
      if (legacy.seeded) return true;

      await _secureStorage.write(
        legacyCredentialsStorageKey,
        jsonEncode(legacy.copyWith(seeded: true).toJson()),
        _defaultOptions,
      );
      return true;
    } catch (error) {
      log.warning(
        'could not mark legacy credentials seeded',
        attributes: {'error': error},
      );
      return false;
    }
  }

  /// Remove the legacy persisted user/auth keys once the new registry has
  /// been safely stored.
  Future<void> cleanupLegacyKeys() async {
    for (final key in const [
      legacyCurrentUserStorageKey,
      legacySelectedUserStorageKey,
      legacyUserCredentialsStorageKey,
    ]) {
      try {
        await _secureStorage.delete(key);
      } catch (error) {
        log.warning(
          'could not remove legacy secure key',
          attributes: {'key': key, 'error': error},
        );
      }
      try {
        await _db.storageDao.deleteKey(key);
      } catch (error) {
        log.warning(
          'could not remove legacy storage key',
          attributes: {'key': key, 'error': error},
        );
      }
    }
  }

  Future<void> _markSeededAndCleanup() async {
    await markLegacyCredentialsSeeded();
    await cleanupLegacyKeys();
  }

  bool _hasValidLegacyCredentials(LegacyCredentialsState? credentials) {
    if (credentials == null) return false;
    final rawUrl = credentials.url?.trim() ?? '';
    final apiKey = credentials.apiKey?.trim() ?? '';
    if (rawUrl.isEmpty || apiKey.isEmpty) return false;
    try {
      normalizeServerUrl(rawUrl);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<LegacyCredentialsState?> _readLegacyCredentials() async {
    final entry = await _secureStorage.read(legacyCredentialsStorageKey);
    if (entry == null) return null;
    try {
      final decoded = jsonDecode(entry.data);
      if (decoded is! Map) return null;
      return LegacyCredentialsState.fromJson(
        Map<String, dynamic>.from(decoded),
      );
    } catch (error) {
      log.warning(
        'could not decode legacy credentials',
        attributes: {'error': error},
      );
      return null;
    }
  }

  Future<({int id, String username})?> _readLegacyUser() async {
    final persisted = await _db.storageDao.read(legacyCurrentUserStorageKey);
    if (persisted != null) {
      final user = _parseLegacyUser(persisted.data);
      if (user != null) return user;
    }

    final entry = await _secureStorage.read(legacyCurrentUserStorageKey);
    if (entry != null) {
      return _parseLegacyUser(entry.data);
    }
    return null;
  }

  ({int id, String username})? _parseLegacyUser(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final id = decoded['id'];
      if (id is! num || id.toInt() <= 0) return null;
      final username = decoded['username'];
      return (
        id: id.toInt(),
        username: username is String ? username : '',
      );
    } catch (_) {
      return null;
    }
  }

  Future<({List<Server> servers, List<User> users})>
  _readIdentitySnapshot() async {
    final servers = await _db.usersDao.getServers();
    final users = await _db.usersDao.getUsers();
    return (servers: servers, users: users);
  }

  Future<ServerRegistryState?> _trySeed({
    required LegacyCredentialsState credentials,
    required ({int id, String username}) legacyUser,
    required ({List<Server> servers, List<User> users}) snapshot,
  }) async {
    if (!_hasValidLegacyCredentials(credentials)) return null;

    final rawUrl = credentials.url!.trim();
    final apiKey = credentials.apiKey!.trim();
    final String url;
    try {
      url = normalizeServerUrl(rawUrl);
    } catch (_) {
      return null;
    }

    User? account;
    Server? server;
    for (final candidate in snapshot.users) {
      if (candidate.remoteId != legacyUser.id) continue;
      final owner = snapshot.servers
          .where((item) => item.id == candidate.serverInstanceId)
          .firstOrNull;
      if (owner == null) continue;
      account = candidate;
      server = owner;
      break;
    }

    // Seeding only uses the identity rows migrated by v19. Never invent fresh
    // server/account rows when the migrated rows are missing.
    if (account == null || server == null) return null;

    final username = account.username.isEmpty
        ? legacyUser.username
        : account.username;
    final serverRecord = ServerRecord(
      id: server.id,
      name: server.name,
      url: url,
      customHeaders: normalizeCustomHeaders(credentials.customHeaders),
      ignoreCertificateValidation: credentials.ignoreCertificateValidation,
      createdAt: server.created,
      lastModified: server.lastModified,
    );
    final accountRecord = AccountRecord(
      id: account.id,
      serverInstanceId: server.id,
      remoteUserId: account.remoteId,
      username: username,
      apiKey: apiKey,
      createdAt: account.created,
      lastModified: account.lastModified,
    );

    final maxServerId = snapshot.servers
        .map((item) => item.id)
        .fold<int>(0, max);
    final maxAccountId = snapshot.users
        .map((item) => item.id)
        .fold<int>(0, max);

    return ServerRegistryState(
      servers: {server.id: serverRecord},
      accounts: {account.id: accountRecord},
      selectedAccountId: account.id,
      lastAccountIdByServer: {server.id: account.id},
      nextServerId: maxServerId + 1,
      nextAccountId: maxAccountId + 1,
    );
  }

  ServerRegistryState _normalize(ServerRegistryState state) {
    final servers = <int, ServerRecord>{
      for (final entry in state.servers.entries)
        if (entry.value.id == entry.key) entry.key: entry.value,
    };
    final accounts = <int, AccountRecord>{
      for (final entry in state.accounts.entries)
        if (entry.value.id == entry.key &&
            servers.containsKey(entry.value.serverInstanceId))
          entry.key: entry.value,
    };

    final lastAccountIdByServer = <int, int>{};
    for (final entry in state.lastAccountIdByServer.entries) {
      final account = accounts[entry.value];
      if (account == null || account.serverInstanceId != entry.key) continue;
      lastAccountIdByServer[entry.key] = entry.value;
    }

    final selected = state.selectedAccountId;
    final selectedAccountId = selected != null && accounts.containsKey(selected)
        ? selected
        : null;

    final nextServerId = max(
      state.nextServerId,
      servers.keys.fold<int>(0, max) + 1,
    );
    final nextAccountId = max(
      state.nextAccountId,
      accounts.keys.fold<int>(0, max) + 1,
    );

    return state.copyWith(
      servers: servers,
      accounts: accounts,
      selectedAccountId: selectedAccountId,
      lastAccountIdByServer: lastAccountIdByServer,
      nextServerId: nextServerId,
      nextAccountId: nextAccountId,
    );
  }

  ServerRegistryState _withSupportedIds(
    ServerRegistryState state,
    ({List<Server> servers, List<User> users}) snapshot,
  ) {
    final maxServerId = [
      ...state.servers.keys,
      ...snapshot.servers.map((item) => item.id),
    ].fold<int>(0, max);
    final maxAccountId = [
      ...state.accounts.keys,
      ...snapshot.users.map((item) => item.id),
    ].fold<int>(0, max);

    return state.copyWith(
      nextServerId: max(state.nextServerId, maxServerId + 1),
      nextAccountId: max(state.nextAccountId, maxAccountId + 1),
    );
  }
}
