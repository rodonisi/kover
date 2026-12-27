import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/series_metadata_dao.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/encoded_bytes.dart';
import 'package:kover/models/enums/sort_direction.dart';
import 'package:kover/models/image_model.dart';
import 'package:kover/models/series_model.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/models/enums/order_by_option.dart';
import 'package:kover/sync/chapter_sync_operations.dart';
import 'package:kover/sync/series_sync_operations.dart';
import 'package:kover/sync/volume_sync_operations.dart';
import 'package:kover/utils/chunked_fetch.dart';
import 'package:kover/utils/logging.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:rxdart/rxdart.dart';

part 'series_repository.g.dart';

@Riverpod(keepAlive: true)
SeriesRepository seriesRepository(Ref ref) {
  final db = ref.watch(databaseProvider);
  final storage = ref.watch(storageAdapterProvider);
  final restClient = ref.watch(restClientProvider);
  final serverInstanceId = ref.watch(activeServerInstanceIdProvider);
  final userId = ref.watch(activeLocalUserIdProvider);
  if (serverInstanceId == null || userId == null) {
    throw NoCredentialsException();
  }
  final client = SeriesSyncOperations(
    client: restClient,
    serverInstanceId: serverInstanceId,
    userId: userId,
  );
  final volumeClient = VolumeSyncOperations(client: restClient);
  final chapterClient = ChapterSyncOperations(client: restClient);
  return SeriesRepository(
    db: db,
    storage: storage,
    client: client,
    volumeClient: volumeClient,
    chapterClient: chapterClient,
    serverInstanceId: serverInstanceId,
    userId: userId,
  );
}

