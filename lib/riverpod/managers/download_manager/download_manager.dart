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

    await _activeTasks[chapterId]?.cancel();
    _activeTasks.remove(chapterId);

    final newQueue = Set<int>.from(current.downloadQueue)..remove(chapterId);
    state = AsyncData(current.copyWith(downloadQueue: newQueue));
    log.info(
      'canceled download for chapter',
      attributes: {'chapter_id': chapterId},
    );
  }

  Future<void> cancelAll() async {
    final current = await future;

    await _clearActiveTasks();

    state = AsyncData(current.copyWith(downloadQueue: {}));
    log.info(
      'canceled all downloads',
      attributes: {'count': current.downloadQueue.length},
    );
  }

  Future<void> deleteChapter(int chapterId) async {
    await cancel(chapterId);
    await ref
        .read(downloadRepositoryProvider)
        .deleteChapter(chapterId: chapterId);
    log.info(
      'deleted downloaded chapter',
      attributes: {'chapter_id': chapterId},
    );
  }

  Future<void> deleteVolume(int volumeId) async {
    final ids = await ref
        .read(volumesRepositoryProvider)
        .getChapterIds(volumeId: volumeId);

    await _clearIds(ids);
    await ref.read(downloadRepositoryProvider).deleteVolume(volumeId);
  }

  Future<void> deleteSeries(int seriesId) async {
    final ids = await ref
        .read(seriesRepositoryProvider)
        .allChapterIds(seriesId: seriesId);

    await _clearIds(ids);
    await ref.read(downloadRepositoryProvider).deleteSeries(seriesId: seriesId);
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
        .where((i) => !_activeTasks.containsKey(i))
        .take(max(0, concurrentDownloads - activeCount));

    if (toStart.isEmpty) return;

    final worker = await ref.read(downloadWorkerProvider.future);

    for (final chapterId in toStart) {
      if (_activeTasks.containsKey(chapterId)) continue;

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
    final tasks = _activeTasks.values.toList();

    // Clear the active tasks map before awaiting cancellation to avoid
    // modifying the map while iterating.
    _activeTasks.clear();

    for (final task in tasks) {
      await task.cancel();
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

    try {
      await task.valueOrCancellation();
    } catch (e, stacktrace) {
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
        log.info(
          'download completed for chapter',
          attributes: {
            'chapterId': chapterId,
          },
        );
        final current = await future;
        final newQueue = Set<int>.from(current.downloadQueue)
          ..remove(chapterId);
        state = AsyncData(current.copyWith(downloadQueue: newQueue));
      }
    }
  }

  Future<void> _clearIds(List<int> chapterIds) async {
    final active = _activeTasks.keys
        .where((k) => chapterIds.contains(k))
        .toList();

    for (final k in active) {
      await _activeTasks[k]!.cancel();
      _activeTasks.remove(k);
    }

    final current = await future;
    final newQueue = Set<int>.from(current.downloadQueue)
      ..removeAll(chapterIds);
    state = AsyncData(current.copyWith(downloadQueue: newQueue));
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
