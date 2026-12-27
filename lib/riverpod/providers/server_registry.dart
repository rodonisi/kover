import 'dart:async';

import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/credential_model.dart';
import 'package:kover/models/removal_cleanup_warning.dart';
import 'package:kover/models/server_registry.dart';
import 'package:kover/models/server_registry_exceptions.dart';
import 'package:kover/models/user_model.dart';
import 'package:kover/riverpod/managers/active_work_coordinator.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/riverpod/repository/auth_repository.dart';
import 'package:kover/riverpod/repository/download_queue_repository.dart';
import 'package:kover/riverpod/repository/server_registry_repository.dart';
import 'package:kover/utils/logging.dart';
import 'package:kover/utils/server_url.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'server_registry.g.dart';

Duration? _noRetry(int retryCount, Object error) => null;

@Riverpod(keepAlive: true, retry: _noRetry)
class ServerRegistry extends _$ServerRegistry {
  Future<void> _tail = Future.value();

  @override
  Future<ServerRegistryState> build() {
    return ref.watch(serverRegistryRepositoryProvider).loadOrSeed();
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final previous = _tail;
    final result = previous.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (_, _) {});
    return result;
  }

  /// Validate a new server and account, then store and select them.
  ///
  /// If [url] already belongs to a known server, the existing server
  /// transport settings are reused (and duplicate accounts are updated).
  Future<AccountRecord> addServer({
    required String url,
    required String apiKey,
    Map<String, String> customHeaders = const {},
    bool ignoreCertificateValidation = false,
    String? name,
  }) {
    return _serialized(() async {
      final normalizedUrl = normalizeServerUrl(url);
      final key = apiKey.trim();
      if (key.isEmpty) throw InvalidCredentialsException();

      final current = await future;
      final existingServer = current.servers.values
          .where((server) => _matchesUrl(server.url, normalizedUrl))
          .firstOrNull;

      final user = await _verify(
        url: existingServer?.url ?? normalizedUrl,
        apiKey: key,
        customHeaders:
            existingServer?.customHeaders ??
            normalizeCustomHeaders(customHeaders),
        ignoreCertificateValidation:
            existingServer?.ignoreCertificateValidation ??
            ignoreCertificateValidation,
      );

      final now = DateTime.timestamp();
      final repository = ref.read(serverRegistryRepositoryProvider);

      if (existingServer != null) {
        final update = _applyAccount(
          current: current,
          serverInstanceId: existingServer.id,
          apiKey: key,
          user: user,
          now: now,
        );
        await repository.transaction(() async {
          if (update.created) {
            await repository.insertAccountRow(
              id: update.account.id,
              serverInstanceId: update.account.serverInstanceId,
              remoteUserId: update.account.remoteUserId,
              username: update.account.username,
              createdAt: update.account.createdAt,
              lastModified: update.account.lastModified,
            );
          } else {
            await repository.updateAccountRow(
              id: update.account.id,
              username: update.account.username,
              lastModified: update.account.lastModified,
            );
          }
          await repository.writeRegistry(update.state);
        });
        state = AsyncData(update.state);
        return update.account;
      }

      final serverId = current.nextServerId;
      final server = ServerRecord(
        id: serverId,
        name: _normalizeName(name),
        url: normalizedUrl,
        customHeaders: normalizeCustomHeaders(customHeaders),
        ignoreCertificateValidation: ignoreCertificateValidation,
        createdAt: now,
        lastModified: now,
      );
      final withServer = current.copyWith(
        servers: {...current.servers, serverId: server},
        nextServerId: serverId + 1,
      );
      final update = _applyAccount(
        current: withServer,
        serverInstanceId: serverId,
        apiKey: key,
        user: user,
        now: now,
      );
      await repository.transaction(() async {
        await repository.insertServerRow(
          id: server.id,
          name: server.name,
          createdAt: server.createdAt,
          lastModified: server.lastModified,
        );
        await repository.insertAccountRow(
          id: update.account.id,
          serverInstanceId: update.account.serverInstanceId,
          remoteUserId: update.account.remoteUserId,
          username: update.account.username,
          createdAt: update.account.createdAt,
          lastModified: update.account.lastModified,
        );
        await repository.writeRegistry(update.state);
      });
      state = AsyncData(update.state);
      return update.account;
    });
  }

  /// Validate an API key for an existing server and store/select its account.
  Future<AccountRecord> addAccount({
    required int serverInstanceId,
    required String apiKey,
  }) {
    return _serialized(() async {
      final current = await future;
      final server = current.servers[serverInstanceId];
      if (server == null) throw const ServerNotFoundException();

      final key = apiKey.trim();
      if (key.isEmpty) throw InvalidCredentialsException();

      final user = await _verify(
        url: server.url,
        apiKey: key,
        customHeaders: server.customHeaders,
        ignoreCertificateValidation: server.ignoreCertificateValidation,
      );

      final now = DateTime.timestamp();
      final update = _applyAccount(
        current: current,
        serverInstanceId: serverInstanceId,
        apiKey: key,
        user: user,
        now: now,
      );
      final repository = ref.read(serverRegistryRepositoryProvider);
      await repository.transaction(() async {
        if (update.created) {
          await repository.insertAccountRow(
            id: update.account.id,
            serverInstanceId: update.account.serverInstanceId,
            remoteUserId: update.account.remoteUserId,
            username: update.account.username,
            createdAt: update.account.createdAt,
            lastModified: update.account.lastModified,
          );
        } else {
          await repository.updateAccountRow(
            id: update.account.id,
            username: update.account.username,
            lastModified: update.account.lastModified,
          );
        }
        await repository.writeRegistry(update.state);
      });
      state = AsyncData(update.state);
      return update.account;
    });
  }

  /// Update the API key of an existing account after validating that the
  /// key still belongs to the same remote user.
  Future<AccountRecord> updateAccountApiKey({
    required int accountId,
    required String apiKey,
  }) {
    return _serialized(() async {
      final current = await future;
      final account = current.accounts[accountId];
      if (account == null) throw const AccountNotFoundException();
      final server = current.servers[account.serverInstanceId];
      if (server == null) throw const ServerNotFoundException();

      final key = apiKey.trim();
      if (key.isEmpty) throw InvalidCredentialsException();

      final user = await _verify(
        url: server.url,
        apiKey: key,
        customHeaders: server.customHeaders,
        ignoreCertificateValidation: server.ignoreCertificateValidation,
      );
      if (user.id != account.remoteUserId) {
        throw const AccountMismatchException();
      }

      final now = DateTime.timestamp();
      final updated = account.copyWith(
        username: user.username,
        apiKey: key,
        lastModified: now,
      );
      final next = current.copyWith(
        accounts: {...current.accounts, accountId: updated},
      );

      final repository = ref.read(serverRegistryRepositoryProvider);
      await repository.transaction(() async {
        await repository.updateAccountRow(
          id: accountId,
          username: updated.username,
          lastModified: now,
        );
        await repository.writeRegistry(next);
      });
      state = AsyncData(next);
      return updated;
    });
  }

  /// Update an existing account and its server transport settings.
  ///
  /// When [apiKey] is blank the current key is kept and validated against the
  /// updated transport settings. A non-blank key overrides it and must still
  /// belong to the same remote user.
  Future<AccountRecord> updateAccount({
    required int accountId,
    required String url,
    required String apiKey,
    required Map<String, String> customHeaders,
    required bool ignoreCertificateValidation,
  }) {
    return _serialized(() async {
      final current = await future;
      final account = current.accounts[accountId];
      if (account == null) throw const AccountNotFoundException();
      final server = current.servers[account.serverInstanceId];
      if (server == null) throw const ServerNotFoundException();

      final normalizedUrl = normalizeServerUrl(url);
      final normalizedHeaders = normalizeCustomHeaders(customHeaders);
      final duplicate = current.servers.values.any(
        (candidate) =>
            candidate.id != server.id &&
            _matchesUrl(candidate.url, normalizedUrl),
      );
      if (duplicate) throw const ServerUrlAlreadyExistsException();

      final key = apiKey.trim();
      final nextKey = key.isEmpty ? account.apiKey : key;
      final user = await _verify(
        url: normalizedUrl,
        apiKey: nextKey,
        customHeaders: normalizedHeaders,
        ignoreCertificateValidation: ignoreCertificateValidation,
      );
      if (user.id != account.remoteUserId) {
        throw const AccountMismatchException();
      }

      final now = DateTime.timestamp();
      final updatedServer = server.copyWith(
        url: normalizedUrl,
        customHeaders: normalizedHeaders,
        ignoreCertificateValidation: ignoreCertificateValidation,
        lastModified: now,
      );
      final updatedAccount = account.copyWith(
        username: user.username,
        apiKey: nextKey,
        lastModified: now,
      );
      final next = current.copyWith(
        servers: {...current.servers, server.id: updatedServer},
        accounts: {...current.accounts, accountId: updatedAccount},
      );

      final repository = ref.read(serverRegistryRepositoryProvider);
      await repository.transaction(() async {
        await repository.updateServerRow(
          id: server.id,
          name: updatedServer.name,
          lastModified: now,
        );
        await repository.updateAccountRow(
          id: accountId,
          username: updatedAccount.username,
          lastModified: now,
        );
        await repository.writeRegistry(next);
      });
      state = AsyncData(next);
      return updatedAccount;
    });
  }

  /// Update the transport settings of an existing server.
  Future<ServerRecord> updateServer({
    required int serverInstanceId,
    required String url,
    required String? name,
    required Map<String, String> customHeaders,
    required bool ignoreCertificateValidation,
  }) {
    return _serialized(() async {
      final current = await future;
      final existing = current.servers[serverInstanceId];
      if (existing == null) throw const ServerNotFoundException();

      final normalizedUrl = normalizeServerUrl(url);
      final normalizedHeaders = normalizeCustomHeaders(customHeaders);
      final duplicate = current.servers.values.any(
        (server) =>
            server.id != serverInstanceId &&
            _matchesUrl(server.url, normalizedUrl),
      );
      if (duplicate) throw const ServerUrlAlreadyExistsException();

      final now = DateTime.timestamp();
      final updated = existing.copyWith(
        name: _normalizeName(name),
        url: normalizedUrl,
        customHeaders: normalizedHeaders,
        ignoreCertificateValidation: ignoreCertificateValidation,
        lastModified: now,
      );
      final next = current.copyWith(
        servers: {...current.servers, serverInstanceId: updated},
      );

      final repository = ref.read(serverRegistryRepositoryProvider);
      await repository.transaction(() async {
        await repository.updateServerRow(
          id: serverInstanceId,
          name: updated.name,
          lastModified: now,
        );
        await repository.writeRegistry(next);
      });
      state = AsyncData(next);
      return updated;
    });
  }

  /// Select an existing account as the active account.
  Future<void> selectAccount(int accountId) {
    return _serialized(() async {
      final current = await future;
      final account = current.accounts[accountId];
      if (account == null) return;

      final next = current.copyWith(
        selectedAccountId: accountId,
        lastAccountIdByServer: {
          ...current.lastAccountIdByServer,
          account.serverInstanceId: accountId,
        },
      );
      if (next == current) return;

      await ref.read(serverRegistryRepositoryProvider).writeRegistry(next);
      state = AsyncData(next);
    });
  }

  /// Select the last known account for [serverInstanceId].
  Future<void> selectServer(int serverInstanceId) {
    return _serialized(() async {
      final current = await future;
      if (!current.servers.containsKey(serverInstanceId)) return;
      final accounts = current.accountsForServer(serverInstanceId);
      if (accounts.isEmpty) return;

      final lastId = current.lastAccountIdByServer[serverInstanceId];
      final target = accounts.firstWhere(
        (account) => account.id == lastId,
        orElse: () => accounts.last,
      );
      if (current.selectedAccountId == target.id) return;

      final next = current.copyWith(
        selectedAccountId: target.id,
        lastAccountIdByServer: {
          ...current.lastAccountIdByServer,
          serverInstanceId: target.id,
        },
      );
      await ref.read(serverRegistryRepositoryProvider).writeRegistry(next);
      state = AsyncData(next);
    });
  }

  /// Remove an account and cascade its local user data. The server remains
  /// listed even when it has no accounts left. Cleanup failures committed
  /// after the removal are returned as warnings.
  Future<List<RemovalCleanupWarning>> removeAccount(int accountId) {
    return _serialized(() async {
      final current = await future;
      final account = current.accounts[accountId];
      if (account == null) return const [];
      final serverInstanceId = account.serverInstanceId;

      final accounts = {...current.accounts}..remove(accountId);
      final hasRemainingAccounts = accounts.values.any(
        (candidate) => candidate.serverInstanceId == serverInstanceId,
      );
      final servers = hasRemainingAccounts
          ? current.servers
          : ({...current.servers}..remove(serverInstanceId));
      final next = _applyRemoval(
        current: current,
        servers: servers,
        accounts: accounts,
        removedServerId: account.serverInstanceId,
        removedAccountId: accountId,
      );

      final repository = ref.read(serverRegistryRepositoryProvider);
      final coordinator = ref.read(activeWorkCoordinatorProvider);
      final removedIds = {accountId};
      try {
        await coordinator.quiesce(
          serverInstanceId: serverInstanceId,
          accountIds: removedIds,
        );
        await repository.transaction(() async {
          await repository.deleteAccountRow(accountId);
          if (!hasRemainingAccounts) {
            await repository.deleteServerRow(serverInstanceId);
          }
          await repository.writeRegistry(next);
        });
        state = AsyncData(next);
        await coordinator.forgetAccounts(removedIds);
        final warnings = <RemovalCleanupWarning>[];
        final queueWarning = await _removeQueues(
          serverInstanceId: serverInstanceId,
          accountIds: removedIds,
        );
        if (queueWarning != null) warnings.add(queueWarning);
        if (!hasRemainingAccounts) {
          final storageWarning = await _removeServerStorage(serverInstanceId);
          if (storageWarning != null) warnings.add(storageWarning);
        }
        return warnings;
      } catch (error) {
        await coordinator.resume(
          serverInstanceId: serverInstanceId,
          accountIds: removedIds,
        );
        rethrow;
      }
    });
  }

  /// Remove a server, its accounts and its relational rows. Cleanup failures
  /// committed after the removal are returned as warnings.
  Future<List<RemovalCleanupWarning>> removeServer(int serverInstanceId) {
    return _serialized(() async {
      final current = await future;
      if (!current.servers.containsKey(serverInstanceId)) return const [];

      final removedAccountIds = current.accounts.values
          .where((account) => account.serverInstanceId == serverInstanceId)
          .map((account) => account.id)
          .toList();
      final accounts = {...current.accounts}
        ..removeWhere(
          (_, account) => account.serverInstanceId == serverInstanceId,
        );
      final servers = {...current.servers}..remove(serverInstanceId);
      final next = _applyRemoval(
        current: current,
        servers: servers,
        accounts: accounts,
        removedServerId: serverInstanceId,
        removedAccountId:
            current.selectedAccountId != null &&
                !accounts.containsKey(current.selectedAccountId)
            ? current.selectedAccountId
            : null,
      );

      final repository = ref.read(serverRegistryRepositoryProvider);
      final coordinator = ref.read(activeWorkCoordinatorProvider);
      final removedIds = removedAccountIds.toSet();
      try {
        await coordinator.quiesce(
          serverInstanceId: serverInstanceId,
          accountIds: removedIds,
        );
        await repository.transaction(() async {
          for (final id in removedAccountIds) {
            await repository.deleteAccountRow(id);
          }
          await repository.deleteServerRow(serverInstanceId);
          await repository.writeRegistry(next);
        });
        state = AsyncData(next);
        await coordinator.forgetAccounts(removedIds);
        final warnings = <RemovalCleanupWarning>[];
        final queueWarning = await _removeQueues(
          serverInstanceId: serverInstanceId,
          accountIds: removedIds,
        );
        if (queueWarning != null) warnings.add(queueWarning);
        final storageWarning = await _removeServerStorage(serverInstanceId);
        if (storageWarning != null) warnings.add(storageWarning);
        return warnings;
      } catch (error) {
        await coordinator.resume(
          serverInstanceId: serverInstanceId,
          accountIds: removedIds,
        );
        rethrow;
      }
    });
  }

  /// Retry cleanup work that previously failed after a committed removal.
  Future<List<RemovalCleanupWarning>> retryCleanup(
    Iterable<RemovalCleanupWarning> warnings,
  ) {
    return _serialized(() async {
      final remaining = <RemovalCleanupWarning>[];
      for (final warning in warnings) {
        final result = switch (warning.target) {
          .downloadQueues => await _removeQueues(
            serverInstanceId: warning.serverInstanceId,
            accountIds: warning.accountIds,
          ),
          .serverStorage => await _removeServerStorage(
            warning.serverInstanceId,
          ),
        };
        if (result != null) remaining.add(result);
      }
      return remaining;
    });
  }

  Future<RemovalCleanupWarning?> _removeQueues({
    required int serverInstanceId,
    required Set<int> accountIds,
  }) async {
    if (accountIds.isEmpty) return null;
    try {
      final queueRepository = await ref.read(
        downloadQueueRepositoryProvider.future,
      );
      await queueRepository.removeAccounts(accountIds);
      return null;
    } catch (error) {
      log.warning(
        'could not remove persisted download queues',
        attributes: {
          'server_instance_id': serverInstanceId,
          'account_ids': accountIds,
          'error': error,
        },
      );
      return RemovalCleanupWarning(
        serverInstanceId: serverInstanceId,
        accountIds: Set.unmodifiable(accountIds),
        target: .downloadQueues,
        cause: error,
      );
    }
  }

  Future<RemovalCleanupWarning?> _removeServerStorage(
    int serverInstanceId,
  ) async {
    try {
      final storage = ref.read(baseStorageAdapterProvider);
      await storage.deletePrefix(
        StorageAdapter.serverNamespace(serverInstanceId),
      );
      return null;
    } catch (error) {
      log.warning(
        'could not remove server storage',
        attributes: {
          'server_instance_id': serverInstanceId,
          'error': error,
        },
      );
      return RemovalCleanupWarning(
        serverInstanceId: serverInstanceId,
        accountIds: const {},
        target: .serverStorage,
        cause: error,
      );
    }
  }

  Future<UserModel> _verify({
    required String url,
    required String apiKey,
    required Map<String, String> customHeaders,
    required bool ignoreCertificateValidation,
  }) {
    return ref
        .read(authRepositoryProvider)
        .verifyAccount(
          url: url,
          apiKey: apiKey,
          customHeaders: customHeaders,
          ignoreCertificateValidation: ignoreCertificateValidation,
        );
  }

  ({
    ServerRegistryState state,
    AccountRecord account,
    bool created,
  })
  _applyAccount({
    required ServerRegistryState current,
    required int serverInstanceId,
    required String apiKey,
    required UserModel user,
    required DateTime now,
  }) {
    final existing = current.accounts.values
        .where(
          (account) =>
              account.serverInstanceId == serverInstanceId &&
              account.remoteUserId == user.id,
        )
        .firstOrNull;

    if (existing != null) {
      final updated = existing.copyWith(
        username: user.username,
        apiKey: apiKey,
        lastModified: now,
      );
      final next = current.copyWith(
        accounts: {...current.accounts, existing.id: updated},
        selectedAccountId: updated.id,
        lastAccountIdByServer: {
          ...current.lastAccountIdByServer,
          serverInstanceId: updated.id,
        },
      );
      return (state: next, account: updated, created: false);
    }

    final id = current.nextAccountId;
    final account = AccountRecord(
      id: id,
      serverInstanceId: serverInstanceId,
      remoteUserId: user.id,
      username: user.username,
      apiKey: apiKey,
      createdAt: now,
      lastModified: now,
    );
    final next = current.copyWith(
      accounts: {...current.accounts, id: account},
      selectedAccountId: id,
      lastAccountIdByServer: {
        ...current.lastAccountIdByServer,
        serverInstanceId: id,
      },
      nextAccountId: id + 1,
    );
    return (state: next, account: account, created: true);
  }

  ServerRegistryState _applyRemoval({
    required ServerRegistryState current,
    required Map<int, ServerRecord> servers,
    required Map<int, AccountRecord> accounts,
    required int removedServerId,
    required int? removedAccountId,
  }) {
    final last = Map<int, int>.from(current.lastAccountIdByServer);
    if (removedAccountId != null && last[removedServerId] == removedAccountId) {
      last.remove(removedServerId);
    }
    last.removeWhere((serverId, accountId) {
      final account = accounts[accountId];
      return account == null ||
          account.serverInstanceId != serverId ||
          !servers.containsKey(serverId);
    });

    // Point the server's last selection to its last remaining account if the
    // previous selection was removed.
    if (servers.containsKey(removedServerId)) {
      final sameServer =
          accounts.values
              .where((account) => account.serverInstanceId == removedServerId)
              .toList()
            ..sort((a, b) => a.id.compareTo(b.id));
      if (sameServer.isEmpty) {
        last.remove(removedServerId);
      } else if (!last.containsKey(removedServerId)) {
        last[removedServerId] = sameServer.last.id;
      }
    }

    var selected = current.selectedAccountId;
    if (selected != null && !accounts.containsKey(selected)) {
      AccountRecord? fallback;
      if (servers.containsKey(removedServerId)) {
        final preferredId = last[removedServerId];
        fallback = preferredId == null ? null : accounts[preferredId];
        if (fallback == null) {
          final sameServer =
              accounts.values
                  .where(
                    (account) => account.serverInstanceId == removedServerId,
                  )
                  .toList()
                ..sort((a, b) => a.id.compareTo(b.id));
          if (sameServer.isNotEmpty) fallback = sameServer.last;
        }
      }
      if (fallback == null && accounts.isNotEmpty) {
        final preferred = last.values
            .map((id) => accounts[id])
            .whereType<AccountRecord>()
            .toList();
        if (preferred.isNotEmpty) {
          preferred.sort((a, b) => a.id.compareTo(b.id));
          fallback = preferred.last;
        } else {
          final remaining = accounts.values.toList()
            ..sort((a, b) => a.id.compareTo(b.id));
          fallback = remaining.last;
        }
      }
      selected = fallback?.id;
      if (fallback != null) {
        last[fallback.serverInstanceId] = fallback.id;
      }
    }

    return current.copyWith(
      servers: servers,
      accounts: accounts,
      selectedAccountId: selected,
      lastAccountIdByServer: last,
    );
  }

  bool _matchesUrl(String stored, String normalized) {
    try {
      return normalizeServerUrl(stored) == normalized;
    } catch (_) {
      return stored == normalized;
    }
  }

  String? _normalizeName(String? name) {
    final trimmed = name?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}

