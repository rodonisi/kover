import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/tables/chapters.dart';
import 'package:kover/database/tables/on_deck_removal.dart';
import 'package:kover/database/tables/progress.dart';
import 'package:kover/database/tables/reading_lists.dart';
import 'package:kover/database/tables/series.dart';
import 'package:kover/database/tables/user_chapters.dart';
import 'package:kover/database/tables/user_reading_lists.dart';
import 'package:kover/database/tables/user_series.dart';
import 'package:kover/database/tables/volumes.dart';
import 'package:rxdart/rxdart.dart';

part 'reader_dao.g.dart';

@DriftAccessor(
  tables: [
    Series,
    Volumes,
    Chapters,
    ReadingProgress,
    ReadingLists,
    ReadingListsChapters,
    OnDeckRemoval,
    UserChapters,
    UserSeries,
    UserReadingLists,
  ],
)
class ReaderDao extends DatabaseAccessor<AppDatabase> with _$ReaderDaoMixin {
  // Fallback sort keys for unvolumed chapters (Kavita uses 100000 for specials).
  static const double _looseVolumeSortKey = 99999;
  static const double _specialVolumeSortKey = 100000;

  ReaderDao(super.attachedDatabase);

  /// Volume sort key placing numbered volumes before unvolumed loose
  /// chapters, with specials last.
  Expression<double> get _volumeSortKey => coalesce([
    volumes.minNumber,
    CaseWhenExpression<double>(
      cases: [
        CaseWhen(
          chapters.isSpecial,
          then: const Constant(_specialVolumeSortKey),
        ),
      ],
      orElse: const Constant(_looseVolumeSortKey),
    ),
  ]);

  Expression<double> _sortOrderOf(int chapterId, int serverInstanceId) =>
      subqueryExpression<double>(
        selectOnly(chapters)
          ..addColumns([chapters.sortOrder])
          ..where(
            chapters.serverInstanceId.equals(serverInstanceId) &
                chapters.id.equals(chapterId),
          ),
      );

  Expression<double> _volumeSortKeyOf(int chapterId, int serverInstanceId) =>
      subqueryExpression<double>(
        selectOnly(chapters).join([
            leftOuterJoin(
              volumes,
              volumes.serverInstanceId.equalsExp(chapters.serverInstanceId) &
                  volumes.id.equalsExp(chapters.volumeId),
            ),
          ])
          ..addColumns([_volumeSortKey])
          ..where(
            chapters.serverInstanceId.equals(serverInstanceId) &
                chapters.id.equals(chapterId),
          ),
      );

  JoinedSelectStatement<HasResultSet, dynamic> _chaptersWithProgressQuery({
    required int serverInstanceId,
    required int userId,
    required int seriesId,
    int? volumeId,
  }) {
    final query =
        select(chapters).join([
          innerJoin(
            userChapters,
            userChapters.serverInstanceId.equalsExp(chapters.serverInstanceId) &
                userChapters.chapterId.equalsExp(chapters.id),
          ),
          leftOuterJoin(
            readingProgress,
            readingProgress.serverInstanceId.equalsExp(
                  chapters.serverInstanceId,
                ) &
                readingProgress.chapterId.equalsExp(chapters.id) &
                readingProgress.userId.equals(userId),
          ),
          leftOuterJoin(
            volumes,
            volumes.serverInstanceId.equalsExp(chapters.serverInstanceId) &
                volumes.id.equalsExp(chapters.volumeId),
          ),
        ])..where(
          chapters.serverInstanceId.equals(serverInstanceId) &
              chapters.seriesId.equals(seriesId) &
              userChapters.userId.equals(userId) &
              chapters.id.isInQuery(
                db.chaptersDao.visibleChapterIds(
                  serverInstanceId: serverInstanceId,
                  userId: userId,
                ),
              ),
        );

    if (volumeId == null) return query;

    return query..where(chapters.volumeId.equals(volumeId));
  }

