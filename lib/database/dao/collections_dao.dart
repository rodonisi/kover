import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/catalog_reference_helpers.dart';
import 'package:kover/database/dao/list_query_helpers.dart';
import 'package:kover/database/tables/chapters.dart';
import 'package:kover/database/tables/collection_covers.dart';
import 'package:kover/database/tables/collection_series.dart';
import 'package:kover/database/tables/collections.dart';
import 'package:kover/database/tables/progress.dart';
import 'package:kover/database/tables/series.dart';
import 'package:kover/database/tables/user_collections.dart';
import 'package:kover/mapping/enums/sort_direction.dart';
import 'package:kover/models/enums/order_by_option.dart';
import 'package:kover/models/enums/sort_direction.dart';

part 'collections_dao.g.dart';

@DriftAccessor(
  tables: [
    Collections,
    CollectionSeries,
    CollectionCovers,
    Chapters,
    Series,
    ReadingProgress,
    UserCollections,
  ],
)
class CollectionsDao extends DatabaseAccessor<AppDatabase>
    with _$CollectionsDaoMixin {
  CollectionsDao(super.attachedDatabase);

  BaseSelectStatement _visibleCollectionIds({
    required int serverInstanceId,
    required int userId,
  }) {
    return selectOnly(userCollections)
      ..addColumns([userCollections.collectionId])
      ..where(
        userCollections.serverInstanceId.equals(serverInstanceId) &
            userCollections.userId.equals(userId),
      );
  }

  /// Get [Selectable] for collection [collectionId].
  Selectable<Collection> collection(
    int collectionId, {
    required int serverInstanceId,
    required int userId,
  }) {
    return select(collections)..where(
      (t) =>
          t.serverInstanceId.equals(serverInstanceId) &
          t.id.equals(collectionId) &
          t.id.isInQuery(
            _visibleCollectionIds(
              serverInstanceId: serverInstanceId,
              userId: userId,
            ),
          ),
    );
  }

  /// Get [Selectable] cover for collection [collectionId] visible to the
  /// active user.
  Selectable<CollectionCover> collectionCover({
    required int serverInstanceId,
    required int userId,
    required int collectionId,
  }) {
    return select(collectionCovers)..where(
      (t) =>
          t.serverInstanceId.equals(serverInstanceId) &
          t.collectionId.equals(collectionId) &
          t.collectionId.isInQuery(
            _visibleCollectionIds(
              serverInstanceId: serverInstanceId,
              userId: userId,
            ),
          ),
    );
  }

  /// Get all collections visible to the user, optionally filtered by [query]
  /// and ordered by [orderBy] in [direction].
  MultiSelectable<Collection> allCollections({
    required int serverInstanceId,
    required int userId,
    String query = '',
    UnorderedSortOption orderBy = .name,
    SortDirection direction = .ascending,
  }) {
    final pagesReadSum = readingProgress.pagesRead.sum();
    final totalPages = chapters.pages.sum();
    final progress = progressRatio(pagesReadSum, totalPages);

    final q =
        select(collections).join([
          innerJoin(
            userCollections,
            userCollections.serverInstanceId.equalsExp(
                  collections.serverInstanceId,
                ) &
                userCollections.collectionId.equalsExp(collections.id),
          ),
          leftOuterJoin(
            collectionSeries,
            collectionSeries.serverInstanceId.equalsExp(
                  collections.serverInstanceId,
                ) &
                collectionSeries.collectionId.equalsExp(collections.id) &
                collectionSeries.seriesId.isInQuery(
                  db.seriesDao.visibleSeriesIds(
                    serverInstanceId: serverInstanceId,
                    userId: userId,
                  ),
                ),
          ),
          leftOuterJoin(
            series,
            series.serverInstanceId.equalsExp(
                  collectionSeries.serverInstanceId,
                ) &
                series.id.equalsExp(collectionSeries.seriesId),
          ),
          leftOuterJoin(
            chapters,
            chapters.serverInstanceId.equalsExp(series.serverInstanceId) &
                chapters.seriesId.equalsExp(series.id) &
                chapters.id.isInQuery(
                  db.chaptersDao.visibleChapterIds(
                    serverInstanceId: serverInstanceId,
                    userId: userId,
                  ),
                ),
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
          collections.serverInstanceId.equals(serverInstanceId) &
              userCollections.serverInstanceId.equals(serverInstanceId) &
              userCollections.userId.equals(userId),
        );

    if (query.isNotEmpty) {
      q.where(
        matchesAllTokens(
          query,
          (token) =>
              containsAny(token, [collections.title, collections.summary]),
        ),
      );
    }

    q
      ..orderBy([
        OrderingTerm(
          expression: switch (orderBy) {
            .name => collections.title,
            .progress => progress,
            .lastRead => readingProgress.lastModified.max(),
            .dateAdded => collections.created,
            .dateUpdated => collections.lastModified,
          },
          mode: direction.toOrderingMode(),
        ),
      ])
      ..groupBy([collections.id]);

    return q.map((row) => row.readTable(collections));
  }

  /// Get all collection ids missing covers on [serverInstanceId].
  Future<List<int>> getMissingCovers({required int serverInstanceId}) async {
    final query = select(collections).join([
      leftOuterJoin(
        collectionCovers,
        collectionCovers.serverInstanceId.equalsExp(
              collections.serverInstanceId,
            ) &
            collectionCovers.collectionId.equalsExp(collections.id),
      ),
    ])..where(collections.serverInstanceId.equals(serverInstanceId));

    query.where(collectionCovers.collectionId.isNull());

    return await query.map((row) => row.readTable(collections).id).get();
  }

  /// Upsert a batch of collections for the active user. Removes the user's
  /// stale memberships and unreferenced shared collections not in the batch.
  Future<void> upsertCollectionsBatch(
    Iterable<CollectionsCompanion> entries, {
    required int serverInstanceId,
    required int userId,
  }) async {
    final scoped = entries
        .map(
          (e) => e.copyWith(serverInstanceId: Value(serverInstanceId)),
        )
        .toList();
    final ids = scoped.map((e) => e.id.value).toList();
    await transaction(() async {
      if (scoped.isNotEmpty) {
        await batch((batch) {
          batch.insertAllOnConflictUpdate(collections, scoped);
        });
      }

      if (ids.isEmpty) {
        await (delete(userCollections)..where(
              (t) =>
                  t.serverInstanceId.equals(serverInstanceId) &
                  t.userId.equals(userId),
            ))
            .go();
      } else {
        await (delete(userCollections)..where(
              (t) =>
                  t.serverInstanceId.equals(serverInstanceId) &
                  t.userId.equals(userId) &
                  t.collectionId.isNotIn(ids),
            ))
            .go();
        await batch((batch) {
          batch.insertAllOnConflictUpdate(
            userCollections,
            [
              for (final id in ids)
                UserCollectionsCompanion.insert(
                  userId: userId,
                  serverInstanceId: serverInstanceId,
                  collectionId: id,
                ),
            ],
          );
        });
      }

      await (delete(collections)..where(
            (t) =>
                t.serverInstanceId.equals(serverInstanceId) &
                (ids.isEmpty ? const Constant(true) : t.id.isNotIn(ids)) &
                isCollectionReferenced(
                  db,
                  t.id,
                  serverInstanceId: serverInstanceId,
                ).not(),
          ))
          .go();
    });
  }

  /// Replace the stored series links for [collectionId] with [entries].
  ///
  /// Stale links are removed only when the series is visible to the active
  /// account or is not referenced by another account's series membership, so
  /// links still needed by other accounts are preserved.
  Future<void> replaceCollectionSeries(
    int collectionId,
    Iterable<CollectionSeriesCompanion> entries, {
    required int serverInstanceId,
    required int userId,
  }) async {
    final scoped = entries
        .map(
          (e) => e.copyWith(
            serverInstanceId: Value(serverInstanceId),
            collectionId: Value(collectionId),
          ),
        )
        .toList();
    final fetchedIds = scoped.map((e) => e.seriesId.value).toSet();
    final otherUserSeries = db.userSeries;
    final otherUserSeriesIds = selectOnly(otherUserSeries)
      ..addColumns([otherUserSeries.seriesId])
      ..where(
        otherUserSeries.serverInstanceId.equals(serverInstanceId) &
            otherUserSeries.userId.equals(userId).not(),
      );
    await transaction(() async {
      if (scoped.isNotEmpty) {
        await batch((batch) {
          batch.insertAllOnConflictUpdate(collectionSeries, scoped);
        });
      }
      final fetchedFilter = fetchedIds.isEmpty
          ? const Constant(true)
          : collectionSeries.seriesId.isNotIn(fetchedIds);
      final visibleSeries = db.seriesDao.visibleSeriesIds(
        serverInstanceId: serverInstanceId,
        userId: userId,
      );
      await (delete(collectionSeries)..where(
            (t) =>
                collectionSeries.serverInstanceId.equals(serverInstanceId) &
                collectionSeries.collectionId.equals(collectionId) &
                fetchedFilter &
                (collectionSeries.seriesId.isInQuery(visibleSeries) |
                    collectionSeries.seriesId
                        .isInQuery(otherUserSeriesIds)
                        .not()),
          ))
          .go();
    });
  }

  /// Upsert a batch of collection-series relations.
  Future<void> upsertCollectionSeriesBatch(
    Iterable<CollectionSeriesCompanion> entries, {
    required int serverInstanceId,
  }) async {
    final scoped = entries
        .map(
          (e) => e.copyWith(serverInstanceId: Value(serverInstanceId)),
        )
        .toList();
    if (scoped.isEmpty) return;
    await batch((batch) {
      batch.insertAllOnConflictUpdate(collectionSeries, scoped);
    });
  }

  /// Upsert a batch of collection covers.
  Future<void> upsertCollectionCoversBatch(
    Iterable<CollectionCoversCompanion> entries, {
    required int serverInstanceId,
  }) async {
    final scoped = entries
        .map(
          (e) => e.copyWith(serverInstanceId: Value(serverInstanceId)),
        )
        .toList();
    if (scoped.isEmpty) return;
    await batch((batch) {
      batch.insertAllOnConflictUpdate(collectionCovers, scoped);
    });
  }
}
