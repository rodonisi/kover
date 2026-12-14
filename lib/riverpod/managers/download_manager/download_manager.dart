import 'dart:async';
import 'dart:math' hide log;

import 'package:async/async.dart';
import 'package:material_ui/material_ui.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:hooks_riverpod/experimental/persist.dart';
import 'package:kover/riverpod/managers/download_manager/download_worker.dart';
import 'package:kover/riverpod/providers/connectivity.dart';
import 'package:kover/riverpod/providers/settings/credentials.dart';
import 'package:kover/riverpod/providers/settings/download_settings.dart';
import 'package:kover/riverpod/repository/download_repository.dart';
import 'package:kover/riverpod/repository/series_repository.dart';
import 'package:kover/riverpod/repository/storage_repository.dart';
import 'package:kover/riverpod/repository/volumes_repository.dart';
import 'package:kover/utils/lifecycle.dart';
import 'package:kover/utils/logging.dart';
import 'package:riverpod_annotation/experimental/json_persist.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'download_manager.freezed.dart';
part 'download_manager.g.dart';

@freezed
sealed class DownloadManagerState with _$DownloadManagerState {
  const DownloadManagerState._();

  const factory DownloadManagerState({@Default({}) Set<int> downloadQueue}) =
      _DownloadManagerState;

  factory DownloadManagerState.fromJson(Map<String, Object?> json) =>
      _$DownloadManagerStateFromJson(json);
}

@Riverpod(keepAlive: true)
Future<DownloadWorker> downloadWorker(Ref ref) async {
  final credentials = await ref.watch(credentialsProvider.future);

  final worker = await DownloadWorker.spawn(
    url: credentials.url!,
    key: credentials.apiKey!,
    customHeaders: credentials.customHeaders,
    ignoreCertificateValidation: credentials.ignoreCertificateValidation,
  );

  ref.onDispose(worker.close);

  return worker;
}

@Riverpod(keepAlive: true)
@JsonPersist()
class DownloadManager extends _$DownloadManager {
  final Map<int, CancelableOperation<void>> _activeTasks = {};
  final Map<int, int> _pendingDeletionIds = {};
  int _nextRequestId = 0;

  @override
  Future<DownloadManagerState> build() async {
    listenSelf((previous, next) {
      unawaited(_processQueue());
    });
    _listenConnectivity();
    _listenAppLifecycle();
    _listenDownloadSettings();

    await persist(ref.watch(storageProvider.future)).future;

    return state.value ?? const DownloadManagerState();
  }

  Future<void> enqueue(int chapterId) async {
    final current = await future;

    state = AsyncData(
      current.copyWith(
        downloadQueue: {...current.downloadQueue, chapterId},
      ),
    );
    log.info(
      'enqueued chapter for download',
      attributes: {
        'chapter_id': chapterId,
      },
    );
  }

  Future<void> enqueueVolume(int volumeId) async {
    final repository = ref.read(volumesRepositoryProvider);
    final ids = await repository.fetchChapterIds(volumeId: volumeId);
    final current = await future;

    state = AsyncData(
      current.copyWith(
        downloadQueue: {...current.downloadQueue, ...ids},
      ),
    );
    log.info(
      'enqueued volume for download',
      attributes: {
        'volume_id': volumeId,
        'chapter_count': ids.length,
      },
    );
  }

  Future<void> enqueueSeries(
    int seriesId, {
    bool unreadOnly = false,
  }) async {
    final repository = ref.read(seriesRepositoryProvider);
    final ids = unreadOnly
        ? await repository.unreadChapterIds(seriesId: seriesId)
        : await repository.fetchChapterIds(seriesId: seriesId);
    final current = await future;

    state = AsyncData(
      current.copyWith(
        downloadQueue: {...current.downloadQueue, ...ids},
      ),
    );
    log.info(
      'enqueued series for download',
      attributes: {
        'series_id': seriesId,
        'chapter_count': ids.length,
        'unread_only': unreadOnly,
      },
    );
  }

  Future<void> cancel(int chapterId) async {
    final current = await future;

    final newQueue = Set<int>.from(current.downloadQueue)..remove(chapterId);
    state = AsyncData(current.copyWith(downloadQueue: newQueue));

    final task = _activeTasks[chapterId];
    await task?.cancel();
    // A retry may register a new task for this chapter while cancel awaits.
    if (task != null && identical(_activeTasks[chapterId], task)) {
      _activeTasks.remove(chapterId);
    }

    log.info(
      'canceled download for chapter',
      attributes: {'chapter_id': chapterId},
    );
  }

  Future<void> cancelAll() async {
    final current = await future;

    // Clear the queue before awaiting cancellation so chapters enqueued while
    // tasks stop survive this call.
    state = AsyncData(current.copyWith(downloadQueue: {}));

    await _clearActiveTasks();

    log.info(
      'canceled all downloads',
      attributes: {'count': current.downloadQueue.length},
    );
  }

  Future<void> deleteChapter(int chapterId) async {
    _beginDeletion([chapterId]);
    try {
      await cancel(chapterId);
      await ref
          .read(downloadRepositoryProvider)
          .deleteChapter(chapterId: chapterId);
      log.info(
        'deleted downloaded chapter',
        attributes: {'chapter_id': chapterId},
      );
    } finally {
      _endDeletion([chapterId]);
      unawaited(_processQueue());
    }
  }

