import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/server_registry.dart';
import 'package:kover/riverpod/managers/active_work_coordinator.dart';
import 'package:kover/riverpod/managers/download_manager/download_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/riverpod/repository/database_provider.dart';
import 'package:kover/riverpod/repository/download_repository.dart';
import 'package:kover/utils/logging.dart';
import 'package:kover/utils/safe_platform.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

export 'package:kover/riverpod/repository/database_provider.dart';

part 'database.freezed.dart';
part 'database.g.dart';

/// Reports the shared SQLite database file size plus the active server's
/// namespaced storage size.
///
/// The single database file contains all servers, so its size is reported in
/// full; storage files are scoped to the active server namespace.
@riverpod
Future<int?> databaseSize(Ref ref) async {
  ref.listen(clearOperationProvider, (_, _) => ref.invalidateSelf());
  ref.listen(syncManagerProvider, (_, _) => ref.invalidateSelf());
  ref.listen(downloadManagerProvider, (_, _) => ref.invalidateSelf());

  if (SafePlatform.isWeb) {
    return null;
  }

  final serverInstanceId = ref.watch(activeServerInstanceIdProvider);
  final credential = ref.watch(activeCredentialProvider);
  if (credential != null &&
      credential.apiKey.isNotEmpty &&
      credential.url.isNotEmpty &&
      Uri.tryParse(credential.url) != null &&
      serverInstanceId != null) {
    final deletedSub = ref.watch(downloadRepositoryProvider).onDeleted.listen((
      _,
    ) {
      if (ref.mounted) ref.invalidateSelf();
    });
    ref.onDispose(deletedSub.cancel);
  }
  final storage = serverInstanceId == null
      ? null
      : ref.watch(storageAdapterProvider);

  final applicationSubbportDir = await getApplicationSupportDirectory();
  final dbPath = p.join(
    applicationSubbportDir.path,
    '${AppDatabase.dbName}.sqlite',
  );
  var dbBytes = 0;
  for (final suffix in const ['', '-wal', '-shm']) {
    try {
      dbBytes += await File('$dbPath$suffix').length();
    } on PathNotFoundException {
      // Sidecar files only exist while WAL mode is active.
    }
  }
  final storageBytes = storage == null ? 0 : await storage.totalSizeBytes();
  return dbBytes + storageBytes;
}

@riverpod
class ClearDatabase extends _$ClearDatabase {
  @override
  Future<ClearOperationStatus> build() async {
    final state = await ref.watch(clearOperationProvider.future);

    if (state.type == .clearDatabase) {
      return state.status;
    }

    if (state.status != .idle && state.status != .error) {
      return .busy;
    }

    return .idle;
  }

  /// Clears active server rows/files and resets queues for all accounts on
  /// the captured server. Other servers' data, queues and device settings stay.
  Future<void> clearDatabase() async {
    final serverInstanceId = ref.read(activeServerInstanceIdProvider);
    if (serverInstanceId == null) return;
    final downloadManager = ref.read(downloadManagerProvider.notifier);
    final db = ref.read(databaseProvider);
    final storage = ref.read(storageAdapterProvider);
    final coordinator = ref.read(activeWorkCoordinatorProvider);
    final accountIds = await _serverAccountIds(ref, db, serverInstanceId);
    var shouldResume = false;
    try {
      await ref
          .read(clearOperationProvider.notifier)
          .performOperation(
            type: .clearDatabase,
            operation: () async {
              shouldResume = true;
              await coordinator.quiesce(
                serverInstanceId: serverInstanceId,
                accountIds: accountIds,
              );
              await downloadManager.clearQueuesForAccounts(accountIds);
              PaintingBinding.instance.imageCache.clear();
              await db.clearDb(serverInstanceId: serverInstanceId);
              await storage.clear();
            },
          );
    } finally {
      if (shouldResume) {
        await coordinator.resume(
          serverInstanceId: serverInstanceId,
          accountIds: accountIds,
        );
      }
    }
  }
}

@riverpod
class ClearDownloads extends _$ClearDownloads {
  @override
  Future<ClearOperationStatus> build() async {
    final state = await ref.watch(clearOperationProvider.future);

    if (state.type == .clearDownloads) {
      return state.status;
    }

    if (state.status != .idle && state.status != .error) {
      return .busy;
    }

    return .idle;
  }

  /// Clears downloaded files for the captured server and resets queues for all
  /// accounts on that server. Covers, fonts and other servers stay untouched.
  Future<void> clearDownloads() async {
    final serverInstanceId = ref.read(activeServerInstanceIdProvider);
    if (serverInstanceId == null) return;
    final downloadManager = ref.read(downloadManagerProvider.notifier);
    final db = ref.read(databaseProvider);
    final storage = ref.read(storageAdapterProvider);
    final coordinator = ref.read(activeWorkCoordinatorProvider);
    final accountIds = await _serverAccountIds(ref, db, serverInstanceId);
    var shouldResume = false;
    try {
      await ref
          .read(clearOperationProvider.notifier)
          .performOperation(
            type: .clearDownloads,
            operation: () async {
              shouldResume = true;
              await coordinator.quiesce(
                serverInstanceId: serverInstanceId,
                accountIds: accountIds,
              );
              await downloadManager.clearQueuesForAccounts(accountIds);
              PaintingBinding.instance.imageCache.clear();
              await db.clearDownloads(serverInstanceId: serverInstanceId);
              await storage.deletePrefix(StorageAdapter.chaptersDir);
            },
          );
    } finally {
      if (shouldResume) {
        await coordinator.resume(
          serverInstanceId: serverInstanceId,
          accountIds: accountIds,
        );
      }
    }
  }
}

