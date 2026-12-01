import 'dart:async';

import 'package:kover/models/chapter_model.dart';
import 'package:kover/models/progress_model.dart';
import 'package:kover/riverpod/managers/download_manager/download_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/providers/connectivity.dart';
import 'package:kover/riverpod/providers/settings/download_settings.dart';
import 'package:kover/riverpod/repository/download_repository.dart';
import 'package:kover/riverpod/repository/reader_repository.dart';
import 'package:kover/utils/logging.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'reader.g.dart';

/// Whether [chapterId] can be read in the current state.
/// Returns false if there is no connectivity and the chapter is not downloaded.
@riverpod
Stream<bool> canReadChapter(Ref ref, int chapterId) {
  final hasConnection = ref.watch(hasConnectionProvider).value ?? false;
  final repo = ref.watch(downloadRepositoryProvider);
  return repo
      .watchIsChapterDownloaded(chapterId: chapterId)
      .map((isDownloaded) => isDownloaded || hasConnection)
      .distinct();
}

/// Whether the [seriesId] can be read in the current state.
/// Returns false if there is no connectivity and the continue point is
/// not downloaded.
@riverpod
Stream<bool> canReadSeries(Ref ref, int seriesId) {
  final hasConnection = ref.watch(hasConnectionProvider).value ?? false;

  final chapter = ref.watch(continuePointProvider(seriesId: seriesId)).value;

  if (chapter == null) return Stream.value(hasConnection);

  final repo = ref.watch(downloadRepositoryProvider);

  return repo
      .watchIsChapterDownloaded(chapterId: chapter.id)
      .map((isDownloaded) => isDownloaded || hasConnection)
      .distinct();
}

/// Whether the [readingListId] can be read in the current state.
/// Returns false if there is no connectivity and the continue point is
/// not downloaded.
@riverpod
Stream<bool> canReadReadingList(Ref ref, int readingListId) {
  final hasConnection = ref.watch(hasConnectionProvider).value ?? false;

  final chapter = ref
      .watch(
        readingListContinuePointProvider(readingListId: readingListId),
      )
      .value;

  if (chapter == null) return Stream.value(hasConnection);

  final repo = ref.watch(downloadRepositoryProvider);

  return repo
      .watchIsChapterDownloaded(chapterId: chapter.id)
      .map((isDownloaded) => isDownloaded || hasConnection);
}

/// Whether the [volumeId] can be read in the current state.
/// Returns false if there is no connectivity and the continue point is
/// not downloaded.
@riverpod
Stream<bool> canReadVolume(Ref ref, int volumeId) {
  final hasConnection = ref.watch(hasConnectionProvider).value ?? false;

  final chapter = ref
      .watch(volumeContinuePointProvider(volumeId: volumeId))
      .value;

  if (chapter == null) return Stream.value(hasConnection);

  final repo = ref.watch(downloadRepositoryProvider);

  return repo
      .watchIsChapterDownloaded(chapterId: chapter.id)
      .map((isDownloaded) => isDownloaded || hasConnection);
}

/// Watch continue point for [seriesId].
@riverpod
Stream<ChapterModel> continuePoint(
  Ref ref, {
  required int seriesId,
}) {
  final repo = ref.watch(readerRepositoryProvider);
  return repo.watchContinuePoint(seriesId: seriesId);
}

/// Watch the progress of the continue point for the given [seriesId]
@riverpod
Stream<double> continuePointProgress(Ref ref, {required int seriesId}) {
  final repo = ref.watch(readerRepositoryProvider);
  return repo.watchContinuePointProgress(seriesId: seriesId).distinct();
}

/// Watch continue point for the given volume [volumeId]
@riverpod
Stream<ChapterModel> volumeContinuePoint(
  Ref ref, {
  required int volumeId,
}) {
  final repo = ref.watch(readerRepositoryProvider);
  return repo.watchVolumeContinuePoint(volumeId: volumeId);
}

@riverpod
Stream<ChapterModel> readingListContinuePoint(
  Ref ref, {
  required int readingListId,
}) {
  final repo = ref.watch(readerRepositoryProvider);
  return repo.watchReadingListContinuePoint(readingListId: readingListId);
}