  Future<void> deleteVolume(int volumeId) async {
    final ids = await ref
        .read(volumesRepositoryProvider)
        .getChapterIds(volumeId: volumeId);

    _beginDeletion(ids);
    try {
      await _clearIds(ids);
      await ref.read(downloadRepositoryProvider).deleteVolume(volumeId);
    } finally {
      _endDeletion(ids);
      unawaited(_processQueue());
    }
  }

  Future<void> deleteSeries(int seriesId) async {
    final ids = await ref
        .read(seriesRepositoryProvider)
        .allChapterIds(seriesId: seriesId);

    _beginDeletion(ids);
    try {
      await _clearIds(ids);
      await ref
          .read(downloadRepositoryProvider)
          .deleteSeries(seriesId: seriesId);
    } finally {
      _endDeletion(ids);
      unawaited(_processQueue());
    }
  }

  void _beginDeletion(List<int> chapterIds) {
    for (final chapterId in chapterIds) {
      _pendingDeletionIds.update(
        chapterId,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
  }

  void _endDeletion(List<int> chapterIds) {
    for (final chapterId in chapterIds) {
      final count = _pendingDeletionIds[chapterId];
      if (count == null) continue;
      if (count == 1) {
        _pendingDeletionIds.remove(chapterId);
      } else {
        _pendingDeletionIds[chapterId] = count - 1;
      }
    }
  }

  Future<void> _processQueue() async {
    if (ref.read(hasConnectionProvider).value != true) {
      return;
    }

    final concurrentDownloads = await ref.read(
      downloadSettingsProvider.selectAsync(
        (state) => state.concurrentDownloads,
      ),
    );

    final activeCount = _activeTasks.length;

    final current = await future;

    final toStart = current.downloadQueue
        .where(
          (i) =>
              !_activeTasks.containsKey(i) &&
              !_pendingDeletionIds.containsKey(i),
        )
        .take(max(0, concurrentDownloads - activeCount));

    if (toStart.isEmpty) return;

    final worker = await ref.read(downloadWorkerProvider.future);

    for (final chapterId in toStart) {
      if (_activeTasks.containsKey(chapterId) ||
          _pendingDeletionIds.containsKey(chapterId)) {
        continue;
      }

      log.info(
        'starting download for chapter',
        attributes: {
          'chapter_id': chapterId,
        },
      );

      unawaited(_startDownload(chapterId, worker));
    }
  }

  Future<void> _clearActiveTasks() async {
    for (final entry in _activeTasks.entries.toList()) {
      await entry.value.cancel();
      // A retry may register a new task for this chapter while cancel awaits.
      if (identical(_activeTasks[entry.key], entry.value)) {
        _activeTasks.remove(entry.key);
      }
    }
  }

  Future<void> _startDownload(int chapterId, DownloadWorker worker) async {
    final requestId = _nextRequestId++;

    final download = worker.downloadChapter(
      requestId: requestId,
      chapterId: chapterId,
    );
    final task = CancelableOperation.fromFuture(
      download,
      onCancel: () {
        worker.cancel(requestId);
        return download.onError((_, _) {});
      },
    );

    _activeTasks[chapterId] = task;

    var failed = false;
    try {
      await task.valueOrCancellation();
    } catch (e, stacktrace) {
      failed = true;
      log.error(
        'download failed for chapter',
        error: e,
        stacktrace: stacktrace,
        attributes: {
          'chapter_id': chapterId,
        },
      );
    } finally {
      if (identical(_activeTasks[chapterId], task)) {
        _activeTasks.remove(chapterId);
      }

      if (!task.isCanceled) {
        if (!failed) {
          log.info(
            'download completed for chapter',
            attributes: {
              'chapterId': chapterId,
            },
          );
        }
        final current = await future;
        final newQueue = Set<int>.from(current.downloadQueue)
          ..remove(chapterId);
        state = AsyncData(current.copyWith(downloadQueue: newQueue));
      } else {
        // Cancellation changes no state, so no listener restarts the queue.
        unawaited(_processQueue());
      }
    }
  }

  Future<void> _clearIds(List<int> chapterIds) async {
    final current = await future;
    final newQueue = Set<int>.from(current.downloadQueue)
      ..removeAll(chapterIds);
    state = AsyncData(current.copyWith(downloadQueue: newQueue));

    final active = _activeTasks.entries
        .where((entry) => chapterIds.contains(entry.key))
        .toList();

    for (final entry in active) {
      await entry.value.cancel();
      if (identical(_activeTasks[entry.key], entry.value)) {
        _activeTasks.remove(entry.key);
      }
    }
  }

  void _listenConnectivity() {
    ref.listen(hasConnectionProvider, (prev, next) {
      next.whenData((good) async {
        if (prev != null && good != prev.value) {
          await _clearActiveTasks();
          if (good) await _processQueue();
        }
      });
    });
  }

  void _listenAppLifecycle() async {
    final observer = LifecycleOnResumeObserver(
      onResume: () async {
        await _clearActiveTasks();
        await _processQueue();
      },
    );
    WidgetsBinding.instance.addObserver(observer);
    ref.onDispose(() => WidgetsBinding.instance.removeObserver(observer));
  }

  void _listenDownloadSettings() {
    ref.listen(
      downloadSettingsProvider,
      (prev, next) async {
        next.whenData((next) async {
          if (next.concurrentDownloads != prev?.value?.concurrentDownloads) {
            await _clearActiveTasks();
            await _processQueue();
          }
        });
      },
    );
  }
}
