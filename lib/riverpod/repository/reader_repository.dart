import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/chapter_model.dart';
import 'package:kover/models/progress_model.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/sync/reader_sync_operations.dart';
import 'package:kover/utils/chunked_fetch.dart';
import 'package:kover/utils/logging.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:rxdart/rxdart.dart';

part 'reader_repository.g.dart';

@Riverpod(keepAlive: true)
ReaderRepository readerRepository(Ref ref) {
  final db = ref.watch(databaseProvider);
  final restClient = ref.watch(restClientProvider);
  final serverInstanceId = ref.watch(activeServerInstanceIdProvider);
  final userId = ref.watch(activeLocalUserIdProvider);
  if (serverInstanceId == null || userId == null) {
    throw NoCredentialsException();
  }
  final readerClient = ReaderSyncOperations(
    client: restClient,
    serverInstanceId: serverInstanceId,
    userId: userId,
  );
  return ReaderRepository(
    db: db,
    readerClient: readerClient,
    serverInstanceId: serverInstanceId,
    userId: userId,
  );
}

class ReaderRepository({
  required final AppDatabase _db,
  required final ReaderSyncOperations _readerClient,
  required final int _serverInstanceId,
  required final int _userId,
}) {
  /// Get continue point for [seriesId]
  Future<ChapterModel> getContinuePoint({required int seriesId}) async {
    final chapter = await _db.readerDao
        .continuePoint(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          seriesId: seriesId,
        )
        .getSingle();
    return ChapterModel.fromDatabaseModel(chapter);
  }

  /// Watch continue point for [seriesId]
  Stream<ChapterModel> watchContinuePoint({required int seriesId}) {
    return _db.readerDao
        .continuePoint(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          seriesId: seriesId,
        )
        .watchSingleOrNull()
        .whereNotNull()
        .map(ChapterModel.fromDatabaseModel);
  }

  /// Watch reading progress percent for continue points of [seriesId]
  Stream<double> watchContinuePointProgress({required int seriesId}) {
    return _db.readerDao.watchContinuePointProgress(
      serverInstanceId: _serverInstanceId,
      userId: _userId,
      seriesId: seriesId,
    );
  }

  /// Watch continue point for [volumeId]
  Stream<ChapterModel> watchVolumeContinuePoint({required int volumeId}) {
    return _db.readerDao
        .watchVolumeContinuePoint(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          volumeId: volumeId,
        )
        .map(ChapterModel.fromDatabaseModel);
  }

  /// Watch continue point for [readingListId]
  Stream<ChapterModel> watchReadingListContinuePoint({
    required int readingListId,
  }) {
    return _db.readerDao
        .watchReadingListContinuePoint(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          readingListId: readingListId,
        )
        .map(ChapterModel.fromDatabaseModel);
  }

  /// Watch reading progress percent for continue points of [readingListId]
  Stream<double> watchReadingListContinuePointProgress({
    required int readingListId,
  }) {
    return _db.readerDao.watchReadingListContinuePointProgress(
      serverInstanceId: _serverInstanceId,
      userId: _userId,
      readingListId: readingListId,
    );
  }

  /// Get reading progress for [chapterId]
  Future<ProgressModel?> getProgress(int chapterId) async {
    final progress = await _db.readerDao.getProgress(
      chapterId,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );

    if (progress == null) {
      return null;
    }

    return ProgressModel.fromDatabaseModel(progress);
  }

  /// Watch expected previous chapter
  Stream<ChapterModel?> watchPrevChapter({
    required int seriesId,
    required int chapterId,
    int? readingListId,
  }) {
    return _db.readerDao
        .watchPrevChapter(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          seriesId: seriesId,
          chapterId: chapterId,
          readingListId: readingListId,
        )
        .map((c) => c != null ? ChapterModel.fromDatabaseModel(c) : null);
  }

  /// Watch expected next chapter
  Stream<ChapterModel?> watchNextChapter({
    required int seriesId,
    required int chapterId,
    int? readingListId,
  }) {
    return _db.readerDao
        .watchNextChapter(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          seriesId: seriesId,
          chapterId: chapterId,
          readingListId: readingListId,
        )
        .map((c) => c != null ? ChapterModel.fromDatabaseModel(c) : null);
  }

  /// Save local progress reading progress, setting the entry as dirty.
  /// Also tries to push the change to the server.
  Future<void> saveProgress(ProgressModel progress) async {
    final prog = await _db.readerDao.upsertProgress(
      ReadingProgressCompanion(
        serverInstanceId: Value(_serverInstanceId),
        userId: Value(_userId),
        chapterId: Value(progress.chapterId),
        volumeId: Value(progress.volumeId),
        seriesId: Value(progress.seriesId),
        libraryId: Value(progress.libraryId),
        pagesRead: Value(progress.pageNum),
        bookScrollId: Value(progress.bookScrollId),
        lastModified: Value(DateTime.timestamp()),
        dirty: const Value(true),
      ),
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );
    log.debug('upsertProgress');

    unawaited(
      _readerClient.sendProgress(prog).timeout(5.seconds).catchError((error) {
        log.info(
          'could not send progress',
          attributes: {
            'chapter_id': prog.chapterId,
            'volume_id': prog.volumeId,
            'series_id': prog.seriesId,
            'library_id': prog.libraryId,
            'pages_read': prog.pagesRead,
            'book_scroll_id': prog.bookScrollId ?? 'null',
            'last_modified': prog.lastModified.toIso8601String(),
            'dirty': prog.dirty,
            'error': error,
          },
        );
      }),
    );
  }

  /// Refresh complete progress for all series that have newer reading progress
  /// than local
  Future<void> refreshOutdatedProgress() async {
    final outdated = await _db.readerDao.getOutdatedChapterIds(
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );
    await chunkedFetch(
      items: outdated,
      fetchCallback: (id) async => _readerClient.getProgress(id),
      upsertCallback: (batch) async => _db.readerDao.mergeProgressBatch(
        batch,
        serverInstanceId: _serverInstanceId,
        userId: _userId,
      ),
    );
  }

  /// Fetch progress for series if never fetched before.
  Future<void> ensureSeriesProgress({required int seriesId}) async {
    final outdated = await _db.readerDao.getOutdatedChapterIds(
      serverInstanceId: _serverInstanceId,
      userId: _userId,
      seriesId: seriesId,
      onlyMissing: true,
    );
    await chunkedFetch(
      items: outdated,
      fetchCallback: (id) async => _readerClient.getProgress(id),
      upsertCallback: (batch) async => _db.readerDao.mergeProgressBatch(
        batch,
        serverInstanceId: _serverInstanceId,
        userId: _userId,
      ),
    );
  }

  /// Fetch the server progress for [chapterId] and merge it with the local
  /// one. Newer local progress that wasn't sent yet still wins.
  Future<void> refreshChapterProgress({required int chapterId}) async {
    final progress = await _readerClient.getProgress(chapterId);
    await _db.readerDao.mergeProgressBatch(
      [progress],
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );
  }

  /// Synchronize all dirty progress entries by sending them to the backend,
  /// refetching the updated state and finally merging it with the local state.
  Future<void> mergeProgress() async {
    final dirty = await _db.readerDao.getDirtyProgress(
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );
    if (dirty.isEmpty) return;

    log.info(
      'processing progress entries',
      attributes: {'count': dirty.length},
    );

    final remoteProgress = <ReadingProgressCompanion>[];

    await Future.wait(
      dirty.map((d) async {
        remoteProgress.add(await _readerClient.getProgress(d.chapterId));
      }),
    );

    final remaining = await _db.readerDao.mergeProgressBatch(
      remoteProgress,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );

    await Future.wait(
      remaining.map((d) async {
        await _readerClient.sendProgress(d);
      }),
    );
    await _db.readerDao.clearDirtyFlags(
      dirty.map((e) => e.chapterId),
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );
  }

  /// Mark [seriesId] as read. This will set the progress for all chapters
  /// belonging to this series. Also tries to push the change through the
  /// respective API endpoint.
  Future<void> markSeriesRead(int seriesId) async {
    await _db.readerDao.markSeriesRead(
      seriesId,
      isRead: true,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );

    try {
      await _readerClient.markSeriesRead(seriesId);
    } catch (e, stacktrace) {
      log.error(
        'failed to mark series as read',
        error: e,
        stacktrace: stacktrace,
        attributes: {'series_id': seriesId},
      );
    }
  }

  /// Mark [seriesId] as unread. This will set the progress for all chapters
  /// belonging to this series. Also tries to push the change through the
  /// respective API endpoint.
  Future<void> markSeriesUnread(int seriesId) async {
    await _db.readerDao.markSeriesRead(
      seriesId,
      isRead: false,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );

    try {
      await _readerClient.markSeriesUnread(seriesId);
    } catch (e, stacktrace) {
      log.error(
        'failed to mark series as unread',
        error: e,
        stacktrace: stacktrace,
        attributes: {'series_id': seriesId},
      );
    }
  }

  /// Mark [volumeId] as read. This will set the progress for all chapters
  /// belonging to this volume. Also tries push the change through the
  /// respective API endpoint
  Future<void> markVolumeRead(int volumeId) async {
    await _db.readerDao.markVolumeRead(
      volumeId,
      isRead: true,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );

    try {
      final volume = await _db.volumesDao
          .volume(
            volumeId,
            serverInstanceId: _serverInstanceId,
            userId: _userId,
          )
          .getSingleOrNull();
      if (volume == null) return;
      await _readerClient.markVolumeRead(
        seriesId: volume.volume.seriesId,
        volumeId: volumeId,
      );
    } catch (e, stacktrace) {
      log.error(
        'failed to mark volume as read',
        error: e,
        stacktrace: stacktrace,
        attributes: {'volume_id': volumeId},
      );
    }
  }

  /// Mark [volumeId] as unread. This will set the progress for all chapters
  /// belonging to this volume. Also tries to push the change through the
  /// respective API endpoint.
  Future<void> markVolumeUnread(int volumeId) async {
    await _db.readerDao.markVolumeRead(
      volumeId,
      isRead: false,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );

    try {
      final volume = await _db.volumesDao
          .volume(
            volumeId,
            serverInstanceId: _serverInstanceId,
            userId: _userId,
          )
          .getSingleOrNull();
      if (volume == null) return;
      await _readerClient.markVolumeUnread(
        seriesId: volume.volume.seriesId,
        volumeId: volumeId,
      );
    } catch (e, stacktrace) {
      log.error(
        'failed to mark volume as unread',
        error: e,
        stacktrace: stacktrace,
        attributes: {'volume_id': volumeId},
      );
    }
  }

  /// Mark [chapterId] as read.
  Future<void> markChapterRead(int chapterId) async {
    await _db.readerDao.markChapterRead(
      chapterId,
      isRead: true,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );
  }

  /// Mark [chapterId] as unread.
  Future<void> markChapterUnread(int chapterId) async {
    await _db.readerDao.markChapterRead(
      chapterId,
      isRead: false,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );
  }
}
