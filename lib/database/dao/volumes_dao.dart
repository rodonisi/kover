import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/chapters_dao.dart';
import 'package:kover/database/dao/list_query_helpers.dart';
import 'package:kover/database/tables/chapters.dart';
import 'package:kover/database/tables/download.dart';
import 'package:kover/database/tables/libraries.dart';
import 'package:kover/database/tables/progress.dart';
import 'package:kover/database/tables/series.dart';
import 'package:kover/database/tables/user_chapters.dart';
import 'package:kover/database/tables/user_series.dart';
import 'package:kover/database/tables/volume_covers.dart';
import 'package:kover/database/tables/volumes.dart';
import 'package:kover/mapping/enums/sort_direction.dart';
import 'package:kover/models/enums/order_by_option.dart';
import 'package:kover/models/enums/sort_direction.dart';
import 'package:kover/utils/constants/data_constants.dart';

part 'volumes_dao.g.dart';

@DriftAccessor(
  tables: [
    Volumes,
    VolumeCovers,
    Chapters,
    ReadingProgress,
    Series,
    Libraries,
    DownloadedPages,
    UserSeries,
    UserChapters,
  ],
)
class VolumesDao extends DatabaseAccessor<AppDatabase> with _$VolumesDaoMixin {
  VolumesDao(super.attachedDatabase);

