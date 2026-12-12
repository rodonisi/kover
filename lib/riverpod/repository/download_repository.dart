import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide CancellationException;
import 'package:flutter/painting.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/enums/format.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/settings/credentials.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/riverpod/repository/font_repository.dart';
import 'package:kover/sync/book_sync_operations.dart';
import 'package:kover/sync/chapter_sync_operations.dart';
import 'package:kover/sync/series_sync_operations.dart';
import 'package:kover/sync/volume_sync_operations.dart';
import 'package:kover/utils/cancellation_token.dart';
import 'package:kover/utils/extensions/iterable.dart';
import 'package:kover/utils/logging.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'download_repository.g.dart';

/// Deadline for a single network request or inter-chunk gap during a download.
///
/// Every request or stream awaited here must be bounded so a stalled transfer
/// cannot keep a cancelled download pending indefinitely.
const _requestTimeout = Duration(minutes: 1);

@Riverpod(keepAlive: true)
DownloadRepository downloadRepository(Ref ref) {
  final db = ref.watch(databaseProvider);
  final storage = ref.watch(storageAdapterProvider);
  final client = ref.watch(restClientProvider);
  final fontsRepository = ref.watch(fontRepositoryProvider);
  final apiKey = ref.watch(apiKeyProvider);

  final repo = DownloadRepository(
    db: db,
    storage: storage,
    fontsRepository: fontsRepository,
    bookClient: BookSyncOperations(client: client, apiKey: apiKey!),
    chapterClient: ChapterSyncOperations(client: client),
    volumeClient: VolumeSyncOperations(client: client),
    seriesClient: SeriesSyncOperations(client: client),
  );
  final deletedSub = repo.onDeleted.listen(
    (_) => PaintingBinding.instance.imageCache.clear(),
  );
  ref.onDispose(() {
    unawaited(deletedSub.cancel());
    repo.dispose();
  });
  return repo;
}