class const SeriesRepository({
  required final AppDatabase _db,
  required final StorageAdapter _storage,
  required final SeriesSyncOperations _client,
  required final VolumeSyncOperations _volumeClient,
  required final ChapterSyncOperations _chapterClient,
  required final int _serverInstanceId,
  required final int _userId,
}) {
  /// Get series by [seriesId]
  Future<SeriesModel> getSeries({required int seriesId}) async {
    final series = await _db.seriesDao.getSeries(
      seriesId,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );
    return SeriesModel.fromDatabaseModel(series);
  }

  /// Watch series [seriesId]
  Stream<SeriesModel> watchSeries(int seriesId) {
    final seriesStream = _db.seriesDao
        .watchSeries(
          seriesId,
          serverInstanceId: _serverInstanceId,
          userId: _userId,
        )
        .whereNotNull();
    final metadataStream = _db.seriesDao.watchUserSeries(
      seriesId,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );
    return Rx.combineLatest2(
      seriesStream,
      metadataStream,
      (series, metadata) => SeriesModel.fromDatabaseModel(
        series,
        lastSynced: metadata?.lastSynced,
      ),
    );
  }

  /// Search series by [query].
  Future<List<SeriesModel>> searchSeries(String query) async {
    if (query.isEmpty) {
      return [];
    }

    final result = await _db.seriesDao.searchSeries(
      query,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );

    return result.map(SeriesModel.fromDatabaseModel).toList();
  }

  /// Filter series by [query]. Optionally filter by [libraryId]
  Future<List<SeriesModel>> filterSeries(
    String query, {
    int? libraryId,
    int? collectionId,
    UnorderedSortOption orderBy = .name,
    SortDirection direction = .ascending,
    bool hideRead = false,
    bool downloadedOnly = false,
    bool bookmarkedOnly = false,
  }) async {
    if (query.isEmpty) {
      return [];
    }

    final result = await _db.seriesDao.filterSeries(
      query,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
      libraryId: libraryId,
      collectionId: collectionId,
      orderBy: orderBy,
      direction: direction,
      hideRead: hideRead,
      downloadedOnly: downloadedOnly,
      bookmarkedOnly: bookmarkedOnly,
    );

    return result.map(SeriesModel.fromDatabaseModel).toList();
  }

  Future<List<int>> allChapterIds({required int seriesId}) async {
    final chapters = await _db.seriesDao
        .allChapters(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          seriesId: seriesId,
        )
        .get();

    return chapters.map((c) => c.id).toList();
  }

  /// Watch the ids of all chapters belonging to series [seriesId].
  Stream<List<int>> watchChapterIds({required int seriesId}) {
    return _db.seriesDao
        .allChapters(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          seriesId: seriesId,
        )
        .watch()
        .map((chapters) => chapters.map((c) => c.id).toList());
  }

  /// Fetch the ids of all chapters belonging to [seriesId] from the server,
  /// without relying on locally synced metadata.
  Future<List<int>> fetchChapterIds({required int seriesId}) {
    return _client.getSeriesChapterIds(seriesId: seriesId);
  }

  /// Ids of locally known chapters in [seriesId] that are not fully read.
  Future<List<int>> unreadChapterIds({required int seriesId}) {
    return _db.readerDao.unreadChapterIds(
      serverInstanceId: _serverInstanceId,
      userId: _userId,
      seriesId: seriesId,
    );
  }

  Stream<SeriesModel> watchSeriesForChapter(int chapterId) {
    return _db.seriesDao
        .watchSeriesForChapter(
          chapterId,
          serverInstanceId: _serverInstanceId,
          userId: _userId,
        )
        .whereNotNull()
        .map(SeriesModel.fromDatabaseModel);
  }

  /// Watch [SeriesMetadataModel] for series [seriesId]
  Stream<SeriesMetadataModel> watchSeriesMetadata(int seriesId) {
    return _db.seriesMetadataDao
        .watchSeriesMetadata(
          seriesId,
          serverInstanceId: _serverInstanceId,
          userId: _userId,
        )
        .map(SeriesMetadataModel.fromDatabaseModel);
  }

  /// Watch total number of pages read for series [seriesId]
  Stream<int> watchPagesRead({required int seriesId}) {
    return _db.seriesDao
        .watchPagesRead(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          seriesId: seriesId,
        )
        .map((n) => n ?? 0);
  }

  /// Watch series cover for series [seriesId]
  Stream<ImageModel?> watchSeriesCover(int seriesId) {
    return _db.seriesDao
        .seriesCover(
          serverInstanceId: _serverInstanceId,
          seriesId: seriesId,
        )
        .watchSingleOrNull()
        .distinct()
        .asyncMap((
          cover,
        ) async {
          if (cover != null) {
            final bytes = await _storage.readBytes(cover.path);
            if (bytes != null && bytes.isNotEmpty) {
              return ImageModel(data: EncodedBytes(bytes));
            }
          }
          try {
            final remoteCover = await _client.getSeriesCover(seriesId);
            if (remoteCover != null) {
              return ImageModel(data: EncodedBytes(remoteCover));
            }
          } catch (e, stacktrace) {
            log.error(
              'failed to fetch series cover for series',
              error: e,
              stacktrace: stacktrace,
              attributes: {
                'series_id': seriesId,
              },
            );
          }

          return null;
        });
  }

  /// Watch [SeriesDetailModel] for series [seriesId]
  Stream<SeriesDetailModel> watchSeriesDetails(int seriesId) {
    return _db.seriesDao
        .watchSeriesDetail(
          seriesId,
          serverInstanceId: _serverInstanceId,
          userId: _userId,
        )
        .map(SeriesDetailModel.fromDatabaseModel);
  }

  /// Watch the list of all series, optionally filterying by [libraryId]
  Stream<List<SeriesModel>> watchAllSeries({
    int? libraryId,
    int? collectionId,
    UnorderedSortOption orderBy = .name,
    SortDirection direction = .ascending,
    bool hideRead = false,
    bool downloadedOnly = false,
    bool bookmarkedOnly = false,
  }) {
    return _db.seriesDao
        .allSeries(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          libraryId: libraryId,
          collectionId: collectionId,
          orderBy: orderBy,
          direction: direction,
          hideRead: hideRead,
          downloadedOnly: downloadedOnly,
          bookmarkedOnly: bookmarkedOnly,
        )
        .watch()
        .distinct()
        .map(
          (list) => list.map(SeriesModel.fromDatabaseModel).toList(),
        );
  }

  /// Watch series marked as on deck
  Stream<List<SeriesModel>> watchOnDeck({
    String query = '',
    UnorderedSortOption orderBy = .lastRead,
    SortDirection direction = .descending,
    bool downloadedOnly = false,
  }) {
    return _db.seriesDao
        .watchOnDeck(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          query: query,
          orderBy: orderBy,
          direction: direction,
          downloadedOnly: downloadedOnly,
        )
        .map(
          (list) => list.map(SeriesModel.fromDatabaseModel).toList(),
        );
  }

  /// Watch series marked as recently added
  Stream<List<SeriesModel>> watchRecentlyAdded({
    String query = '',
    UnorderedSortOption orderBy = .dateAdded,
    SortDirection direction = .descending,
    bool hideRead = false,
    bool downloadedOnly = false,
  }) {
    return _db.seriesDao
        .watchRecentlyAdded(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          query: query,
          orderBy: orderBy,
          direction: direction,
          hideRead: hideRead,
          downloadedOnly: downloadedOnly,
        )
        .map(
          (list) => list.map(SeriesModel.fromDatabaseModel).toList(),
        );
  }

  /// Watch series marked as recently updated
  Stream<List<SeriesModel>> watchRecentlyUpdated({
    String query = '',
    UnorderedSortOption orderBy = .dateUpdated,
    SortDirection direction = .descending,
    bool hideRead = false,
    bool downloadedOnly = false,
  }) {
    return _db.seriesDao
        .watchRecentlyUpdated(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          query: query,
          orderBy: orderBy,
          direction: direction,
          hideRead: hideRead,
          downloadedOnly: downloadedOnly,
        )
        .map(
          (list) => list.map(SeriesModel.fromDatabaseModel).toList(),
        );
  }

  /// Refresh all series and align the local library to the remote.
  /// Note: this deletes all series not present on the server anymore.
  Future<void> refreshAllSeries() async {
    final synced = await _client.getAllSeries();
    await _db.seriesDao.reconcileSeriesBatch(
      synced.map((entry) => entry.series),
      serverInstanceId: _serverInstanceId,
      userId: _userId,
      remoteLastReadBySeriesId: Map.fromEntries(
        synced
            .where((entry) => entry.remoteLastRead != null)
            .map(
              (entry) => MapEntry(
                entry.series.id.value,
                entry.remoteLastRead!,
              ),
            ),
      ),
    );
  }

  /// Fetch details for all series that have never been synced or that have new
  /// remote progress or chapters since their last sync.
  Future<void> refreshOutdatedDetails() async {
    final ids = await _db.seriesDao.getOutdatedDetailsSeriesIds(
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );

    await chunkedFetch(
      items: ids,
      fetchCallback: (id) async {
        try {
          return await _client.getSeriesDetail(id);
        } catch (e) {
          log.warning(
            'failed to fetch series details for series',
            attributes: {
              'series_id': id,
              'error_type': e.runtimeType,
              'error_message': e,
            },
          );
          return null;
        }
      },
      upsertCallback: (batch) async {
        await _db.seriesDao.upsertDetailsBatch(
          batch.whereType(),
          serverInstanceId: _serverInstanceId,
          userId: _userId,
        );
      },
    );
  }

  /// Fetch missing metadata for all series
  Future<void> fetchMissingMetadata() async {
    final series = await _db.seriesMetadataDao.getMissingSeriesIds(
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );

    await chunkedFetch(
      items: series,
      fetchCallback: (item) async {
        try {
          return await _client.getSeriesMetadata(item);
        } catch (e) {
          log.warning(
            'failed to fetch series metadata for series',
            attributes: {
              'series_id': item,
              'error_type': e.runtimeType,
              'error_message': e,
            },
          );
          return null;
        }
      },
      upsertCallback: (batch) async {
        final metadata = batch.whereType<SeriesMetadataCompanions>().toList();
        await _db.seriesMetadataDao.upsertMetadataBatch(
          metadata,
          serverInstanceId: _serverInstanceId,
        );
      },
    );
  }

  Future<void> refreshMetadataAndDetails({required int seriesId}) async {
    final metadata = await _client.getSeriesMetadata(seriesId);
    final details = await _client.getSeriesDetail(seriesId);
    await _db.seriesMetadataDao.upsertMetadataAndDetails(
      serverInstanceId: _serverInstanceId,
      userId: _userId,
      metadata: metadata,
      details: details,
    );
  }

  /// Mark series [seriesId] as removed from on deck. The resulting entry will
  /// be dirty.
  Future<void> removeFromOnDeck({required int seriesId}) async {
    await _db.seriesDao.upsertOnDeckRemovalBatch(
      [
        OnDeckRemovalCompanion(
          seriesId: Value(seriesId),
          dirty: const Value(true),
        ),
      ],
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );

    try {
      final success = await _client.removeFromOnDeck(seriesId: seriesId);
      if (success) {
        await _db.seriesDao.clearDirtyOnDeckRemovalForSeries(
          {seriesId},
          serverInstanceId: _serverInstanceId,
          userId: _userId,
        );
      }
    } catch (e) {
      log.info(
        'failed to immediately push on deck removal for series, leaving dirty.',
        attributes: {
          'series_id': seriesId,
          'error_type': e.runtimeType,
          'error_message': e,
        },
      );
    }
  }

  /// Synchronize the on deck series list with the remote.
  /// All series that are not on deck on the remote and have no dirty local
  /// progress will be removed from the local on deck list.
  /// All dirty on deck removals will be pushed to the remote unless the remote
  /// progress is newer than the entry.
  Future<void> syncOnDeck() async {
    final remoteSeries = await _client.getOnDeck();
    final localOnDeck = await _db.seriesDao.getOnDeck(
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );
    final localOnDeckIds = localOnDeck.map((s) => s.id).toSet();
    final remoteOnDeckIds = remoteSeries.map((s) => s.series.id.value).toSet();

    final delta = localOnDeckIds
        .difference(remoteOnDeckIds)
        .map((id) => OnDeckRemovalCompanion(seriesId: Value(id)));

    await _db.seriesDao.upsertOnDeckRemovalBatch(
      delta,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );

    final dirtyRemovals = await _db.seriesDao.getDirtyOnDeckRemovalSeriesIds(
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );
    final outdatedRemovals = dirtyRemovals.where((entry) {
      final series = remoteSeries
          .where(
            (s) => s.series.id.value == entry.seriesId,
          )
          .firstOrNull;

      final remoteLastRead = series?.remoteLastRead;

      return remoteLastRead != null && remoteLastRead.isAfter(entry.created);
    });

    if (outdatedRemovals.isNotEmpty) {
      await _db.seriesDao.clearOnDeckRemovalForSeriesBatch(
        outdatedRemovals.map((e) => e.seriesId).toSet(),
        serverInstanceId: _serverInstanceId,
        userId: _userId,
        cleanOnly: false,
      );
      log.info(
        'cleared outdated on deck removals',
        attributes: {
          'count': outdatedRemovals.length,
          'series_ids': outdatedRemovals.map((e) => e.seriesId).toList(),
        },
      );
    }

    final remainingDirtyRemovals = dirtyRemovals
        .where((entry) => !outdatedRemovals.contains(entry))
        .map((e) => e.seriesId)
        .toSet();

    await chunkedFetch(
      items: remainingDirtyRemovals,
      fetchCallback: (seriesId) async {
        try {
          final success = await _client.removeFromOnDeck(seriesId: seriesId);
          if (success) {
            return seriesId;
          }
          return null;
        } catch (e) {
          log.warning(
            'failed to remove series from on deck',
            attributes: {
              'series_id': seriesId,
              'error_type': e.runtimeType,
              'error_message': e,
            },
          );
          return null;
        }
      },
      upsertCallback: (removedIds) async {
        final removed = removedIds.whereType<int>().toSet();

        if (removed.isEmpty) return;

        await _db.seriesDao.clearDirtyOnDeckRemovalForSeries(
          removed,
          serverInstanceId: _serverInstanceId,
          userId: _userId,
        );
        log.info(
          'pushed on deck removals',
          attributes: {
            'count': removed.length,
            'series_ids': removed,
          },
        );
      },
    );
  }

  /// Refresh recently added series.
  Future<void> refreshRecentlyAdded() async {
    final synced = await _client.getRecentlyAdded();
    await _db.seriesDao.upsertRecentlyAdded(
      synced.map((entry) => entry.series),
      serverInstanceId: _serverInstanceId,
      userId: _userId,
      remoteLastReadBySeriesId: Map.fromEntries(
        synced
            .where((entry) => entry.remoteLastRead != null)
            .map(
              (entry) => MapEntry(
                entry.series.id.value,
                entry.remoteLastRead!,
              ),
            ),
      ),
    );
  }

  /// Refresh recently updated series.
  Future<void> refreshRecentlyUpdated() async {
    final synced = await _client.getRecentlyUpdated();
    await _db.seriesDao.upsertRecentlyUpdated(
      synced.map((entry) => entry.series),
      serverInstanceId: _serverInstanceId,
      userId: _userId,
      remoteLastReadBySeriesId: Map.fromEntries(
        synced
            .where((entry) => entry.remoteLastRead != null)
            .map(
              (entry) => MapEntry(
                entry.series.id.value,
                entry.remoteLastRead!,
              ),
            ),
      ),
    );
  }

  /// Fetch all missing series covers
  Future<void> fetchMissingCovers() async {
    final missingIds = await _db.seriesDao.getMissingCovers(
      serverInstanceId: _serverInstanceId,
    );
    await chunkedFetch(
      items: missingIds,
      fetchCallback: _fetchAndStoreSeriesCover,
      upsertCallback: (batch) => _db.seriesDao.upsertSeriesCoversBatch(
        batch.whereType(),
        serverInstanceId: _serverInstanceId,
      ),
    );
  }

  /// Refresh all covers for series [seriesId], including volume and chapter covers.
  Future<void> refreshCovers({required int seriesId}) async {
    final seriesCover = await _fetchAndStoreSeriesCover(seriesId);
    if (seriesCover != null) {
      await _db.seriesDao.upsertSeriesCover(
        seriesCover,
        serverInstanceId: _serverInstanceId,
      );
    }
    final details = await _client.getSeriesDetail(seriesId);
    final volumeIds = details.volumes.map((v) => v.volume.id.value).toList();
    await chunkedFetch(
      items: volumeIds,
      fetchCallback: _fetchAndStoreVolumeCover,
      upsertCallback: (covers) => _db.volumesDao.upsertVolumeCoversBatch(
        covers.whereType(),
        serverInstanceId: _serverInstanceId,
      ),
    );
    final chapters = details.volumes.expand((v) => v.chapters).toList();
    chapters.addAll(details.chapters);
    chapters.addAll(details.storyline);
    final chapterIds = chapters.map((c) => c.chapter.id.value).toSet();
    await chunkedFetch(
      items: chapterIds,
      fetchCallback: _fetchAndStoreChapterCover,
      upsertCallback: (covers) => _db.chaptersDao.upsertChapterCoversBatch(
        covers.whereType(),
        serverInstanceId: _serverInstanceId,
      ),
    );
  }

  Future<SeriesCoversCompanion?> _fetchAndStoreSeriesCover(int seriesId) async {
    final bytes = await _client.getSeriesCover(seriesId);
    if (bytes == null) return null;
    final path = StorageAdapter.coverKey(.series, seriesId);
    await _storage.writeBytes(path, bytes);
    return SeriesCoversCompanion.insert(
      serverInstanceId: _serverInstanceId,
      seriesId: seriesId,
      path: path,
      lastModified: DateTime.timestamp(),
    );
  }

  Future<VolumeCoversCompanion?> _fetchAndStoreVolumeCover(int volumeId) async {
    final bytes = await _volumeClient.getVolumeCover(volumeId);
    if (bytes == null) return null;
    final path = StorageAdapter.coverKey(.volumes, volumeId);
    await _storage.writeBytes(path, bytes);
    return VolumeCoversCompanion.insert(
      serverInstanceId: _serverInstanceId,
      volumeId: volumeId,
      path: path,
      lastModified: DateTime.timestamp(),
    );
  }

  Future<ChapterCoversCompanion?> _fetchAndStoreChapterCover(
    int chapterId,
  ) async {
    final bytes = await _chapterClient.getChapterCover(chapterId);
    if (bytes == null) return null;
    final path = StorageAdapter.coverKey(.chapters, chapterId);
    await _storage.writeBytes(path, bytes);
    return ChapterCoversCompanion.insert(
      serverInstanceId: _serverInstanceId,
      chapterId: chapterId,
      path: path,
      lastModified: DateTime.timestamp(),
    );
  }
}
