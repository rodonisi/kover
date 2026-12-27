import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/tables/chapters.dart';
import 'package:kover/database/tables/download.dart';
import 'package:kover/database/tables/series.dart';
import 'package:kover/models/enums/format.dart';
import 'package:rxdart/rxdart.dart';

part 'download_dao.g.dart';

@DriftAccessor(tables: [DownloadedPages, Chapters, Series])
class DownloadDao extends DatabaseAccessor<AppDatabase>
    with _$DownloadDaoMixin {
  DownloadDao(super.attachedDatabase);

  JoinedSelectStatement<HasResultSet, dynamic> _downloadedPagesForChapterQuery({
    required int serverInstanceId,
    required int chapterId,
  }) {
    final countColumn = downloadedPages.chapterId.count();
    return selectOnly(downloadedPages).join([
        leftOuterJoin(
          chapters,
          chapters.serverInstanceId.equalsExp(
                downloadedPages.serverInstanceId,
              ) &
              chapters.id.equalsExp(downloadedPages.chapterId),
        ),
      ])
      ..addColumns([countColumn, chapters.pages, chapters.format])
      ..where(
        downloadedPages.serverInstanceId.equals(serverInstanceId) &
            downloadedPages.chapterId.equals(chapterId),
      );
  }

  /// Returns whether ALL pages of a chapter [chapterId] are stored locally.
  SingleSelectable<bool> isChapterDownloaded({
    required int serverInstanceId,
    required int chapterId,
  }) {
    final countColumn = downloadedPages.chapterId.count();
    final query = _downloadedPagesForChapterQuery(
      serverInstanceId: serverInstanceId,
      chapterId: chapterId,
    );

    return query.map((row) {
      final downloaded = row.read(countColumn) ?? 0;
      final total = row.read(chapters.pages) ?? 0;
      final format = row.readWithConverter(chapters.format);

      return switch (format) {
        .pdf => downloaded > 0,
        _ => total > 0 && downloaded >= total,
      };
    });
  }

  /// Returns the page indices currently stored for chapter [chapterId].
  Future<Set<int>> downloadedPageNumbers({
    required int serverInstanceId,
    required int chapterId,
  }) async {
    final query = selectOnly(downloadedPages)
      ..addColumns([downloadedPages.page])
      ..where(
        downloadedPages.serverInstanceId.equals(serverInstanceId) &
            downloadedPages.chapterId.equals(chapterId),
      );

    final rows = await query.get();
    return rows.map((row) => row.read(downloadedPages.page)!).toSet();
  }

  /// Returns download progress percentage for chapter [chapterId].
  SingleSelectable<double> dowloadPercent({
    required int serverInstanceId,
    required int chapterId,
  }) {
    final countColumn = downloadedPages.chapterId.count();

    final query = _downloadedPagesForChapterQuery(
      serverInstanceId: serverInstanceId,
      chapterId: chapterId,
    );

    return query.map((row) {
      final downloaded = row.read(countColumn) ?? 0;
      final total = row.read(chapters.pages) ?? 0;
      final format = row.readWithConverter(chapters.format);

      return switch (format) {
        .pdf => downloaded > 0 ? 1.0 : 0.0,
        _ => total > 0 ? downloaded / total : 0.0,
      };
    });
  }

  /// Fetches a specific page entry by [chapterId] and [page] index.
  Selectable<DownloadedPage> getPage({
    required int serverInstanceId,
    required int chapterId,
    required int page,
  }) {
    return select(downloadedPages)..where(
      (f) =>
          f.serverInstanceId.equals(serverInstanceId) &
          f.chapterId.equals(chapterId) &
          f.page.equals(page),
    );
  }

  /// Persists a single page blob scoped to [serverInstanceId]. Replaces any
  /// existing entry for the same (serverInstanceId, chapterId, page) composite
  /// key.
  Future<void> insertPage(
    DownloadedPagesCompanion entry, {
    required int serverInstanceId,
  }) {
    return into(downloadedPages).insertOnConflictUpdate(
      entry.copyWith(serverInstanceId: Value(serverInstanceId)),
    );
  }

  /// Persists multiple page blobs scoped to [serverInstanceId]. Replaces
  /// existing entries for the same (serverInstanceId, chapterId, page)
  /// composite keys.
  Future<void> insertPagesBatch(
    Iterable<DownloadedPagesCompanion> entries, {
    required int serverInstanceId,
  }) async {
    final scoped = entries
        .map(
          (entry) => entry.copyWith(
            serverInstanceId: Value(serverInstanceId),
          ),
        )
        .toList();
    if (scoped.isEmpty) return;

    await batch((b) => b.insertAllOnConflictUpdate(downloadedPages, scoped));
  }

  /// Deletes all downloaded pages for a chapter.
  Future<void> deleteChapter({
    required int serverInstanceId,
    required int chapterId,
  }) async {
    await transaction(() async {
      await (delete(downloadedPages)..where(
            (f) =>
                f.serverInstanceId.equals(serverInstanceId) &
                f.chapterId.equals(chapterId),
          ))
          .go();
    });
  }

  Future<List<int>> deleteVolume({
    required int serverInstanceId,
    required int volumeId,
  }) => _deletePagesWhere(
    serverInstanceId: serverInstanceId,
    chapterFilter: chapters.volumeId.equals(volumeId),
  );

  Future<List<int>> deleteSeries({
    required int serverInstanceId,
    required int seriesId,
  }) => _deletePagesWhere(
    serverInstanceId: serverInstanceId,
    chapterFilter: chapters.seriesId.equals(seriesId),
  );

  Future<List<int>> _deletePagesWhere({
    required int serverInstanceId,
    required Expression<bool> chapterFilter,
  }) {
    return transaction(() async {
      final chapterIdsQuery = selectOnly(chapters)
        ..addColumns([chapters.id])
        ..where(
          chapters.serverInstanceId.equals(serverInstanceId) & chapterFilter,
        );
      final chapterIds = await chapterIdsQuery
          .map((row) => row.read(chapters.id)!)
          .get();

      await (delete(downloadedPages)..where(
            (tbl) =>
                tbl.serverInstanceId.equals(serverInstanceId) &
                tbl.chapterId.isInQuery(chapterIdsQuery),
          ))
          .go();

      return chapterIds;
    });
  }

  /// Reactively emits the percentage of downloaded pages for [volumeId]
  Stream<double> watchDownloadedProgressByVolume({
    required int serverInstanceId,
    required int volumeId,
  }) {
    final formatQuery = selectOnly(chapters)
      ..addColumns([chapters.format])
      ..where(
        chapters.serverInstanceId.equals(serverInstanceId) &
            chapters.volumeId.equals(volumeId),
      )
      ..limit(1);

    final totalPagesQuery = selectOnly(chapters)
      ..addColumns([chapters.pages.sum()])
      ..where(
        chapters.serverInstanceId.equals(serverInstanceId) &
            chapters.volumeId.equals(volumeId),
      );

    final totalVolumesQuerty = selectOnly(chapters)
      ..addColumns([chapters.id.count()])
      ..where(
        chapters.serverInstanceId.equals(serverInstanceId) &
            chapters.volumeId.equals(volumeId),
      );

    final downloadedCountQuery = selectOnly(downloadedPages)
      ..addColumns([downloadedPages.chapterId.count()])
      ..join([
        innerJoin(
          chapters,
          chapters.serverInstanceId.equalsExp(
                downloadedPages.serverInstanceId,
              ) &
              chapters.id.equalsExp(downloadedPages.chapterId),
        ),
      ])
      ..where(
        downloadedPages.serverInstanceId.equals(serverInstanceId) &
            chapters.serverInstanceId.equals(serverInstanceId) &
            chapters.volumeId.equals(volumeId),
      );

    return Rx.combineLatest4<Format?, int?, int?, int?, double>(
      formatQuery.watchSingle().map(
        (row) => row.readWithConverter(chapters.format),
      ),
      totalPagesQuery.watchSingle().map(
        (row) => row.read(chapters.pages.sum()),
      ),
      totalVolumesQuerty.watchSingle().map(
        (row) => row.read(chapters.id.count()),
      ),
      downloadedCountQuery.watchSingle().map(
        (row) => row.read(downloadedPages.chapterId.count()),
      ),
      (format, total, totalVolumes, downloaded) {
        final totalVal = switch (format) {
          .pdf => totalVolumes ?? 0,
          _ => total ?? 0,
        };
        final downloadedVal = downloaded ?? 0;
        if (totalVal == 0) return 0.0;
        return (downloadedVal / totalVal).clamp(0.0, 1.0);
      },
    );
  }

  /// Reactively emits the percentage of downloaded pages for [seriesId]
  Stream<double> watchDownloadedProgressBySeries({
    required int serverInstanceId,
    required int seriesId,
  }) {
    final formatQuery = selectOnly(series)
      ..addColumns([series.format])
      ..where(
        series.serverInstanceId.equals(serverInstanceId) &
            series.id.equals(seriesId),
      )
      ..limit(1);

    final totalPagesQuery = selectOnly(chapters)
      ..addColumns([chapters.pages.sum()])
      ..where(
        chapters.serverInstanceId.equals(serverInstanceId) &
            chapters.seriesId.equals(seriesId),
      );

    final totalChaptersQuery = selectOnly(chapters)
      ..addColumns([chapters.id.count()])
      ..where(
        chapters.serverInstanceId.equals(serverInstanceId) &
            chapters.seriesId.equals(seriesId),
      );

    final downloadedCountQuery = selectOnly(downloadedPages)
      ..addColumns([downloadedPages.chapterId.count()])
      ..join([
        innerJoin(
          chapters,
          chapters.serverInstanceId.equalsExp(
                downloadedPages.serverInstanceId,
              ) &
              chapters.id.equalsExp(downloadedPages.chapterId),
        ),
      ])
      ..where(
        downloadedPages.serverInstanceId.equals(serverInstanceId) &
            chapters.serverInstanceId.equals(serverInstanceId) &
            chapters.seriesId.equals(seriesId),
      );

    return Rx.combineLatest4<Format?, int?, int?, int?, double>(
      formatQuery.watchSingle().map(
        (row) => row.readWithConverter(series.format),
      ),
      totalPagesQuery.watchSingle().map(
        (row) => row.read(chapters.pages.sum()),
      ),
      totalChaptersQuery.watchSingle().map(
        (row) => row.read(chapters.id.count()),
      ),
      downloadedCountQuery.watchSingle().map(
        (row) => row.read(downloadedPages.chapterId.count()),
      ),
      (format, total, chaptersCount, downloaded) {
        final totalVal = switch (format) {
          .pdf => chaptersCount ?? 0,
          _ => total ?? 0,
        };
        final downloadedVal = downloaded ?? 0;
        if (totalVal == 0) return 0.0;
        return (downloadedVal / totalVal).clamp(0.0, 1.0);
      },
    );
  }
}