  /// Whether volume has at least one page stored locally.
  Expression<bool> _hasDownloads(int serverInstanceId) => volumes.id.isInQuery(
    selectOnly(chapters)
      ..addColumns([chapters.volumeId])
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

  /// Get a [SingleOrNullSelectable] for volume [volumeId] with its chapters
  Selectable<VolumeWithRelations> volume(
    int volumeId, {
    required int serverInstanceId,
    required int userId,
  }) {
    final query =
        select(volumes).join([
          innerJoin(
            series,
            series.serverInstanceId.equalsExp(volumes.serverInstanceId) &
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
        );

    return query.map((row) => row.readTable(volumes)).asyncMap((volume) async {
      final chapterList =
          await (select(chapters)
                ..where(
                  (t) =>
                      t.serverInstanceId.equals(serverInstanceId) &
                      t.volumeId.equals(volumeId) &
                      t.id.isInQuery(
                        db.chaptersDao.visibleChapterIds(
                          serverInstanceId: serverInstanceId,
                          userId: userId,
                        ),
                      ),
                )
                ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
              .get();

      return VolumeWithRelations(
        volume: volume,
        chapters: chapterList,
      );
    });
  }

  /// Search volumes by [query]. Optionally filter by [seriesId]
  Future<List<Volume>> searchVolumes(
    String query, {
    required int serverInstanceId,
    required int userId,
    int? seriesId,
  }) async {
    if (query.trim().isEmpty) return [];

    final matchesSearch = matchesTokensWithParent(
      query,
      volumes.name.contains,
      (token) => db.seriesDao.matchesSeriesToken(
        token,
        serverInstanceId: serverInstanceId,
      ),
    );

    final q =
        select(volumes).join([
          innerJoin(
            series,
            series.serverInstanceId.equalsExp(volumes.serverInstanceId) &
                series.id.equalsExp(volumes.seriesId),
          ),
          innerJoin(
            libraries,
            libraries.serverInstanceId.equalsExp(series.serverInstanceId) &
                libraries.id.equalsExp(series.libraryId),
          ),
        ])..where(
          volumes.serverInstanceId.equals(serverInstanceId) &
              series.id.isInQuery(
                db.seriesDao.visibleSeriesIds(
                  serverInstanceId: serverInstanceId,
                  userId: userId,
                ),
              ) &
              libraries.includeInSearch.equals(true) &
              matchesSearch,
        );

    if (seriesId != null) {
      q.where(volumes.seriesId.equals(seriesId));
    }

    q.where(
      volumes.minNumber.isBiggerThanValue(
            DataConstants.singleVolumeChapterMinNumber,
          ) &
          volumes.maxNumber.isSmallerThanValue(
            DataConstants.specialVolumeNumber,
          ),
    );

    q.orderBy([
      .asc(volumes.minNumber),
      .asc(volumes.name),
    ]);

    return await q.map((row) => row.readTable(volumes)).get();
  }

  /// Watch pages read for volume [volumeId]
  Stream<int?> watchPagesRead({
    required int serverInstanceId,
    required int userId,
    required int volumeId,
  }) {
    final pagesReadSum = readingProgress.pagesRead.sum();

    final query = selectOnly(readingProgress)
      ..addColumns([pagesReadSum])
      ..where(
        readingProgress.serverInstanceId.equals(serverInstanceId) &
            readingProgress.userId.equals(userId) &
            readingProgress.volumeId.equals(volumeId),
      )
      ..groupBy([readingProgress.volumeId]);

    return query.watchSingleOrNull().map((row) => row?.read(pagesReadSum));
  }

  /// Watch volumes for series [seriesId], optionally filtering by [query]
  /// (volume name), excluding fully read volumes when [hideRead] is true, and
  /// excluding volumes without any downloaded page when [downloadedOnly] is
  /// true.
  MultiSelectable<Volume> watchVolumes({
    required int serverInstanceId,
    required int userId,
    required int seriesId,
    bool hideRead = false,
    bool downloadedOnly = false,
    String query = '',
    OrderedSortOption orderBy = .sortOrder,
    SortDirection direction = .ascending,
  }) {
    final pagesReadSum = readingProgress.pagesRead.sum();
    final totalPages = chapters.pages.sum();
    final progress = progressRatio(pagesReadSum, totalPages);

    final q = select(volumes).join([
      innerJoin(
        series,
        series.serverInstanceId.equalsExp(volumes.serverInstanceId) &
            series.id.equalsExp(volumes.seriesId),
      ),
      leftOuterJoin(
        chapters,
        chapters.serverInstanceId.equalsExp(volumes.serverInstanceId) &
            chapters.volumeId.equalsExp(volumes.id) &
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
    ]);

    q.where(
      volumes.serverInstanceId.equals(serverInstanceId) &
          volumes.seriesId.equals(seriesId) &
          series.id.isInQuery(
            db.seriesDao.visibleSeriesIds(
              serverInstanceId: serverInstanceId,
              userId: userId,
            ),
          ) &
          volumes.minNumber.isBiggerThanValue(
            DataConstants.singleVolumeChapterMinNumber,
          ) &
          volumes.maxNumber.isSmallerThanValue(
            DataConstants.specialVolumeNumber,
          ),
    );

    if (query.isNotEmpty) {
      q.where(matchesAllTokens(query, volumes.name.contains));
    }

    if (downloadedOnly) {
      q.where(_hasDownloads(serverInstanceId));
    }

    q
      ..orderBy([
        OrderingTerm(
          expression: switch (orderBy) {
            .sortOrder => volumes.minNumber,
            .name => volumes.name,
            .progress => progress,
            .lastRead => readingProgress.lastModified.max(),
            .dateAdded => volumes.created,
            .dateUpdated => volumes.lastModified,
          },
          mode: direction.toOrderingMode(),
        ),
      ])
      ..groupBy(
        [volumes.id],
        having: hideRead ? hasUnreadProgress(pagesReadSum, totalPages) : null,
      );

    return q.map((row) => row.readTable(volumes));
  }

  /// Get [SingleOrNullSelectable] cover for volume [volumeId]. If no cover is present, returns null.
  Selectable<VolumeCover> volumeCover({
    required int serverInstanceId,
    required int volumeId,
  }) {
    return select(volumeCovers)..where(
      (f) =>
          f.serverInstanceId.equals(serverInstanceId) &
          f.volumeId.equals(volumeId),
    );
  }

  /// Get all volume ids missing a cover
  Future<List<int>> getMissingCovers({required int serverInstanceId}) async {
    final query = select(volumes).join([
      leftOuterJoin(
        volumeCovers,
        volumeCovers.serverInstanceId.equalsExp(
              volumes.serverInstanceId,
            ) &
            volumeCovers.volumeId.equalsExp(volumes.id),
      ),
    ])..where(volumes.serverInstanceId.equals(serverInstanceId));

    query.where(volumeCovers.volumeId.isNull());

    return await query.map((row) => row.readTable(volumes).id).get();
  }

  /// Upsert a volume cover
  Future<void> upsertVolumeCover(
    VolumeCoversCompanion cover, {
    required int serverInstanceId,
  }) async {
    await into(volumeCovers).insertOnConflictUpdate(
      cover.copyWith(serverInstanceId: Value(serverInstanceId)),
    );
  }

  /// Upsert multiple volume covers in a single batch to avoid per-insert
  /// [notifyUpdates] cascades that can block the main thread.
  Future<void> upsertVolumeCoversBatch(
    Iterable<VolumeCoversCompanion> covers, {
    required int serverInstanceId,
  }) async {
    final scoped = covers
        .map(
          (cover) => cover.copyWith(
            serverInstanceId: Value(serverInstanceId),
          ),
        )
        .toList();
    if (scoped.isEmpty) return;

    await batch((b) => b.insertAllOnConflictUpdate(volumeCovers, scoped));
  }
}

class VolumeWithRelations {
  final Volume volume;
  final List<Chapter> chapters;

  const VolumeWithRelations({required this.volume, required this.chapters});
}

class const VolumeWithChaptersCompanion({
  required final VolumesCompanion volume,
  required final Iterable<ChapterWithRelationsCompanion> chapters,
});