/// The currently selected account, if any.
@Riverpod(keepAlive: true)
AccountRecord? activeAccount(Ref ref) {
  final state = ref.watch(serverRegistryProvider).value;
  return state?.accountById(state.selectedAccountId);
}

/// The server owning the active account, if any.
@Riverpod(keepAlive: true)
ServerRecord? activeServer(Ref ref) {
  final state = ref.watch(serverRegistryProvider).value;
  return state?.serverOfAccount(state.accountById(state.selectedAccountId));
}

/// The local id of the active server, if an account is selected.
@Riverpod(keepAlive: true)
int? activeServerInstanceId(Ref ref) =>
    ref.watch(activeAccountProvider)?.serverInstanceId;

/// The local id of the active account, if any.
@Riverpod(keepAlive: true)
int? activeLocalUserId(Ref ref) => ref.watch(activeAccountProvider)?.id;

/// The remote Kavita user id of the active account.
@Riverpod(keepAlive: true)
int? activeRemoteUserId(Ref ref) =>
    ref.watch(activeAccountProvider)?.remoteUserId;

/// The active server URL, API key and transport settings.
@Riverpod(keepAlive: true)
CredentialModel? activeCredential(Ref ref) {
  final account = ref.watch(activeAccountProvider);
  final server = ref.watch(activeServerProvider);
  if (account == null || server == null) return null;

  return CredentialModel(
    url: server.url,
    apiKey: account.apiKey,
    customHeaders: server.customHeaders,
    ignoreCertificateValidation: server.ignoreCertificateValidation,
  );
}

/// The active account's API key.
@Riverpod(keepAlive: true)
String? apiKey(Ref ref) => ref.watch(activeAccountProvider)?.apiKey;
