import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/list_query_helpers.dart';
import 'package:kover/database/tables/chapters.dart';
import 'package:kover/database/tables/download.dart';
import 'package:kover/database/tables/people.dart';
import 'package:kover/database/tables/progress.dart';
import 'package:kover/database/tables/reading_lists.dart';
import 'package:kover/database/tables/series.dart';
import 'package:kover/database/tables/smart_filter_person.dart';
import 'package:kover/database/tables/smart_filter_reading_list.dart';
import 'package:kover/database/tables/smart_filter_series.dart';
import 'package:kover/database/tables/smart_filters.dart';
import 'package:kover/database/tables/user_reading_lists.dart';
import 'package:kover/database/tables/user_series.dart';
import 'package:kover/mapping/enums/sort_direction.dart';
import 'package:kover/models/enums/order_by_option.dart';
import 'package:kover/models/enums/sort_direction.dart';
import 'package:rxdart/rxdart.dart';

part 'smart_filters_dao.g.dart';

@DriftAccessor(
  tables: [
    Series,
    ReadingLists,
    ReadingListsChapters,
    Chapters,
    People,
    SmartFilters,
    SmartFilterSeries,
    SmartFilterReadingList,
    SmartFilterPerson,
    ReadingProgress,
    DownloadedPages,
    UserSeries,
    UserReadingLists,
  ],
)
class SmartFiltersDao(super.attachedDatabase)
    extends DatabaseAccessor<AppDatabase>
    with _$SmartFiltersDaoMixin {
  Expression<bool> get _hasUnreadProgress =>
      hasUnreadProgress(readingProgress.pagesRead.sum(), series.pages);

  /// Whether series has at least one page stored locally.
  Expression<bool> _hasDownloads(int serverInstanceId) => series.id.isInQuery(
    selectOnly(chapters)
      ..addColumns([chapters.seriesId])
      ..join([
        innerJoin(
          downloadedPages,
          downloadedPages.serverInstanceId.equalsExp(
                chapters.serverInstanceId,
              ) &
              downloadedPages.chapterId.equalsExp(chapters.id),
        ),
      ])
      ..where(
        chapters.serverInstanceId.equals(serverInstanceId) &
            downloadedPages.serverInstanceId.equals(serverInstanceId),
      ),
  );

  Expression<double> get _progressRatio =>
      progressRatio(readingProgress.pagesRead.sum(), series.pages);

  OrderingTerm _orderingTerm(OrderedSortOption column, OrderingMode mode) {
    return switch (column) {
      .sortOrder => OrderingTerm(
        expression: smartFilterSeries.sortOrder,
        mode: mode,
      ),
      .name => OrderingTerm(
        expression: series.sortName,
        mode: mode,
      ),
      .progress => OrderingTerm(
        expression: _progressRatio,
        mode: mode,
      ),
      .lastRead => OrderingTerm(
        expression: readingProgress.lastModified.max(),
        mode: mode,
      ),
      .dateAdded => OrderingTerm(
        expression: series.created,
        mode: mode,
      ),
      .dateUpdated => OrderingTerm(
        expression: series.lastChapterAdded,
        mode: mode,
      ),
    };
  }

  /// Map remote smart filter ids to local ids for the active account.
  Future<Map<int, int>> getLocalIdsByRemoteIds({
    required int serverInstanceId,
    required int userId,
  }) async {
    final rows =
        await (select(smartFilters)..where(
              (t) =>
                  t.serverInstanceId.equals(serverInstanceId) &
                  t.userId.equals(userId),
            ))
            .get();
    return {for (final row in rows) row.remoteId: row.id};
  }

  /// Watches a specific smart filter by its [id] for the active user.
  Stream<SmartFilter> watchSmartFilter(
    int id, {
    required int serverInstanceId,
    required int userId,
  }) {
    return (select(smartFilters)..where(
          (tbl) =>
              tbl.id.equals(id) &
              tbl.serverInstanceId.equals(serverInstanceId) &
              tbl.userId.equals(userId),
        ))
        .watchSingleOrNull()
        .whereNotNull();
  }

  /// Watches the list of series associated with a specific smart filter.
  Stream<List<SeriesData>> watchSeriesForSmartFilter(
    int smartFilterId, {
    required int serverInstanceId,
    required int userId,
    String query = '',
    OrderedSortOption orderBy = .sortOrder,
    SortDirection direction = .ascending,
    bool hideRead = false,
    bool downloadedOnly = false,
  }) {
    final q =
        select(series).join([
            innerJoin(
              smartFilterSeries,
              smartFilterSeries.serverInstanceId.equalsExp(
                    series.serverInstanceId,
                  ) &
                  smartFilterSeries.seriesId.equalsExp(series.id),
            ),
            innerJoin(
              smartFilters,
              smartFilters.serverInstanceId.equalsExp(
                    smartFilterSeries.serverInstanceId,
                  ) &
                  smartFilters.id.equalsExp(smartFilterSeries.smartFilterId),
            ),
            leftOuterJoin(
              readingProgress,
              readingProgress.serverInstanceId.equalsExp(
                    series.serverInstanceId,
                  ) &
                  readingProgress.seriesId.equalsExp(series.id) &
                  readingProgress.userId.equals(userId),
            ),
          ])
          ..where(
            series.serverInstanceId.equals(serverInstanceId) &
                smartFilterSeries.smartFilterId.equals(smartFilterId) &
                smartFilterSeries.userId.equals(userId) &
                smartFilters.userId.equals(userId) &
                series.id.isInQuery(
                  db.seriesDao.visibleSeriesIds(
                    serverInstanceId: serverInstanceId,
                    userId: userId,
                  ),
                ),
          )
          ..groupBy(
            [series.id],
            having: hideRead ? _hasUnreadProgress : null,
          );

    if (query.isNotEmpty) {
      q.where(
        db.seriesDao.matchesSeriesQuery(
          query,
          serverInstanceId: serverInstanceId,
        ),
      );
    }

    if (downloadedOnly) {
      q.where(_hasDownloads(serverInstanceId));
    }

    q.orderBy([_orderingTerm(orderBy, direction.toOrderingMode())]);

    return q.map((row) => row.readTable(series)).watch();
  }

  /// Watches the list of reading lists associated with a specific smart
  /// filter, optionally filtered by [query] and ordered by [orderBy] in
  /// [direction].
  Stream<List<ReadingList>> watchReadingListsForSmartFilter(
    int smartFilterId, {
    required int serverInstanceId,
    required int userId,
    String query = '',
    OrderedSortOption orderBy = .sortOrder,
    SortDirection direction = .ascending,
  }) {
    final pagesReadSum = readingProgress.pagesRead.sum();
    final totalPages = chapters.pages.sum();
    final progress = progressRatio(pagesReadSum, totalPages);

    final q =
        select(readingLists).join([
          innerJoin(
            smartFilterReadingList,
            smartFilterReadingList.serverInstanceId.equalsExp(
                  readingLists.serverInstanceId,
                ) &
                smartFilterReadingList.readingListId.equalsExp(readingLists.id),
          ),
          innerJoin(
            smartFilters,
            smartFilters.serverInstanceId.equalsExp(
                  smartFilterReadingList.serverInstanceId,
                ) &
                smartFilters.id.equalsExp(
                  smartFilterReadingList.smartFilterId,
                ),
          ),
          innerJoin(
            userReadingLists,
            userReadingLists.serverInstanceId.equalsExp(
                  readingLists.serverInstanceId,
                ) &
                userReadingLists.readingListId.equalsExp(readingLists.id),
          ),
          leftOuterJoin(
            readingListsChapters,
            readingListsChapters.serverInstanceId.equalsExp(
                  readingLists.serverInstanceId,
                ) &
                readingListsChapters.readingListId.equalsExp(readingLists.id) &
                readingListsChapters.chapterId.isInQuery(
                  db.chaptersDao.visibleChapterIds(
                    serverInstanceId: serverInstanceId,
                    userId: userId,
                  ),
                ),
          ),
          leftOuterJoin(
            chapters,
            chapters.serverInstanceId.equalsExp(
                  readingListsChapters.serverInstanceId,
                ) &
                chapters.id.equalsExp(readingListsChapters.chapterId),
          ),
          leftOuterJoin(
            readingProgress,
            readingProgress.serverInstanceId.equalsExp(
                  chapters.serverInstanceId,
                ) &
                readingProgress.chapterId.equalsExp(chapters.id) &
                readingProgress.userId.equals(userId),
          ),
        ])..where(
          readingLists.serverInstanceId.equals(serverInstanceId) &
              smartFilterReadingList.smartFilterId.equals(smartFilterId) &
              smartFilterReadingList.userId.equals(userId) &
              smartFilters.userId.equals(userId) &
              userReadingLists.userId.equals(userId),
        );

    if (query.isNotEmpty) {
      q.where(
        matchesAllTokens(
          query,
          (token) =>
              containsAny(token, [readingLists.title, readingLists.summary]),
        ),
      );
    }

    q
      ..orderBy([
        OrderingTerm(
          expression: switch (orderBy) {
            .sortOrder => smartFilterReadingList.sortOrder,
            .name => readingLists.title,
            .progress => progress,
            .lastRead => readingProgress.lastModified.max(),
            .dateAdded => readingLists.created,
            .dateUpdated => readingLists.lastModified,
          },
          mode: direction.toOrderingMode(),
        ),
      ])
      ..groupBy([readingLists.id]);

    return q.watch().map(
      (results) => results.map((row) => row.readTable(readingLists)).toList(),
    );
  }

  /// Upserts a batch of smart filters into the database for the active user.
  /// Smart filters of this user not present in the batch are removed.
  /// Returns a map of remote smart filter id to local smart filter id.
  Future<Map<int, int>> upsertSmartFilterBatch(
    Iterable<SmartFiltersCompanion> b, {
    required int serverInstanceId,
    required int userId,
  }) async {
    final scoped = b
        .map(
          (entry) => entry.copyWith(
            serverInstanceId: Value(serverInstanceId),
            userId: Value(userId),
          ),
        )
        .toList();
    final remoteToLocal = <int, int>{};
    await transaction(() async {
      for (final entry in scoped) {
        final remoteId = entry.remoteId.value;
        final existing =
            await (select(smartFilters)..where(
                  (t) =>
                      t.serverInstanceId.equals(serverInstanceId) &
                      t.userId.equals(userId) &
                      t.remoteId.equals(remoteId),
                ))
                .getSingleOrNull();
        if (existing != null) {
          await (update(smartFilters)..where(
                (t) => t.id.equals(existing.id),
              ))
              .write(entry.copyWith(id: Value(existing.id)));
          remoteToLocal[remoteId] = existing.id;
        } else {
          final inserted = await into(smartFilters).insertReturning(
            entry.copyWith(id: const Value.absent()),
          );
          remoteToLocal[remoteId] = inserted.id;
        }
      }

      final localIds = remoteToLocal.values.toList();
      if (localIds.isEmpty) {
        await (delete(smartFilters)..where(
              (t) =>
                  t.serverInstanceId.equals(serverInstanceId) &
                  t.userId.equals(userId),
            ))
            .go();
      } else {
        await (delete(smartFilters)..where(
              (t) =>
                  t.serverInstanceId.equals(serverInstanceId) &
                  t.userId.equals(userId) &
                  t.id.isNotIn(localIds),
            ))
            .go();
      }
    });
    return remoteToLocal;
  }

  /// Upserts a batch of smart filter series into the database.
  /// Series links not present in the batch will be removed from the database.
  Future<void> upsertSmartFilterSeriesBatch(
    Iterable<SmartFilterSeriesCompanion> b, {
    required int serverInstanceId,
    required int userId,
  }) async {
    final scoped = b
        .map(
          (link) => link.copyWith(
            serverInstanceId: Value(serverInstanceId),
            userId: Value(userId),
          ),
        )
        .toList();
    final idsByFilter = <int, List<int>>{};
    for (final link in scoped) {
      idsByFilter
          .putIfAbsent(link.smartFilterId.value, () => [])
          .add(link.seriesId.value);
    }

    await batch((batch) {
      for (final entry in idsByFilter.entries) {
        final seriesIds = entry.value;
        batch.deleteWhere(
          smartFilterSeries,
          (t) =>
              t.serverInstanceId.equals(serverInstanceId) &
              t.userId.equals(userId) &
              t.smartFilterId.equals(entry.key) &
              t.seriesId.isNotIn(seriesIds),
        );
      }
      batch.insertAllOnConflictUpdate(smartFilterSeries, scoped);
    });
  }

  /// Upserts a batch of smart filter reading lists into the database.
  /// Reading list links not present in the batch will be removed from the
  /// database.
  Future<void> upsertSmartFilterReadingListBatch(
    Iterable<SmartFilterReadingListCompanion> b, {
    required int serverInstanceId,
    required int userId,
  }) async {
    final scoped = b
        .map(
          (link) => link.copyWith(
            serverInstanceId: Value(serverInstanceId),
            userId: Value(userId),
          ),
        )
        .toList();
    final idsByFilter = <int, List<int>>{};
    for (final link in scoped) {
      idsByFilter
          .putIfAbsent(
            link.smartFilterId.value,
            () => [],
          )
          .add(link.readingListId.value);
    }

    await batch((batch) {
      for (final entry in idsByFilter.entries) {
        final readingListIds = entry.value;
        batch.deleteWhere(
          smartFilterReadingList,
          (t) =>
              t.serverInstanceId.equals(serverInstanceId) &
              t.userId.equals(userId) &
              t.smartFilterId.equals(entry.key) &
              t.readingListId.isNotIn(readingListIds),
        );
      }
      batch.insertAllOnConflictUpdate(smartFilterReadingList, scoped);
    });
  }

  /// Upserts a batch of smart filter people into the database.
  /// People links not present in the batch will be removed from the database.
  Future<void> upsertSmartFilterPersonBatch(
    Iterable<SmartFilterPersonCompanion> b, {
    required int serverInstanceId,
    required int userId,
  }) async {
    final scoped = b
        .map(
          (link) => link.copyWith(
            serverInstanceId: Value(serverInstanceId),
            userId: Value(userId),
          ),
        )
        .toList();
    final idsByFilter = <int, List<int>>{};
    for (final link in scoped) {
      idsByFilter
          .putIfAbsent(
            link.smartFilterId.value,
            () => [],
          )
          .add(link.personId.value);
    }

    await batch((batch) {
      for (final entry in idsByFilter.entries) {
        final personIds = entry.value;
        batch.deleteWhere(
          smartFilterPerson,
          (t) =>
              t.serverInstanceId.equals(serverInstanceId) &
              t.userId.equals(userId) &
              t.smartFilterId.equals(entry.key) &
              t.personId.isNotIn(personIds),
        );
      }
      batch.insertAllOnConflictUpdate(smartFilterPerson, scoped);
    });
  }

  /// Removes all stored series, reading list and people links for
  /// [smartFilterId].
  Future<void> deleteSmartFilterLinks(
    int smartFilterId, {
    required int serverInstanceId,
    required int userId,
  }) async {
    await batch((batch) {
      batch.deleteWhere(
        smartFilterSeries,
        (t) =>
            t.smartFilterId.equals(smartFilterId) &
            t.serverInstanceId.equals(serverInstanceId) &
            t.userId.equals(userId),
      );
      batch.deleteWhere(
        smartFilterReadingList,
        (t) =>
            t.smartFilterId.equals(smartFilterId) &
            t.serverInstanceId.equals(serverInstanceId) &
            t.userId.equals(userId),
      );
      batch.deleteWhere(
        smartFilterPerson,
        (t) =>
            t.smartFilterId.equals(smartFilterId) &
            t.serverInstanceId.equals(serverInstanceId) &
            t.userId.equals(userId),
      );
    });
  }
}
