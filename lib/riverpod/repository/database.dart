import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/riverpod/managers/download_manager/download_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/providers/settings/credentials.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/riverpod/repository/download_repository.dart';
import 'package:kover/utils/safe_platform.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'database.freezed.dart';
part 'database.g.dart';

@Riverpod(keepAlive: true)
AppDatabase database(Ref ref) {
  final db = AppDatabase();
  ref.onDispose(() {
    db.close();
  });
  return db;
}

@riverpod
Future<int?> databaseSize(Ref ref) async {
  ref.listen(clearOperationProvider, (_, _) => ref.invalidateSelf());
  ref.listen(syncManagerProvider, (_, _) => ref.invalidateSelf());
  ref.listen(downloadManagerProvider, (_, _) => ref.invalidateSelf());

  if (SafePlatform.isWeb) {
    return null;
  }

  final storage = ref.watch(storageAdapterProvider);
  final settings = ref.watch(credentialsProvider).value;
  final url = settings?.url;
  if (url != null &&
      settings?.apiKey != null &&
      ref.watch(apiKeyProvider) != null &&
      Uri.tryParse(url) != null) {
    final deletedSub = ref.watch(downloadRepositoryProvider).onDeleted.listen((
      _,
    ) {
      if (ref.mounted) ref.invalidateSelf();
    });
    ref.onDispose(deletedSub.cancel);
  }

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
  return dbBytes + await storage.totalSizeBytes();
}

@riverpod
class ClearDatabase extends _$ClearDatabase {
  @override
  Future<ClearOperationStatus> build() async {
    final state = await ref.watch(clearOperationProvider.future);

    if (state.type == .clearDatabase) {
      return state.status;
    }

    if (state.status != .idle) {
      return .busy;
    }

    return .idle;
  }

  Future<void> clearDatabase() async {
    final downloadManager = ref.read(downloadManagerProvider.notifier);
    final db = ref.read(databaseProvider);
    final storage = ref.read(storageAdapterProvider);
    await ref
        .read(clearOperationProvider.notifier)
        .performOperation(
          type: .clearDatabase,
          operation: () async {
            await downloadManager.cancelAll();
            PaintingBinding.instance.imageCache.clear();
            await db.clearDb();
            await storage.clear();
          },
        );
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

    if (state.status != .idle) {
      return .busy;
    }

    return .idle;
  }

  Future<void> clearDownloads() async {
    final downloadManager = ref.read(downloadManagerProvider.notifier);
    final db = ref.read(databaseProvider);
    final storage = ref.read(storageAdapterProvider);
    await ref
        .read(clearOperationProvider.notifier)
        .performOperation(
          type: .clearDownloads,
          operation: () async {
            await downloadManager.cancelAll();
            PaintingBinding.instance.imageCache.clear();
            await db.clearDownloads();
            await storage.deletePrefix(StorageAdapter.chaptersDir);
          },
        );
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

    if (state.status != .idle) {
      return .busy;
    }

    return .idle;
  }

  Future<void> clearCovers() async {
    final db = ref.read(databaseProvider);
    final storage = ref.read(storageAdapterProvider);
    await ref
        .read(clearOperationProvider.notifier)
        .performOperation(
          type: .clearCovers,
          operation: () async {
            PaintingBinding.instance.imageCache.clear();
            await db.clearCovers();
            await storage.deletePrefix(StorageAdapter.coversDir);
          },
        );
  }
}

@riverpod
class ReclaimSpace extends _$ReclaimSpace {
  @override
  Future<ClearOperationStatus> build() async {
    final state = await ref.watch(clearOperationProvider.future);

    if (state.type == .reclaimSpace) {
      return state.status;
    }

    if (state.status != .idle) {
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

  Future<void> performOperation({
    required ClearOperationType type,
    Future<void> Function()? operation,
  }) async {
    final current = await future;
    if (current.status != .idle) return;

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
      if (!ref.mounted) return;
      await ref.read(databaseProvider).vacuum();
      state = const AsyncData(ClearOperationState());
    } catch (e) {
      state = AsyncData(newState.copyWith(status: .error));
    }
  }
}
