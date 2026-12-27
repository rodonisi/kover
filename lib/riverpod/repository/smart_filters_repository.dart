import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/enums/order_by_option.dart';
import 'package:kover/models/enums/sort_direction.dart';
import 'package:kover/models/reading_list_model.dart';
import 'package:kover/models/series_model.dart';
import 'package:kover/models/smart_filter_model.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/sync/smart_filters_sync_operations.dart';
import 'package:kover/utils/chunked_fetch.dart';
import 'package:kover/utils/logging.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'smart_filters_repository.g.dart';

@Riverpod(keepAlive: true)
SmartFiltersRepository smartFiltersRepository(Ref ref) {
  final db = ref.watch(databaseProvider);
  final restClient = ref.watch(restClientProvider);
  final serverInstanceId = ref.watch(activeServerInstanceIdProvider);
  final userId = ref.watch(activeLocalUserIdProvider);
  if (serverInstanceId == null || userId == null) {
    throw NoCredentialsException();
  }
  return SmartFiltersRepository(
    db: db,
    client: SmartFiltersSyncOperations(
      client: restClient,
      serverInstanceId: serverInstanceId,
      userId: userId,
    ),
    serverInstanceId: serverInstanceId,
    userId: userId,
  );
}

class const SmartFiltersRepository({
  required final AppDatabase _db,
  required final SmartFiltersSyncOperations _client,
  required final int _serverInstanceId,
  required final int _userId,
}) {
  Stream<SmartFilterModel> watchSmartFilter(int id) {
    return _db.smartFiltersDao
        .watchSmartFilter(
          id,
          serverInstanceId: _serverInstanceId,
          userId: _userId,
        )
        .map(SmartFilterModel.fromDatabaseModel)
        .distinct();
  }

  /// Watch the series linked to [smartFilterId].
  Stream<List<SeriesModel>> watchSeries(
    int smartFilterId, {
    String query = '',
    OrderedSortOption orderBy = .sortOrder,
    SortDirection direction = .ascending,
    bool hideRead = false,
    bool downloadedOnly = false,
  }) {
    return _db.smartFiltersDao
        .watchSeriesForSmartFilter(
          smartFilterId,
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          query: query,
          orderBy: orderBy,
          direction: direction,
          hideRead: hideRead,
          downloadedOnly: downloadedOnly,
        )
        .map(
          (series) => series.map(SeriesModel.fromDatabaseModel).toList(),
        );
  }

  /// Watch the reading lists linked to [smartFilterId].
  Stream<List<ReadingListModel>> watchReadingLists(
    int smartFilterId, {
    String query = '',
    OrderedSortOption orderBy = .sortOrder,
    SortDirection direction = .ascending,
  }) {
    return _db.smartFiltersDao
        .watchReadingListsForSmartFilter(
          smartFilterId,
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          query: query,
          orderBy: orderBy,
          direction: direction,
        )
        .map(
          (readingLists) =>
              readingLists.map(ReadingListModel.fromDatabaseModel).toList(),
        );
  }

  /// Syncs all smart filters and their linked entities from the server.
  /// Smart filters and links not present on the server anymore are removed.
  Future<void> syncSmartFilters() async {
    final smartFilters = (await _client.getSmartFilters()).toList();
    final localIds = await _db.smartFiltersDao.upsertSmartFilterBatch(
      smartFilters,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );

    await chunkedFetch<
      SmartFiltersCompanion,
      (SmartFiltersCompanion, Iterable<int>)?
    >(
      items: smartFilters,
      fetchCallback: (smartFilter) async {
        try {
          return (smartFilter, await _client.getEntityIds(smartFilter));
        } catch (e) {
          log.warning(
            'failed to fetch entities for smart filter',
            attributes: {
              'smart_filter_id': smartFilter.remoteId.value,
              'error_type': e.runtimeType,
            },
          );
          return null;
        }
      },
      upsertCallback: (batch) async {
        final fetched = batch
            .whereType<(SmartFiltersCompanion, Iterable<int>)>();

        for (final (smartFilter, ids) in fetched) {
          final smartFilterId = localIds[smartFilter.remoteId.value];
          if (smartFilterId == null) continue;
          if (ids.isEmpty) {
            await _db.smartFiltersDao.deleteSmartFilterLinks(
              smartFilterId,
              serverInstanceId: _serverInstanceId,
              userId: _userId,
            );
            continue;
          }

          switch (smartFilter.type.value) {
            case .series:
              await _db.smartFiltersDao.upsertSmartFilterSeriesBatch(
                ids.indexed.map(
                  (entry) => SmartFilterSeriesCompanion.insert(
                    serverInstanceId: _serverInstanceId,
                    userId: _userId,
                    smartFilterId: smartFilterId,
                    seriesId: entry.$2,
                    sortOrder: Value(entry.$1),
                  ),
                ),
                serverInstanceId: _serverInstanceId,
                userId: _userId,
              );
            case .readingList:
              await _db.smartFiltersDao.upsertSmartFilterReadingListBatch(
                ids.indexed.map(
                  (entry) => SmartFilterReadingListCompanion.insert(
                    serverInstanceId: _serverInstanceId,
                    userId: _userId,
                    smartFilterId: smartFilterId,
                    readingListId: entry.$2,
                    sortOrder: Value(entry.$1),
                  ),
                ),
                serverInstanceId: _serverInstanceId,
                userId: _userId,
              );
            case .person:
              await _db.smartFiltersDao.upsertSmartFilterPersonBatch(
                ids.indexed.map(
                  (entry) => SmartFilterPersonCompanion.insert(
                    serverInstanceId: _serverInstanceId,
                    userId: _userId,
                    smartFilterId: smartFilterId,
                    personId: entry.$2,
                    sortOrder: Value(entry.$1),
                  ),
                ),
                serverInstanceId: _serverInstanceId,
                userId: _userId,
              );
            case .annotation || .unknown:
              break;
          }
        }
      },
    );
  }
}