@riverpod
class ClearCovers extends _$ClearCovers {
  @override
  Future<ClearOperationStatus> build() async {
    final state = await ref.watch(clearOperationProvider.future);

    if (state.type == .clearCovers) {
      return state.status;
    }

    if (state.status != .idle && state.status != .error) {
      return .busy;
    }

    return .idle;
  }

  /// Clears covers for the captured server. Download queues are preserved.
  Future<void> clearCovers() async {
    final serverInstanceId = ref.read(activeServerInstanceIdProvider);
    if (serverInstanceId == null) return;
    final db = ref.read(databaseProvider);
    final storage = ref.read(storageAdapterProvider);
    final coordinator = ref.read(activeWorkCoordinatorProvider);
    final accountIds = await _serverAccountIds(ref, db, serverInstanceId);
    var shouldResume = false;
    try {
      await ref
          .read(clearOperationProvider.notifier)
          .performOperation(
            type: .clearCovers,
            operation: () async {
              shouldResume = true;
              await coordinator.quiesce(
                serverInstanceId: serverInstanceId,
                accountIds: accountIds,
              );
              PaintingBinding.instance.imageCache.clear();
              await db.clearCovers(serverInstanceId: serverInstanceId);
              await storage.deletePrefix(StorageAdapter.coversDir);
            },
          );
    } finally {
      if (shouldResume) {
        await coordinator.resume(
          serverInstanceId: serverInstanceId,
          accountIds: accountIds,
        );
      }
    }
  }
}

/// Reads the registry only when it is already initialized, without triggering
/// a load during data clearing. Async load failures are logged and skipped.
ServerRegistryState? _readInitializedRegistry(Ref ref) {
  // `exists` checks initialization without creating/mounting the provider.
  if (!ref.read(serverRegistryProvider.exists)) return null;
  final registry = ref.read(serverRegistryProvider);
  if (registry.isLoading) return null;
  if (registry.hasError) {
    log.warning(
      'could not read server registry during data clear',
      attributes: {'error': registry.error},
    );
    return null;
  }
  return registry.value;
}

Future<Set<int>> _serverAccountIds(
  Ref ref,
  AppDatabase db,
  int serverInstanceId,
) async {
  final users = await db.usersDao.getUsers();
  final ids = <int>{
    for (final user in users)
      if (user.serverInstanceId == serverInstanceId) user.id,
  };
  final registry = _readInitializedRegistry(ref);
  if (registry != null) {
    ids.addAll(
      registry.accountsForServer(serverInstanceId).map((account) => account.id),
    );
  }
  return ids;
}

@riverpod
class ReclaimSpace extends _$ReclaimSpace {
  @override
  Future<ClearOperationStatus> build() async {
    final state = await ref.watch(clearOperationProvider.future);

    if (state.type == .reclaimSpace) {
      return state.status;
    }

    if (state.status != .idle && state.status != .error) {
      return .busy;
    }

    return .idle;
  }

  Future<void> reclaimSpace() async {
    await ref
        .read(clearOperationProvider.notifier)
        .performOperation(
          type: .reclaimSpace,
        );
  }
}

enum ClearOperationStatus {
  idle,
  busy,
  inProgress,
  reclaimingSpace,
  error,
}

enum ClearOperationType {
  none,
  clearDatabase,
  clearDownloads,
  clearCovers,
  reclaimSpace,
}

@freezed
sealed class ClearOperationState with _$ClearOperationState {
  const factory ClearOperationState({
    @Default(ClearOperationStatus.idle) ClearOperationStatus status,
    @Default(ClearOperationType.none) ClearOperationType type,
  }) = _ClearOperationState;
}

@riverpod
class ClearOperation extends _$ClearOperation {
  @override
  Future<ClearOperationState> build() async {
    final syncing = ref.watch(
      syncManagerProvider.select((sync) => sync is SyncingState),
    );
    final downloading = ref.watch(
      downloadManagerProvider.select(
        (down) => down.hasValue && down.value!.downloadQueue.isNotEmpty,
      ),
    );

    return ClearOperationState(
      status: syncing || downloading ? .busy : .idle,
    );
  }

  Future<bool> performOperation({
    required ClearOperationType type,
    Future<void> Function()? operation,
  }) async {
    final current = await future;
    if (current.status != .idle && current.status != .error) return false;

    final newState = ClearOperationState(
      status: .inProgress,
      type: type,
    );

    try {
      if (operation != null) {
        state = AsyncData(newState);
        await operation();
      }
      state = AsyncData(newState.copyWith(status: .reclaimingSpace));
      if (!ref.mounted) return true;
      await ref.read(databaseProvider).vacuum();
      state = const AsyncData(ClearOperationState());
    } catch (error, stacktrace) {
      log.error(
        'clear operation failed',
        error: error,
        stacktrace: stacktrace,
        attributes: {'type': type.name},
      );
      state = AsyncData(newState.copyWith(status: .error));
    }
    return true;
  }
}
