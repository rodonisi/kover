import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/catalog_reference_helpers.dart';
import 'package:kover/database/dao/list_query_helpers.dart';
import 'package:kover/database/tables/chapters.dart';
import 'package:kover/database/tables/progress.dart';
import 'package:kover/database/tables/reading_lists.dart';
import 'package:kover/database/tables/user_reading_lists.dart';
import 'package:kover/mapping/enums/sort_direction.dart';
import 'package:kover/models/enums/order_by_option.dart';
import 'package:kover/models/enums/sort_direction.dart';
import 'package:rxdart/rxdart.dart';

part 'reading_lists_dao.g.dart';

@DriftAccessor(
  tables: [
    ReadingLists,
    ReadingListsChapters,
    ReadingListCovers,
    ReadingProgress,
    Chapters,
    UserReadingLists,
  ],
)
class ReadingListsDao extends DatabaseAccessor<AppDatabase>
    with _$ReadingListsDaoMixin {
  ReadingListsDao(super.attachedDatabase);

  /// Watch a single reading list by [readingListId] for the active user.
  Stream<ReadingList> watchReadingList(
    int readingListId, {
    required int serverInstanceId,
    required int userId,
  }) {
    final query =
        select(readingLists).join([
          innerJoin(
            userReadingLists,
            userReadingLists.serverInstanceId.equalsExp(
                  readingLists.serverInstanceId,
                ) &
                userReadingLists.readingListId.equalsExp(readingLists.id),
          ),
        ])..where(
          readingLists.serverInstanceId.equals(serverInstanceId) &
              readingLists.id.equals(readingListId) &
              userReadingLists.serverInstanceId.equals(serverInstanceId) &
              userReadingLists.userId.equals(userId),
        );
    return query.watchSingleOrNull().whereNotNull().map(
      (row) => row.readTable(readingLists),
    );
  }

  /// Get all visible reading lists, optionally filtered by [query] and
  /// ordered by [orderBy] in [direction].
  MultiSelectable<ReadingList> allReadingLists({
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
        select(readingLists).join([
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
              userReadingLists.serverInstanceId.equals(serverInstanceId) &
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

    return q.map((row) => row.readTable(readingLists));
  }

  /// Get all chapters for a reading list by [readingListId].
  Selectable<Chapter> readingListChapters({
    required int serverInstanceId,
    required int userId,
    required int readingListId,
  }) {
    final q =
        select(readingListsChapters).join([
            innerJoin(
              readingLists,
              readingLists.serverInstanceId.equalsExp(
                    readingListsChapters.serverInstanceId,
                  ) &
                  readingLists.id.equalsExp(
                    readingListsChapters.readingListId,
                  ),
            ),
            innerJoin(
              userReadingLists,
              userReadingLists.serverInstanceId.equalsExp(
                    readingLists.serverInstanceId,
                  ) &
                  userReadingLists.readingListId.equalsExp(readingLists.id),
            ),
            innerJoin(
              chapters,
              chapters.serverInstanceId.equalsExp(
                    readingListsChapters.serverInstanceId,
                  ) &
                  chapters.id.equalsExp(readingListsChapters.chapterId),
            ),
          ])
          ..where(
            readingListsChapters.serverInstanceId.equals(serverInstanceId) &
                readingListsChapters.readingListId.equals(readingListId) &
                userReadingLists.userId.equals(userId) &
                chapters.id.isInQuery(
                  db.chaptersDao.visibleChapterIds(
                    serverInstanceId: serverInstanceId,
                    userId: userId,
                  ),
                ),
          )
          ..orderBy([
            OrderingTerm(
              expression: readingListsChapters.order,
              mode: OrderingMode.asc,
            ),
            OrderingTerm(
              expression: chapters.sortOrder,
              mode: OrderingMode.asc,
            ),
            OrderingTerm(
              expression: chapters.title,
              mode: OrderingMode.asc,
            ),
          ]);

    return q.map((row) => row.readTable(chapters));
  }

  /// Get progress for a reading list by [readingListId].
  SingleSelectable<double> readingListProgress({
    required int serverInstanceId,
    required int userId,
    required int readingListId,
  }) {
    final totalPagesSum = chapters.pages.sum();
    final totalPagesReadSum = readingProgress.pagesRead.sum();

    final progressExpression =
        (totalPagesReadSum.cast<double>() / totalPagesSum.cast<double>());

    final query =
        select(readingListsChapters).join([
            innerJoin(
              readingLists,
              readingLists.serverInstanceId.equalsExp(
                    readingListsChapters.serverInstanceId,
                  ) &
                  readingLists.id.equalsExp(
                    readingListsChapters.readingListId,
                  ),
            ),
            innerJoin(
              userReadingLists,
              userReadingLists.serverInstanceId.equalsExp(
                    readingLists.serverInstanceId,
                  ) &
                  userReadingLists.readingListId.equalsExp(readingLists.id),
            ),
            innerJoin(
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
          ])
          ..where(
            readingListsChapters.serverInstanceId.equals(serverInstanceId) &
                readingListsChapters.readingListId.equals(readingListId) &
                userReadingLists.userId.equals(userId) &
                chapters.id.isInQuery(
                  db.chaptersDao.visibleChapterIds(
                    serverInstanceId: serverInstanceId,
                    userId: userId,
                  ),
                ),
          )
          ..addColumns([
            progressExpression,
          ]);

    return query.map((row) {
      return row.read(progressExpression) ?? 0.0;
    });
  }

  /// Get the cover for a reading list by [readingListId] visible to the active
  /// user.
  Selectable<ReadingListCover> readingListCover({
    required int serverInstanceId,
    required int userId,
    required int readingListId,
  }) {
    final visibleReadingLists = selectOnly(userReadingLists)
      ..addColumns([userReadingLists.readingListId])
      ..where(
        userReadingLists.serverInstanceId.equals(serverInstanceId) &
            userReadingLists.userId.equals(userId),
      );
    return select(readingListCovers)..where(
      (f) =>
          f.serverInstanceId.equals(serverInstanceId) &
          f.readingListId.equals(readingListId) &
          f.readingListId.isInQuery(visibleReadingLists),
    );
  }

  /// Get all reading list ids missing covers on [serverInstanceId].
  Future<List<int>> getMissingCovers({required int serverInstanceId}) async {
    final query = select(readingLists).join([
      leftOuterJoin(
        readingListCovers,
        readingListCovers.serverInstanceId.equalsExp(
              readingLists.serverInstanceId,
            ) &
            readingListCovers.readingListId.equalsExp(readingLists.id),
      ),
    ])..where(readingLists.serverInstanceId.equals(serverInstanceId));

    query.where(readingListCovers.readingListId.isNull());

    return await query.map((row) => row.readTable(readingLists).id).get();
  }

  /// Upsert a batch of reading lists for the active user. Removes the user's
  /// stale memberships and unreferenced shared reading lists not in the batch.
  Future<void> upsertReadingListsBatch(
    Iterable<ReadingListsCompanion> entries, {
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
          batch.insertAllOnConflictUpdate(readingLists, scoped);
        });
      }

      if (ids.isEmpty) {
        await (delete(userReadingLists)..where(
              (t) =>
                  t.serverInstanceId.equals(serverInstanceId) &
                  t.userId.equals(userId),
            ))
            .go();
      } else {
        await (delete(userReadingLists)..where(
              (t) =>
                  t.serverInstanceId.equals(serverInstanceId) &
                  t.userId.equals(userId) &
                  t.readingListId.isNotIn(ids),
            ))
            .go();
        await batch((batch) {
          batch.insertAllOnConflictUpdate(
            userReadingLists,
            [
              for (final id in ids)
                UserReadingListsCompanion.insert(
                  userId: userId,
                  serverInstanceId: serverInstanceId,
                  readingListId: id,
                ),
            ],
          );
        });
      }

      await (delete(readingLists)..where(
            (t) =>
                t.serverInstanceId.equals(serverInstanceId) &
                (ids.isEmpty ? const Constant(true) : t.id.isNotIn(ids)) &
                isReadingListReferenced(
                  db,
                  t.id,
                  serverInstanceId: serverInstanceId,
                ).not(),
          ))
          .go();
    });
  }

  /// Replace the stored chapters for [readingListId] with [entries].
  ///
  /// Stale links are removed only when the chapter is visible to the active
  /// account or is not referenced by another account's chapter/progress data,
  /// so links still needed by other accounts are preserved.
  Future<void> replaceReadingListChapters(
    int readingListId,
    Iterable<ReadingListsChaptersCompanion> entries, {
    required int serverInstanceId,
    required int userId,
  }) async {
    final scoped = entries
        .map(
          (e) => e.copyWith(
            serverInstanceId: Value(serverInstanceId),
            readingListId: Value(readingListId),
          ),
        )
        .toList();
    final fetchedIds = scoped.map((e) => e.chapterId.value).toSet();
    final otherUserChapters = db.userChapters;
    final otherUserChapterIds = selectOnly(otherUserChapters)
      ..addColumns([otherUserChapters.chapterId])
      ..where(
        otherUserChapters.serverInstanceId.equals(serverInstanceId) &
            otherUserChapters.userId.equals(userId).not(),
      );
    final otherProgressChapterIds = selectOnly(readingProgress)
      ..addColumns([readingProgress.chapterId])
      ..where(
        readingProgress.serverInstanceId.equals(serverInstanceId) &
            readingProgress.userId.equals(userId).not(),
      );
    final otherBookmarks = db.bookmarks;
    final otherBookmarkChapterIds = selectOnly(otherBookmarks)
      ..addColumns([otherBookmarks.chapterId])
      ..where(
        otherBookmarks.serverInstanceId.equals(serverInstanceId) &
            otherBookmarks.userId.equals(userId).not(),
      );
    final otherAnnotations = db.annotations;
    final otherAnnotationChapterIds = selectOnly(otherAnnotations)
      ..addColumns([otherAnnotations.chapterId])
      ..where(
        otherAnnotations.serverInstanceId.equals(serverInstanceId) &
            otherAnnotations.userId.equals(userId).not(),
      );
    final visibleChapters = db.chaptersDao.visibleChapterIds(
      serverInstanceId: serverInstanceId,
      userId: userId,
    );
    await transaction(() async {
      if (scoped.isNotEmpty) {
        await batch((batch) {
          batch.insertAllOnConflictUpdate(readingListsChapters, scoped);
        });
      }
      final fetchedFilter = fetchedIds.isEmpty
          ? const Constant(true)
          : readingListsChapters.chapterId.isNotIn(fetchedIds);
      final neededByOtherAccount =
          readingListsChapters.chapterId.isInQuery(otherUserChapterIds) |
          readingListsChapters.chapterId.isInQuery(otherProgressChapterIds) |
          readingListsChapters.chapterId.isInQuery(otherBookmarkChapterIds) |
          readingListsChapters.chapterId.isInQuery(otherAnnotationChapterIds);
      await (delete(readingListsChapters)..where(
            (t) =>
                readingListsChapters.serverInstanceId.equals(
                  serverInstanceId,
                ) &
                readingListsChapters.readingListId.equals(readingListId) &
                fetchedFilter &
                (readingListsChapters.chapterId.isInQuery(visibleChapters) |
                    neededByOtherAccount.not()),
          ))
          .go();
    });
  }

  /// Upsert a batch of reading list chapters.
  Future<void> upsertReadingListChaptersBatch(
    Iterable<ReadingListsChaptersCompanion> entries, {
    required int serverInstanceId,
  }) async {
    final scoped = entries
        .map(
          (e) => e.copyWith(serverInstanceId: Value(serverInstanceId)),
        )
        .toList();
    if (scoped.isEmpty) return;
    await batch((batch) {
      batch.insertAllOnConflictUpdate(readingListsChapters, scoped);
    });
  }

  /// Upsert a batch of reading list covers.
  Future<void> upsertReadingListCoversBatch(
    Iterable<ReadingListCoversCompanion> entries, {
    required int serverInstanceId,
  }) async {
    final scoped = entries
        .map(
          (e) => e.copyWith(serverInstanceId: Value(serverInstanceId)),
        )
        .toList();
    if (scoped.isEmpty) return;
    await batch((batch) {
      batch.insertAllOnConflictUpdate(readingListCovers, scoped);
    });
  }
}