class DownloadRepository({
  required final AppDatabase _db,
  required final StorageAdapter _storage,
  required final FontRepository _fontsRepository,
  required final BookSyncOperations _bookClient,
  required final ChapterSyncOperations _chapterClient,
  required final VolumeSyncOperations _volumeClient,
  required final SeriesSyncOperations _seriesClient,
}) {
  final _deletedController = StreamController<void>.broadcast(sync: true);

  /// Fires after local chapter, volume, or series download files are deleted.
  Stream<void> get onDeleted => _deletedController.stream;

  void dispose() => unawaited(_deletedController.close());

  /// Whether every page of [chapterId] is persisted locally.
  Future<bool> isChapterDownloaded({required int chapterId}) {
    return _db.downloadDao
        .isChapterDownloaded(chapterId: chapterId)
        .getSingle();
  }

  /// Reactive stream of the full-download flag.
  Stream<bool> watchIsChapterDownloaded({required int chapterId}) {
    return _db.downloadDao
        .isChapterDownloaded(chapterId: chapterId)
        .watchSingle();
  }

  /// Emits the number of pages currently stored for [chapterId].
  Stream<double> watchDownloadProgress({required int chapterId}) {
    return _db.downloadDao.dowloadPercent(chapterId: chapterId).watchSingle();
  }

  /// Downloads every page of [chapterId] to storage and records their paths in
  /// the database.
  ///
  /// Chapter metadata is fetched directly from the server instead of the local
  /// DB, so a download can run before (or during) a sync without depending on
  /// chapter metadata having been synced yet.
  Future<void> downloadChapter({
    required int chapterId,
    CancellationToken? cancellationToken,
  }) async {
    cancellationToken?.throwIfCancelled();
    final chapter = await _chapterClient
        .getChapter(chapterId)
        .timeout(_requestTimeout);
    cancellationToken?.throwIfCancelled();
    final volumeId = chapter?.volumeId;
    if (chapter == null || volumeId == null) {
      throw Exception('Chapter $chapterId not found on server');
    }

    final format = chapter.format != null
        ? Format.fromDtoFormat(chapter.format!)
        : Format.unknown;

    if (format == Format.unknown) {
      throw Exception('Chapter $chapterId has an unsupported format');
    }

    if (chapter.pages == null || chapter.pages! <= 0) {
      throw Exception('Chapter $chapterId has no pages to download');
    }

    final totalPages = switch (format) {
      .pdf => 1,
      _ => chapter.pages!,
    };

    final existing = await _verifiedPages(chapterId, totalPages);
    cancellationToken?.throwIfCancelled();
    if (existing.isEmpty) {
      await _storage.deletePrefix(StorageAdapter.chapterDir(chapterId));
    }

    final missing = [
      for (var page = 0; page < totalPages; page++)
        if (!existing.contains(page)) page,
    ];

    for (final chunk in missing.chunked(2)) {
      cancellationToken?.throwIfCancelled();
      await Future.wait(
        chunk.map(
          (page) => _downloadPage(
            chapterId: chapterId,
            page: page,
            format: format,
            cancellationToken: cancellationToken,
          ),
        ),
      );
    }

    cancellationToken?.throwIfCancelled();
    final verified = await _verifiedPages(chapterId, totalPages);
    if (verified.length < totalPages) {
      throw StateError(
        'Incomplete download for chapter $chapterId (${verified.length}/$totalPages)',
      );
    }

    cancellationToken?.throwIfCancelled();
    final volume = await _volumeClient
        .getVolume(volumeId)
        .timeout(_requestTimeout);
    await downloadMissingCovers(
      chapterId: chapterId,
      volumeId: volumeId,
      seriesId: volume?.seriesId,
      cancellationToken: cancellationToken,
    );
  }

  Future<void> _downloadPage({
    required int chapterId,
    required int page,
    required Format format,
    CancellationToken? cancellationToken,
  }) async {
    cancellationToken?.throwIfCancelled();
    final path = StorageAdapter.chapterPageKey(chapterId, page);
    switch (format) {
      case .epub:
        await _downloadEpubPage(
          chapterId: chapterId,
          page: page,
          path: path,
          cancellationToken: cancellationToken,
        );
      case .archive || .image || .pdf:
        final stream = switch (format) {
          .pdf => _bookClient.streamPdf(
            chapterId: chapterId,
            cancellationToken: cancellationToken,
          ),
          _ => _bookClient.streamImagePage(
            chapterId: chapterId,
            page: page,
            cancellationToken: cancellationToken,
          ),
        };
        await _storage.writeStream(path, _withChunkTimeout(stream));
      case .unknown:
        throw Exception('unsupported format');
    }
    cancellationToken?.throwIfCancelled();
    await _db.downloadDao.insertPage(
      DownloadedPagesCompanion.insert(
        chapterId: chapterId,
        page: page,
        path: path,
        lastSync: Value(DateTime.timestamp()),
      ),
    );
    cancellationToken?.throwIfCancelled();
  }

  Future<Set<int>> _verifiedPages(int chapterId, int totalPages) async {
    final pages = await _db.downloadDao.downloadedPageNumbers(
      chapterId: chapterId,
    );
    return {
      for (final page in pages)
        if (page >= 0 &&
            page < totalPages &&
            await _storage.exists(
              StorageAdapter.chapterPageKey(chapterId, page),
            ))
          page,
    };
  }

  Future<void> _downloadEpubPage({
    required int chapterId,
    required int page,
    required String path,
    CancellationToken? cancellationToken,
  }) async {
    final content = await _bookClient.getPageContent(
      chapterId: chapterId,
      page: page,
      cancellationToken: cancellationToken,
      failOnResourceError: true,
    );
    for (final entry in content.resources.entries) {
      cancellationToken?.throwIfCancelled();
      final resourcePath = StorageAdapter.chapterResourceKey(
        chapterId,
        sha256.convert(utf8.encode(entry.key)).toString(),
      );
      if (await _storage.exists(resourcePath)) continue;
      await _storage.writeBytes(resourcePath, entry.value.bytes);
    }
    await _fontsRepository.saveFonts(
      chapterId: chapterId,
      fonts: content.fonts,
      cancellationToken: cancellationToken,
    );
    cancellationToken?.throwIfCancelled();
    await _storage.writeBytes(path, utf8.encode(content.root.outerHtml));
  }

  Future<void> downloadMissingCovers({
    required int chapterId,
    required int volumeId,
    int? seriesId,
    CancellationToken? cancellationToken,
  }) async {
    await _downloadCoverIfMissing(
      type: .chapters,
      id: chapterId,
      query: _db.chaptersDao.chapterCover(chapterId: chapterId),
      fetch: () => _chapterClient.getChapterCover(chapterId),
      upsert: (path, lastModified) => _db.chaptersDao.upsertChapterCover(
        ChapterCoversCompanion.insert(
          chapterId: Value(chapterId),
          path: path,
          lastModified: lastModified,
        ),
      ),
      cancellationToken: cancellationToken,
    );

    await _downloadCoverIfMissing(
      type: .volumes,
      id: volumeId,
      query: _db.volumesDao.volumeCover(volumeId: volumeId),
      fetch: () => _volumeClient.getVolumeCover(volumeId),
      upsert: (path, lastModified) => _db.volumesDao.upsertVolumeCover(
        VolumeCoversCompanion.insert(
          volumeId: Value(volumeId),
          path: path,
          lastModified: lastModified,
        ),
      ),
      cancellationToken: cancellationToken,
    );

    if (seriesId == null) return;

    await _downloadCoverIfMissing(
      type: .series,
      id: seriesId,
      query: _db.seriesDao.seriesCover(seriesId: seriesId),
      fetch: () => _seriesClient.getSeriesCover(seriesId),
      upsert: (path, lastModified) => _db.seriesDao.upsertSeriesCover(
        SeriesCoversCompanion.insert(
          seriesId: Value(seriesId),
          path: path,
          lastModified: lastModified,
        ),
      ),
      cancellationToken: cancellationToken,
    );
  }

  Future<void> _downloadCoverIfMissing({
    required CoverType type,
    required int id,
    required SingleOrNullSelectable<Object?> query,
    required Future<Uint8List?> Function() fetch,
    required Future<void> Function(String path, DateTime lastModified) upsert,
    CancellationToken? cancellationToken,
  }) async {
    cancellationToken?.throwIfCancelled();
    final path = StorageAdapter.coverKey(type, id);
    try {
      if (await query.getSingleOrNull() == null ||
          !await _storage.exists(path)) {
        final remoteCover = await fetch().timeout(_requestTimeout);
        cancellationToken?.throwIfCancelled();
        if (remoteCover != null) {
          await _storage.writeBytes(path, remoteCover);
          cancellationToken?.throwIfCancelled();
          await upsert(path, DateTime.timestamp());
        }
      }
    } on CancellationException {
      rethrow;
    } catch (e, stacktrace) {
      cancellationToken?.throwIfCancelled();
      final (message, key) = switch (type) {
        .chapters => ('failed to fetch cover for chapter', 'chapter_id'),
        .volumes => ('failed to fetch cover for volume', 'volume_id'),
        _ => ('failed to fetch cover for series', 'series_id'),
      };
      log.error(
        message,
        error: e,
        stacktrace: stacktrace,
        attributes: {key: id},
      );
    }
  }

  /// Removes all locally stored pages for [chapterId].
  Future<void> deleteChapter({required int chapterId}) async {
    await _db.downloadDao.deleteChapter(chapterId: chapterId);
    await _storage.deletePrefix(StorageAdapter.chapterDir(chapterId));
    if (!_deletedController.isClosed) _deletedController.add(null);
    log.info(
      'deleted local pages for chapter',
      attributes: {'chapter_id': chapterId},
    );
  }

  /// Emits the download progress as a percentage for all chapters belonging to
  /// [volumeId].
  Stream<double> watchVolumeDownloadProgress({
    required int volumeId,
  }) {
    return _db.downloadDao.watchDownloadedProgressByVolume(
      volumeId: volumeId,
    );
  }

  /// Cancels and deletes all downloaded pages for the chapters in [volumeId].
  Future<void> deleteVolume(int volumeId) async {
    final chapterIds = await _db.downloadDao.deleteVolume(volumeId: volumeId);
    for (final id in chapterIds) {
      await _storage.deletePrefix(StorageAdapter.chapterDir(id));
    }
    if (!_deletedController.isClosed) _deletedController.add(null);
  }

  /// Emits the download progress as a percentage for all chapters belonging to [seriesId].
  Stream<double> watchSeriesDownloadProgress({
    required int seriesId,
  }) {
    return _db.downloadDao.watchDownloadedProgressBySeries(seriesId: seriesId);
  }

  /// Cancels and deletes all downloaded pages for every chapter in [seriesId].
  Future<void> deleteSeries({required int seriesId}) async {
    final chapterIds = await _db.downloadDao.deleteSeries(seriesId: seriesId);
    for (final id in chapterIds) {
      await _storage.deletePrefix(StorageAdapter.chapterDir(id));
    }
    if (!_deletedController.isClosed) _deletedController.add(null);
  }

  static Stream<List<int>> _withChunkTimeout(Stream<List<int>> source) {
    // Keep cancelOnError completion inside the caller's zone (fakeAsync) when
    // source.cancel() returns dart:async's root-zoned Future._nullFuture.
    StreamSubscription<List<int>>? sub;
    late final StreamController<List<int>> controller;
    void fail(Object error, [StackTrace? stackTrace]) {
      sub?.cancel().ignore();
      if (!controller.isClosed) {
        controller.addError(error, stackTrace);
        unawaited(controller.close());
      }
    }

    controller = StreamController<List<int>>(
      onListen: () => sub = source
          .timeout(
            _requestTimeout,
            onTimeout: (sink) {
              sink.addError(
                TimeoutException(
                  'Timed out streaming chapter',
                  _requestTimeout,
                ),
              );
              sink.close();
            },
          )
          .listen(
            controller.add,
            onError: fail,
            onDone: () {
              if (!controller.isClosed) unawaited(controller.close());
            },
          ),
      onPause: () => sub?.pause(),
      onResume: () => sub?.resume(),
      onCancel: () => sub?.cancel().ignore(),
    );
    return controller.stream;
  }
}