  /// Base continue point query
  JoinedSelectStatement<HasResultSet, dynamic> _continuePointQuery({
    required int serverInstanceId,
    required int userId,
    required int seriesId,
    int? volumeId,
  }) {
    return _chaptersWithProgressQuery(
        serverInstanceId: serverInstanceId,
        userId: userId,
        seriesId: seriesId,
        volumeId: volumeId,
      )
      ..orderBy([
        .desc(
          readingProgress.chapterId.isNotNull() &
              readingProgress.pagesRead.isBiggerThan(const Constant(0)) &
              readingProgress.pagesRead.isSmallerThan(chapters.pages),
        ),
        .desc(
          readingProgress.chapterId.isNull() |
              readingProgress.pagesRead.equals(0),
        ),
        .asc(_volumeSortKey),
        .asc(chapters.sortOrder),
      ])
      ..limit(1);
  }

  /// Continue point query for reading list. Orders chapters in the reading list
  /// by their progress, then by their order in the list.
  JoinedSelectStatement<HasResultSet, dynamic> _readingListContinuePointQuery({
    required int serverInstanceId,
    required int userId,
    required int readingListId,
  }) {
    return select(chapters).join([
        innerJoin(
          readingListsChapters,
          readingListsChapters.serverInstanceId.equalsExp(
                chapters.serverInstanceId,
              ) &
              readingListsChapters.chapterId.equalsExp(chapters.id),
        ),
        innerJoin(
          userReadingLists,
          userReadingLists.serverInstanceId.equalsExp(
                readingListsChapters.serverInstanceId,
              ) &
              userReadingLists.readingListId.equalsExp(
                readingListsChapters.readingListId,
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
      ])
      ..where(
        chapters.serverInstanceId.equals(serverInstanceId) &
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
        OrderingTerm.desc(
          readingProgress.chapterId.isNotNull() &
              readingProgress.pagesRead.isBiggerThan(const Constant(0)) &
              readingProgress.pagesRead.isSmallerThan(chapters.pages),
        ),
        OrderingTerm.desc(
          readingProgress.chapterId.isNull() |
              readingProgress.pagesRead.equals(0),
        ),
        OrderingTerm.asc(readingListsChapters.order),
      ])
      ..limit(1);
  }

  /// [Selectable] continue point for series [seriesId]
  Selectable<Chapter> continuePoint({
    required int serverInstanceId,
    required int userId,
    required int seriesId,
  }) {
    return _continuePointQuery(
      serverInstanceId: serverInstanceId,
      userId: userId,
      seriesId: seriesId,
    ).map((row) => row.readTable(chapters));
  }

  /// Stream of continue point for volume [volumeId]
  Stream<Chapter> watchVolumeContinuePoint({
    required int serverInstanceId,
    required int userId,
    required int volumeId,
  }) {
    final volumeStream =
        (select(volumes).join([
              innerJoin(
                series,
                series.serverInstanceId.equalsExp(
                      volumes.serverInstanceId,
                    ) &
                    series.id.equalsExp(volumes.seriesId),
              ),
            ])..where(
              volumes.serverInstanceId.equals(serverInstanceId) &
                  volumes.id.equals(volumeId) &
                  series.id.isInQuery(
                    db.seriesDao.visibleSeriesIds(
                      serverInstanceId: serverInstanceId,
                      userId: userId,
                    ),
                  ),
            ))
            .watchSingleOrNull()
            .map((row) => row?.readTable(volumes));

    return volumeStream.switchMap((volume) {
      if (volume == null) return const Stream.empty();
      return _continuePointQuery(
        serverInstanceId: serverInstanceId,
        userId: userId,
        seriesId: volume.seriesId,
        volumeId: volumeId,
      ).map((row) => row.readTable(chapters)).watchSingle();
    });
  }

  /// Watch continue point for reading list [readingListId]
  Stream<Chapter> watchReadingListContinuePoint({
    required int serverInstanceId,
    required int userId,
    required int readingListId,
  }) {
    final query = _readingListContinuePointQuery(
      serverInstanceId: serverInstanceId,
      userId: userId,
      readingListId: readingListId,
    );
    return query
        .map((row) => row.readTable(chapters))
        .watchSingleOrNull()
        .whereNotNull();
  }

  /// Watch progress percent for continue point of reading list [readingListId]
  Stream<double> watchReadingListContinuePointProgress({
    required int serverInstanceId,
    required int userId,
    required int readingListId,
  }) {
    final query = _readingListContinuePointQuery(
      serverInstanceId: serverInstanceId,
      userId: userId,
      readingListId: readingListId,
    );
    return query.watchSingleOrNull().map((row) {
      if (row == null) return 0.0;
      final chapter = row.readTable(chapters);
      final progress = row.readTableOrNull(readingProgress);
      if (progress == null || chapter.pages == 0) return 0.0;
      return progress.pagesRead / chapter.pages;
    });
  }

  /// Watch progress percent for continue point of series [seriesId]
  Stream<double> watchContinuePointProgress({
    required int serverInstanceId,
    required int userId,
    required int seriesId,
  }) {
    return _continuePointQuery(
      serverInstanceId: serverInstanceId,
      userId: userId,
      seriesId: seriesId,
    ).watchSingleOrNull().map((row) {
      if (row == null) return 0.0;
      final chapter = row.readTable(chapters);
      final progress = row.readTableOrNull(readingProgress);
      if (progress == null || chapter.pages == 0) return 0.0;
      return progress.pagesRead / chapter.pages;
    });
  }

  /// Get progress for chapter [chapterId]
  Future<ReadingProgressData?> getProgress(
    int chapterId, {
    required int serverInstanceId,
    required int userId,
  }) {
    return (select(readingProgress)..where(
          (row) =>
              row.serverInstanceId.equals(serverInstanceId) &
              row.userId.equals(userId) &
              row.chapterId.equals(chapterId),
        ))
        .getSingleOrNull();
  }

  /// Get ids of chapters in [seriesId] that are not fully read.
  Future<List<int>> unreadChapterIds({
    required int serverInstanceId,
    required int userId,
    required int seriesId,
  }) async {
    final query = selectOnly(chapters)
      ..addColumns([chapters.id])
      ..join([
        innerJoin(
          userChapters,
          userChapters.serverInstanceId.equalsExp(
                chapters.serverInstanceId,
              ) &
              userChapters.chapterId.equalsExp(chapters.id),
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
        chapters.serverInstanceId.equals(serverInstanceId) &
            chapters.seriesId.equals(seriesId) &
            userChapters.userId.equals(userId) &
            chapters.id.isInQuery(
              db.chaptersDao.visibleChapterIds(
                serverInstanceId: serverInstanceId,
                userId: userId,
              ),
            ) &
            (readingProgress.chapterId.isNull() |
                readingProgress.pagesRead.isSmallerThan(chapters.pages)),
      );

    return query.map((row) => row.read(chapters.id)!).get();
  }

  /// Get all dirty progress entries
  Future<List<ReadingProgressData>> getDirtyProgress({
    required int serverInstanceId,
    required int userId,
  }) async {
    return await (select(readingProgress)..where(
          (f) =>
              f.serverInstanceId.equals(serverInstanceId) &
              f.userId.equals(userId) &
              f.dirty.equals(true),
        ))
        .get();
  }

  /// Get all chapter ids with outdated progress. Optionally restrict to series
  /// [seriesId] and/or chapters that have never been fetched locally
  /// ([onlyMissing]).
  ///
  /// When [onlyMissing] is false, partial EPUB progress entries without an
  /// xpath and remote unread resets are included as well.
  Future<List<int>> getOutdatedChapterIds({
    required int serverInstanceId,
    required int userId,
    int? seriesId,
    bool onlyMissing = false,
  }) async {
    final hasRemoteProgress = userChapters.remotePagesRead.isBiggerThanValue(0);
    final hasLocalProgress = readingProgress.pagesRead.isBiggerThanValue(0);
    final isMissingLocal = readingProgress.chapterId.isNull();
    final isLocalOutdated = readingProgress.lastModified.isSmallerThan(
      userChapters.remoteLastRead,
    );
    final hasOutdatedProgress =
        (hasRemoteProgress | hasLocalProgress) & isLocalOutdated;
    final isPartialEpubCandidate =
        chapters.format.equalsValue(.epub) &
        readingProgress.dirty.equals(false) &
        hasLocalProgress &
        readingProgress.pagesRead.isSmallerThan(chapters.pages) &
        readingProgress.bookScrollId.isNull();

    var condition = onlyMissing
        ? (hasRemoteProgress & isMissingLocal)
        : ((hasRemoteProgress & (isMissingLocal | isPartialEpubCandidate)) |
              hasOutdatedProgress);

    if (seriesId != null) {
      condition = condition & chapters.seriesId.equals(seriesId);
    }

    final q = selectOnly(chapters, distinct: true)
      ..addColumns([chapters.id])
      ..join([
        leftOuterJoin(
          readingProgress,
          readingProgress.serverInstanceId.equalsExp(
                chapters.serverInstanceId,
              ) &
              readingProgress.chapterId.equalsExp(chapters.id) &
              readingProgress.userId.equals(userId),
        ),
        leftOuterJoin(
          userChapters,
          userChapters.serverInstanceId.equalsExp(
                chapters.serverInstanceId,
              ) &
              userChapters.chapterId.equalsExp(chapters.id) &
              userChapters.userId.equals(userId),
        ),
      ])
      ..where(
        chapters.serverInstanceId.equals(serverInstanceId) &
            chapters.id.isInQuery(
              db.chaptersDao.visibleChapterIds(
                serverInstanceId: serverInstanceId,
                userId: userId,
              ),
            ) &
            condition,
      );

    return await q.map((row) => row.read(chapters.id)!).get();
  }

  /// Get last read date per series for all series that have progress entries
  Future<Map<int, DateTime>> getLastReadDatePerSeries({
    required int serverInstanceId,
    required int userId,
  }) async {
    final result =
        await (selectOnly(readingProgress)
              ..addColumns([
                readingProgress.seriesId,
                readingProgress.lastModified.max(),
              ])
              ..where(
                readingProgress.serverInstanceId.equals(serverInstanceId) &
                    readingProgress.userId.equals(userId),
              )
              ..groupBy([readingProgress.seriesId]))
            .get();

    return {
      for (final row in result)
        row.read(readingProgress.seriesId)!: row.read(
          readingProgress.lastModified.max(),
        )!,
    };
  }

  /// Upsert progress entry. Returns the inserted or updated entry
  Future<ReadingProgressData> upsertProgress(
    ReadingProgressCompanion entry, {
    required int serverInstanceId,
    required int userId,
  }) async {
    final scoped = entry.copyWith(
      serverInstanceId: Value(serverInstanceId),
      userId: Value(userId),
    );
    final progress = await into(readingProgress).insertReturning(
      scoped,
      onConflict: DoUpdate((old) => scoped),
    );

    await db.seriesDao.clearOnDeckRemovalForSeries(
      entry.seriesId.value,
      serverInstanceId: serverInstanceId,
      userId: userId,
    );

    return progress;
  }

  /// Merge a progress batch. Updates all entries that are last modified at the
  /// same time or before the existing dirty progress entry
  Future<List<ReadingProgressData>> mergeProgressBatch(
    Iterable<ReadingProgressCompanion> incomingList, {
    required int serverInstanceId,
    required int userId,
  }) async {
    final incoming = incomingList
        .map(
          (entry) => entry.copyWith(
            serverInstanceId: Value(serverInstanceId),
            userId: Value(userId),
          ),
        )
        .toList();
    final ids = incoming.map((p) => p.chapterId.value).toList();
    final localRecords = ids.isEmpty
        ? <ReadingProgressData>[]
        : await (select(readingProgress)..where(
                (f) =>
                    f.serverInstanceId.equals(serverInstanceId) &
                    f.userId.equals(userId) &
                    f.chapterId.isIn(ids),
              ))
              .get();
    final localMap = {
      for (var r in localRecords)
        (r.serverInstanceId, r.userId, r.chapterId): r,
    };

    final toUpdate = incoming.where((incoming) {
      final local =
          localMap[(
            serverInstanceId,
            userId,
            incoming.chapterId.value,
          )];

      return !_localWins(
        local: local,
        incoming: incoming,
      );
    }).toList();

    if (toUpdate.isNotEmpty) {
      await batch((b) {
        b.insertAllOnConflictUpdate(readingProgress, toUpdate);
      });

      await db.seriesDao.clearOnDeckRemovalForSeriesBatch(
        toUpdate.map((entry) => entry.seriesId.value),
        serverInstanceId: serverInstanceId,
        userId: userId,
      );
    }

    return await (select(readingProgress)..where(
          (f) =>
              f.serverInstanceId.equals(serverInstanceId) &
              f.userId.equals(userId) &
              f.dirty.equals(true),
        ))
        .get();
  }

  /// Clear dirty flag for all progress entries for the given [chapterIds]
  Future<void> clearDirtyFlags(
    Iterable<int> chapterIds, {
    required int serverInstanceId,
    required int userId,
  }) async {
    await (update(readingProgress)..where(
          (f) =>
              f.serverInstanceId.equals(serverInstanceId) &
              f.userId.equals(userId) &
              f.chapterId.isIn(chapterIds),
        ))
        .write(const ReadingProgressCompanion(dirty: Value(false)));
  }

  /// Watch previous chapter for chapter [chapterId]
  Stream<Chapter?> watchPrevChapter({
    required int serverInstanceId,
    required int userId,
    required int seriesId,
    required int chapterId,
    int? readingListId,
  }) {
    if (readingListId == null) {
      final sortOrderOfCurrent = _sortOrderOf(chapterId, serverInstanceId);
      final volumeSortKeyOfCurrent = _volumeSortKeyOf(
        chapterId,
        serverInstanceId,
      );
      final volumeSortKey = _volumeSortKey;
      final sameVolume = volumeSortKey.equalsExp(volumeSortKeyOfCurrent);

      final query =
          select(chapters).join([
              innerJoin(
                userChapters,
                userChapters.serverInstanceId.equalsExp(
                      chapters.serverInstanceId,
                    ) &
                    userChapters.chapterId.equalsExp(chapters.id),
              ),
              leftOuterJoin(
                volumes,
                volumes.serverInstanceId.equalsExp(
                      chapters.serverInstanceId,
                    ) &
                    volumes.id.equalsExp(chapters.volumeId),
              ),
            ])
            ..where(
              chapters.serverInstanceId.equals(serverInstanceId) &
                  userChapters.userId.equals(userId) &
                  chapters.id.isInQuery(
                    db.chaptersDao.visibleChapterIds(
                      serverInstanceId: serverInstanceId,
                      userId: userId,
                    ),
                  ) &
                  chapters.seriesId.equals(seriesId) &
                  (volumeSortKey.isSmallerThan(volumeSortKeyOfCurrent) |
                      (sameVolume &
                          chapters.sortOrder.isSmallerThan(
                            sortOrderOfCurrent,
                          ))),
            )
            ..orderBy([
              .desc(volumeSortKey),
              .desc(chapters.sortOrder),
            ])
            ..limit(1);

      return query.map((row) => row.readTable(chapters)).watchSingleOrNull();
    }

    final orderOfCurrentInList = subqueryExpression<int>(
      selectOnly(readingListsChapters)
        ..addColumns([
          readingListsChapters.order,
        ])
        ..where(
          readingListsChapters.serverInstanceId.equals(serverInstanceId) &
              readingListsChapters.readingListId.equals(readingListId) &
              readingListsChapters.chapterId.equals(chapterId),
        ),
    );

    final joinedQuery = select(chapters).join([
      innerJoin(
        readingListsChapters,
        readingListsChapters.serverInstanceId.equalsExp(
              chapters.serverInstanceId,
            ) &
            readingListsChapters.chapterId.equalsExp(chapters.id),
      ),
      innerJoin(
        userReadingLists,
        userReadingLists.serverInstanceId.equalsExp(
              readingListsChapters.serverInstanceId,
            ) &
            userReadingLists.readingListId.equalsExp(
              readingListsChapters.readingListId,
            ),
      ),
    ]);

    joinedQuery.where(
      chapters.serverInstanceId.equals(serverInstanceId) &
          readingListsChapters.serverInstanceId.equals(serverInstanceId) &
          readingListsChapters.readingListId.equals(readingListId) &
          userReadingLists.userId.equals(userId) &
          chapters.id.isInQuery(
            db.chaptersDao.visibleChapterIds(
              serverInstanceId: serverInstanceId,
              userId: userId,
            ),
          ) &
          readingListsChapters.order.isSmallerThan(orderOfCurrentInList),
    );

    joinedQuery.orderBy([OrderingTerm.desc(readingListsChapters.order)]);
    joinedQuery.limit(1);

    return joinedQuery
        .map((row) => row.readTable(chapters))
        .watchSingleOrNull();
  }

  /// Watch next chapter for chapter [chapterId]
  Stream<Chapter?> watchNextChapter({
    required int serverInstanceId,
    required int userId,
    required int seriesId,
    required int chapterId,
    int? readingListId,
  }) {
    if (readingListId == null) {
      final sortOrderOfCurrent = _sortOrderOf(chapterId, serverInstanceId);
      final volumeSortKeyOfCurrent = _volumeSortKeyOf(
        chapterId,
        serverInstanceId,
      );
      final volumeSortKey = _volumeSortKey;
      final sameVolume = volumeSortKey.equalsExp(volumeSortKeyOfCurrent);

      final query =
          select(chapters).join([
              innerJoin(
                userChapters,
                userChapters.serverInstanceId.equalsExp(
                      chapters.serverInstanceId,
                    ) &
                    userChapters.chapterId.equalsExp(chapters.id),
              ),
              leftOuterJoin(
                volumes,
                volumes.serverInstanceId.equalsExp(
                      chapters.serverInstanceId,
                    ) &
                    volumes.id.equalsExp(chapters.volumeId),
              ),
            ])
            ..where(
              chapters.serverInstanceId.equals(serverInstanceId) &
                  userChapters.userId.equals(userId) &
                  chapters.id.isInQuery(
                    db.chaptersDao.visibleChapterIds(
                      serverInstanceId: serverInstanceId,
                      userId: userId,
                    ),
                  ) &
                  chapters.seriesId.equals(seriesId) &
                  (volumeSortKey.isBiggerThan(volumeSortKeyOfCurrent) |
                      (sameVolume &
                          chapters.sortOrder.isBiggerThan(
                            sortOrderOfCurrent,
                          ))),
            )
            ..orderBy([
              .asc(volumeSortKey),
              .asc(chapters.sortOrder),
            ])
            ..limit(1);

      return query.map((row) => row.readTable(chapters)).watchSingleOrNull();
    }

    final orderOfCurrentInList = subqueryExpression<int>(
      selectOnly(readingListsChapters)
        ..addColumns([readingListsChapters.order])
        ..where(
          readingListsChapters.serverInstanceId.equals(serverInstanceId) &
              readingListsChapters.readingListId.equals(readingListId) &
              readingListsChapters.chapterId.equals(chapterId),
        ),
    );

    final joinedQuery = select(chapters).join([
      innerJoin(
        readingListsChapters,
        readingListsChapters.serverInstanceId.equalsExp(
              chapters.serverInstanceId,
            ) &
            readingListsChapters.chapterId.equalsExp(chapters.id),
      ),
      innerJoin(
        userReadingLists,
        userReadingLists.serverInstanceId.equalsExp(
              readingListsChapters.serverInstanceId,
            ) &
            userReadingLists.readingListId.equalsExp(
              readingListsChapters.readingListId,
            ),
      ),
    ]);

    joinedQuery.where(
      chapters.serverInstanceId.equals(serverInstanceId) &
          readingListsChapters.serverInstanceId.equals(serverInstanceId) &
          readingListsChapters.readingListId.equals(readingListId) &
          userReadingLists.userId.equals(userId) &
          chapters.id.isInQuery(
            db.chaptersDao.visibleChapterIds(
              serverInstanceId: serverInstanceId,
              userId: userId,
            ),
          ) &
          readingListsChapters.order.isBiggerThan(orderOfCurrentInList),
    );

    joinedQuery.orderBy([OrderingTerm.asc(readingListsChapters.order)]);
    joinedQuery.limit(1);

    return joinedQuery
        .map((row) => row.readTable(chapters))
        .watchSingleOrNull();
  }

  /// Mark all chapters for [seriesId] as [isRead]
  Future<void> markSeriesRead(
    int seriesId, {
    required bool isRead,
    required int serverInstanceId,
    required int userId,
  }) async {
    await transaction(() async {
      final query =
          (select(chapters)..where(
                (row) =>
                    row.serverInstanceId.equals(serverInstanceId) &
                    row.seriesId.equals(seriesId),
              ))
              .join([
                innerJoin(
                  series,
                  series.serverInstanceId.equalsExp(
                        chapters.serverInstanceId,
                      ) &
                      series.id.equalsExp(chapters.seriesId),
                ),
              ]);

      final progressBatch = (await query.get()).map((join) {
        final c = join.readTable(chapters);
        final s = join.readTable(series);

        return ReadingProgressCompanion(
          serverInstanceId: Value(serverInstanceId),
          userId: Value(userId),
          chapterId: Value(c.id),
          volumeId: Value(c.volumeId),
          seriesId: Value(s.id),
          libraryId: Value(s.libraryId),
          pagesRead: Value(isRead ? c.pages : 0),
          bookScrollId: const Value(null),
          lastModified: Value(DateTime.timestamp()),
          dirty: const Value(true),
        );
      });

      await batch((batch) {
        batch.insertAllOnConflictUpdate(readingProgress, progressBatch);
      });
    });
  }

  /// Mark all chapters for [volumeId] as [isRead]
  Future<void> markVolumeRead(
    int volumeId, {
    required bool isRead,
    required int serverInstanceId,
    required int userId,
  }) async {
    await transaction(() async {
      final query =
          (select(chapters)..where(
                (row) =>
                    row.serverInstanceId.equals(serverInstanceId) &
                    row.volumeId.equals(volumeId),
              ))
              .join([
                innerJoin(
                  series,
                  series.serverInstanceId.equalsExp(
                        chapters.serverInstanceId,
                      ) &
                      series.id.equalsExp(chapters.seriesId),
                ),
              ]);

      final progressBatch = (await query.get()).map((join) {
        final c = join.readTable(chapters);
        final s = join.readTable(series);

        return ReadingProgressCompanion(
          serverInstanceId: Value(serverInstanceId),
          userId: Value(userId),
          chapterId: Value(c.id),
          volumeId: Value(c.volumeId),
          seriesId: Value(s.id),
          libraryId: Value(s.libraryId),
          pagesRead: Value(isRead ? c.pages : 0),
          bookScrollId: const Value(null),
          lastModified: Value(DateTime.timestamp()),
          dirty: const Value(true),
        );
      });

      await batch((batch) {
        batch.insertAllOnConflictUpdate(readingProgress, progressBatch);
      });
    });
  }

  /// Mark chapter [chapterId] as [isRead]
  Future<void> markChapterRead(
    int chapterId, {
    required bool isRead,
    required int serverInstanceId,
    required int userId,
  }) async {
    await transaction(() async {
      final join =
          await (select(chapters)..where(
                (tbl) =>
                    tbl.serverInstanceId.equals(serverInstanceId) &
                    tbl.id.equals(chapterId),
              ))
              .join([
                innerJoin(
                  series,
                  series.serverInstanceId.equalsExp(
                        chapters.serverInstanceId,
                      ) &
                      series.id.equalsExp(chapters.seriesId),
                ),
              ])
              .getSingle();

      final c = join.readTable(chapters);
      final s = join.readTable(series);

      await into(readingProgress).insertOnConflictUpdate(
        ReadingProgressCompanion(
          serverInstanceId: Value(serverInstanceId),
          userId: Value(userId),
          chapterId: Value(c.id),
          volumeId: Value(c.volumeId),
          seriesId: Value(s.id),
          libraryId: Value(s.libraryId),
          pagesRead: Value(isRead ? c.pages : 0),
          bookScrollId: const Value(null),
          lastModified: Value(DateTime.timestamp()),
          dirty: const Value(true),
        ),
      );
    });
  }

  /// Progress data merge local wins condition
  static bool _localWins({
    ReadingProgressData? local,
    required ReadingProgressCompanion incoming,
  }) {
    return local != null &&
        local.dirty &&
        local.lastModified.isAfter(incoming.lastModified.value);
  }
}