@riverpod
Stream<double> readingListContinuePointProgress(
  Ref ref, {
  required int readingListId,
}) {
  final repo = ref.watch(readerRepositoryProvider);
  return repo.watchReadingListContinuePointProgress(
    readingListId: readingListId,
  );
}

@riverpod
Future<ProgressModel?> bookProgress(Ref ref, {required int chapterId}) async {
  final repo = ref.watch(readerRepositoryProvider);
  return await repo.getProgress(chapterId);
}

@riverpod
Stream<ChapterModel?> prevChapter(
  Ref ref, {
  required int seriesId,
  required int chapterId,
  int? readingListId,
}) {
  final repo = ref.watch(readerRepositoryProvider);
  return repo
      .watchPrevChapter(
        seriesId: seriesId,
        chapterId: chapterId,
        readingListId: readingListId,
      )
      .distinct();
}

@riverpod
Stream<ChapterModel?> nextChapter(
  Ref ref, {
  required int seriesId,
  required int chapterId,
  int? readingListId,
}) {
  final repo = ref.watch(readerRepositoryProvider);
  return repo
      .watchNextChapter(
        seriesId: seriesId,
        chapterId: chapterId,
        readingListId: readingListId,
      )
      .distinct();
}

@riverpod
class MarkSeriesRead extends _$MarkSeriesRead {
  @override
  void build({required int seriesId}) {}

  Future<void> markRead() async {
    // Read before any await: the provider can be disposed while it loads.
    final repo = ref.read(readerRepositoryProvider);
    final syncManager = ref.read(syncManagerProvider.notifier);
    final downloadManager = ref.read(downloadManagerProvider.notifier);
    final settings = await ref.read(downloadSettingsProvider.future);

    await repo.markSeriesRead(seriesId);
    syncManager.syncProgress();

    if (settings.removeDownloadedOnRead) {
      unawaited(
        downloadManager.deleteSeries(seriesId).onError((e, stacktrace) {
          log.error(
            'Failed to delete series $seriesId after marking as read',
            error: e,
            stacktrace: stacktrace,
          );
        }),
      );
    }
  }

  Future<void> markUnread() async {
    final repo = ref.read(readerRepositoryProvider);
    final syncManager = ref.read(syncManagerProvider.notifier);

    await repo.markSeriesUnread(seriesId);
    syncManager.syncProgress();
  }
}

@riverpod
class MarkVolumeRead extends _$MarkVolumeRead {
  @override
  void build({required int volumeId}) {}

  Future<void> markRead() async {
    // Read before any await: the provider can be disposed while it loads.
    final repo = ref.read(readerRepositoryProvider);
    final syncManager = ref.read(syncManagerProvider.notifier);
    final downloadManager = ref.read(downloadManagerProvider.notifier);
    final settings = await ref.read(downloadSettingsProvider.future);

    await repo.markVolumeRead(volumeId);
    if (settings.removeDownloadedOnRead) {
      await downloadManager.deleteVolume(volumeId);
    }
    syncManager.syncProgress();
  }

  Future<void> markUnread() async {
    final repo = ref.read(readerRepositoryProvider);
    final syncManager = ref.read(syncManagerProvider.notifier);

    await repo.markVolumeUnread(volumeId);
    syncManager.syncProgress();
  }
}

@riverpod
class MarkChapterRead extends _$MarkChapterRead {
  @override
  void build({required int chapterId}) {}

  Future<void> markRead() async {
    // Read before any await: the provider can be disposed while it loads.
    final repo = ref.read(readerRepositoryProvider);
    final syncManager = ref.read(syncManagerProvider.notifier);
    final downloadManager = ref.read(downloadManagerProvider.notifier);
    final settings = await ref.read(downloadSettingsProvider.future);

    await repo.markChapterRead(chapterId);
    if (settings.removeDownloadedOnRead) {
      await downloadManager.deleteChapter(chapterId);
    }
    syncManager.syncProgress();
  }

  Future<void> markUnread() async {
    final repo = ref.read(readerRepositoryProvider);
    final syncManager = ref.read(syncManagerProvider.notifier);

    await repo.markChapterUnread(chapterId);
    syncManager.syncProgress();
  }
}
