import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/tables/chapters.dart';
import 'package:kover/database/tables/on_deck_removal.dart';
import 'package:kover/database/tables/progress.dart';
import 'package:kover/database/tables/reading_lists.dart';
import 'package:kover/database/tables/series.dart';
import 'package:kover/database/tables/volumes.dart';
import 'package:kover/utils/constants/data_constants.dart';
import 'package:rxdart/rxdart.dart';

part 'reader_dao.g.dart';

@DriftAccessor(
  tables: [
    Series,
    Volumes,
    Chapters,
    ReadingProgress,
    ReadingListsChapters,
    OnDeckRemoval,
  ],
)
class ReaderDao extends DatabaseAccessor<AppDatabase> with _$ReaderDaoMixin {
  // Sort keys for loose-leaf and special volumes (Kavita encodes them as
  // -100000 and 100000 respectively).
  static const double _looseVolumeSortKey = 99999;
  static const double _specialVolumeSortKey = 100000;

  ReaderDao(super.attachedDatabase);

  /// Volume sort key placing numbered volumes before loose-leaf chapters,
  /// with specials last.
  Expression<double> get _volumeSortKey => CaseWhenExpression<double>(
    cases: [
      CaseWhen(
        chapters.isSpecial,
        then: const Constant(_specialVolumeSortKey),
      ),
      CaseWhen(
        volumes.minNumber.isSmallerOrEqualValue(
          DataConstants.singleVolumeChapterMinNumber,
        ),
        then: const Constant(_looseVolumeSortKey),
      ),
    ],
    orElse: coalesce([
      volumes.minNumber,
      const Constant(_looseVolumeSortKey),
    ]),
  );

  Expression<double> _sortOrderOf(int chapterId) => subqueryExpression<double>(
    selectOnly(chapters)
      ..addColumns([chapters.sortOrder])
      ..where(chapters.id.equals(chapterId)),
  );

  Expression<double> _volumeSortKeyOf(int chapterId) =>
      subqueryExpression<double>(
        selectOnly(chapters).join([
            leftOuterJoin(volumes, volumes.id.equalsExp(chapters.volumeId)),
          ])
          ..addColumns([_volumeSortKey])
          ..where(chapters.id.equals(chapterId)),
      );

  JoinedSelectStatement<HasResultSet, dynamic> _chaptersWithProgressQuery({
    required int seriesId,
    int? volumeId,
  }) {
    final query = select(chapters).join([
      leftOuterJoin(
        readingProgress,
        readingProgress.chapterId.equalsExp(chapters.id),
      ),
      leftOuterJoin(
        volumes,
        volumes.id.equalsExp(chapters.volumeId),
      ),
    ])..where(chapters.seriesId.equals(seriesId));

    if (volumeId == null) return query;

    return query..where(chapters.volumeId.equals(volumeId));
  }

  /// Base continue point query
  JoinedSelectStatement<HasResultSet, dynamic> _continuePointQuery({
    required int seriesId,
    int? volumeId,
  }) {
    return _chaptersWithProgressQuery(seriesId: seriesId, volumeId: volumeId)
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
    required int readingListId,
  }) {
    return select(chapters).join([
        innerJoin(
          readingListsChapters,
          readingListsChapters.chapterId.equalsExp(chapters.id),
        ),
        leftOuterJoin(
          readingProgress,
          readingProgress.chapterId.equalsExp(chapters.id),
        ),
      ])
      ..where(readingListsChapters.readingListId.equals(readingListId))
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
  Selectable<Chapter> continuePoint({required int seriesId}) {
    return _continuePointQuery(
      seriesId: seriesId,
    ).map((row) => row.readTable(chapters));
  }

  /// Stream of continue point for volume [volumeId]
  Stream<Chapter> watchVolumeContinuePoint({required int volumeId}) {
    return managers.volumes
        .filter((f) => f.id(volumeId))
        .watchSingleOrNull()
        .switchMap((volume) {
          if (volume == null) return const Stream.empty();
          return _continuePointQuery(
            seriesId: volume.seriesId,
            volumeId: volumeId,
          ).map((row) => row.readTable(chapters)).watchSingle();
        });
  }

  /// Watch continue point for reading list [readingListId]
  Stream<Chapter> watchReadingListContinuePoint({required int readingListId}) {
    final query = _readingListContinuePointQuery(readingListId: readingListId);
    return query
        .map((row) => row.readTable(chapters))
        .watchSingleOrNull()
        .whereNotNull();
  }

  /// Watch progress percent for continue point of reading list [readingListId]
  Stream<double> watchReadingListContinuePointProgress({
    required int readingListId,
  }) {
    final query = _readingListContinuePointQuery(readingListId: readingListId);
    return query.watchSingleOrNull().map((row) {
      if (row == null) return 0.0;
      final chapter = row.readTable(chapters);
      final progress = row.readTableOrNull(readingProgress);
      if (progress == null || chapter.pages == 0) return 0.0;
      return progress.pagesRead / chapter.pages;
    });
  }

  /// Watch progress percent for continue point of series [seriesId]
  Stream<double> watchContinuePointProgress({required int seriesId}) {
    return _continuePointQuery(seriesId: seriesId).watchSingleOrNull().map((
      row,
    ) {
      if (row == null) return 0.0;
      final chapter = row.readTable(chapters);
      final progress = row.readTableOrNull(readingProgress);
      if (progress == null || chapter.pages == 0) return 0.0;
      return progress.pagesRead / chapter.pages;
    });
  }

  /// Get progress for chapter [chapterId]
  Future<ReadingProgressData?> getProgress(int chapterId) {
    return (select(
      readingProgress,
    )..where((row) => row.chapterId.equals(chapterId))).getSingleOrNull();
  }

  /// Get ids of chapters in [seriesId] that are not fully read.
  Future<List<int>> unreadChapterIds({required int seriesId}) async {
    final query = selectOnly(chapters)
      ..addColumns([chapters.id])
      ..join([
        leftOuterJoin(
          readingProgress,
          readingProgress.chapterId.equalsExp(chapters.id),
        ),
      ])
      ..where(
        chapters.seriesId.equals(seriesId) &
            (readingProgress.chapterId.isNull() |
                readingProgress.pagesRead.isSmallerThan(chapters.pages)),
      );

    return query.map((row) => row.read(chapters.id)!).get();
  }

  /// Get all dirty progress entries
  Future<List<ReadingProgressData>> getDirtyProgress() async {
    return await managers.readingProgress.filter((f) => f.dirty(true)).get();
  }

  /// Get all chapter ids with outdated progress. Optionally restrict to series
  /// [seriesId] and/or chapters that have never been fetched locally
  /// ([onlyMissing]).
  ///
  /// When [onlyMissing] is false, partial EPUB progress entries without an
  /// xpath and remote unread resets are included as well.
  Future<List<int>> getOutdatedChapterIds({
    int? seriesId,
    bool onlyMissing = false,
  }) async {
    final hasRemoteProgress = chapters.remotePagesRead.isBiggerThanValue(0);
    final hasLocalProgress = readingProgress.pagesRead.isBiggerThanValue(0);
    final isMissingLocal = readingProgress.chapterId.isNull();
    final isLocalOutdated = readingProgress.lastModified.isSmallerThan(
      chapters.remoteLastRead,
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
          readingProgress.chapterId.equalsExp(chapters.id),
        ),
      ])
      ..where(condition);

    return await q.map((row) => row.read(chapters.id)!).get();
  }

  /// Get last read date per series for all series that have progress entries
  Future<Map<int, DateTime>> getLastReadDatePerSeries() async {
    final result =
        await (selectOnly(readingProgress)
              ..addColumns([
                readingProgress.seriesId,
                readingProgress.lastModified.max(),
              ])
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
    ReadingProgressCompanion entry,
  ) async {
    final progress =
        await into(
          readingProgress,
        ).insertReturning(
          entry,
          onConflict: DoUpdate((old) => entry),
        );

    await db.seriesDao.clearOnDeckRemovalForSeries(entry.seriesId.value);

    return progress;
  }

  /// Merge a progress batch. Updates all entries that are last modified at the
  /// same time or before the existing dirty progress entry. Entries without
  /// valid parent references are ignored.
  Future<List<ReadingProgressData>> mergeProgressBatch(
    Iterable<ReadingProgressCompanion> incomingList,
  ) async {
    final incoming = incomingList.where(_hasValidReferences).toList();
    final ids = incoming.map((p) => p.chapterId.value).toList();
    final localRecords = ids.isEmpty
        ? <ReadingProgressData>[]
        : await managers.readingProgress
              .filter((f) => f.chapterId.id.isIn(ids))
              .get();
    final localMap = {for (var r in localRecords) r.chapterId: r};

    final toUpdate = incoming.where((incoming) {
      final local = localMap[incoming.chapterId.value];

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
      );
    }

    return await managers.readingProgress
        .filter((f) => f.dirty.equals(true))
        .get();
  }

  /// Clear dirty flag for all progress entries for the given [chapterIds]
  Future<void> clearDirtyFlags(Iterable<int> chapterIds) async {
    await managers.readingProgress
        .filter((f) => f.chapterId.id.isIn(chapterIds))
        .update((u) => u(dirty: const Value(false)));
  }

  /// Watch previous chapter for chapter [chapterId]
  Stream<Chapter?> watchPrevChapter({
    required int seriesId,
    required int chapterId,
    int? readingListId,
  }) {
    if (readingListId == null) {
      final sortOrderOfCurrent = _sortOrderOf(chapterId);
      final volumeSortKeyOfCurrent = _volumeSortKeyOf(chapterId);
      final volumeSortKey = _volumeSortKey;
      final sameVolume = volumeSortKey.equalsExp(volumeSortKeyOfCurrent);

      final query =
          select(chapters).join([
              leftOuterJoin(volumes, volumes.id.equalsExp(chapters.volumeId)),
            ])
            ..where(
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
          readingListsChapters.readingListId.equals(readingListId) &
              readingListsChapters.chapterId.equals(chapterId),
        ),
    );

    final joinedQuery = select(chapters).join([
      innerJoin(
        readingListsChapters,
        readingListsChapters.chapterId.equalsExp(chapters.id),
      ),
    ]);

    joinedQuery.where(
      readingListsChapters.readingListId.equals(readingListId) &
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
    required int seriesId,
    required int chapterId,
    int? readingListId,
  }) {
    if (readingListId == null) {
      final sortOrderOfCurrent = _sortOrderOf(chapterId);
      final volumeSortKeyOfCurrent = _volumeSortKeyOf(chapterId);
      final volumeSortKey = _volumeSortKey;
      final sameVolume = volumeSortKey.equalsExp(volumeSortKeyOfCurrent);

      final query =
          select(chapters).join([
              leftOuterJoin(volumes, volumes.id.equalsExp(chapters.volumeId)),
            ])
            ..where(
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
          readingListsChapters.readingListId.equals(readingListId) &
              readingListsChapters.chapterId.equals(chapterId),
        ),
    );

    final joinedQuery = select(chapters).join([
      innerJoin(
        readingListsChapters,
        readingListsChapters.chapterId.equalsExp(chapters.id),
      ),
    ]);

    joinedQuery.where(
      readingListsChapters.readingListId.equals(readingListId) &
          readingListsChapters.order.isBiggerThan(orderOfCurrentInList),
    );

    joinedQuery.orderBy([OrderingTerm.asc(readingListsChapters.order)]);
    joinedQuery.limit(1);

    return joinedQuery
        .map((row) => row.readTable(chapters))
        .watchSingleOrNull();
  }

  /// Mark all chapters for [seriesId] as [isRead]
  Future<void> markSeriesRead(int seriesId, {required bool isRead}) async {
    await transaction(() async {
      final query =
          (select(
            chapters,
          )..where((row) => row.seriesId.equals(seriesId))).join([
            innerJoin(series, series.id.equalsExp(chapters.seriesId)),
          ]);

      final progressBatch = (await query.get()).map((join) {
        final c = join.readTable(chapters);
        final s = join.readTable(series);

        return ReadingProgressCompanion(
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
  }) async {
    await transaction(() async {
      final query =
          (select(
                chapters,
              )..where(
                (row) => row.volumeId.equals(volumeId),
              ))
              .join([
                innerJoin(series, series.id.equalsExp(chapters.seriesId)),
              ]);

      final progressBatch = (await query.get()).map((join) {
        final c = join.readTable(chapters);
        final s = join.readTable(series);

        return ReadingProgressCompanion(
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
  Future<void> markChapterRead(int chapterId, {required bool isRead}) async {
    await transaction(() async {
      final join =
          await (select(
            chapters,
          )..where((tbl) => tbl.id.equals(chapterId))).join([
            innerJoin(series, series.id.equalsExp(chapters.seriesId)),
          ]).getSingle();

      final c = join.readTable(chapters);
      final s = join.readTable(series);

      await into(
        readingProgress,
      ).insertOnConflictUpdate(
        ReadingProgressCompanion(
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

  static bool _hasValidReferences(ReadingProgressCompanion progress) {
    return progress.volumeId.present &&
        progress.volumeId.value > 0 &&
        progress.seriesId.present &&
        progress.seriesId.value > 0 &&
        progress.libraryId.present &&
        progress.libraryId.value > 0;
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
