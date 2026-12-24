import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/chapters_dao.dart';
import 'package:kover/database/dao/list_query_helpers.dart';
import 'package:kover/database/dao/volumes_dao.dart';
import 'package:kover/database/tables/bookmarks.dart';
import 'package:kover/database/tables/chapter_genres.dart';
import 'package:kover/database/tables/chapter_people_roles.dart';
import 'package:kover/database/tables/chapter_tags.dart';
import 'package:kover/database/tables/chapters.dart';
import 'package:kover/database/tables/download.dart';
import 'package:kover/database/tables/genres.dart';
import 'package:kover/database/tables/libraries.dart';
import 'package:kover/database/tables/on_deck_removal.dart';
import 'package:kover/database/tables/people.dart';
import 'package:kover/database/tables/progress.dart';
import 'package:kover/database/tables/series.dart';
import 'package:kover/database/tables/series_covers.dart';
import 'package:kover/database/tables/series_metadata.dart';
import 'package:kover/database/tables/tags.dart';
import 'package:kover/database/tables/user_settings.dart';
import 'package:kover/database/tables/volumes.dart';
import 'package:kover/database/tables/want_to_read.dart';
import 'package:kover/mapping/enums/sort_direction.dart';
import 'package:kover/models/enums/sort_direction.dart';
import 'package:kover/models/enums/order_by_option.dart';
import 'package:kover/utils/chunked_operation.dart';
import 'package:kover/utils/constants/data_constants.dart';
import 'package:rxdart/rxdart.dart';

part 'series_dao.g.dart';

@DriftAccessor(
  tables: [
    Series,
    SeriesCovers,
    Volumes,
    Chapters,
    ReadingProgress,
    WantToRead,
    UserSettings,
    Libraries,
    OnDeckRemoval,
    People,
    Genres,
    Tags,
    ChapterPeopleRoles,
    ChapterGenres,
    ChapterTags,
    DownloadedPages,
    Bookmarks,
  ],
)
class SeriesDao extends DatabaseAccessor<AppDatabase> with _$SeriesDaoMixin {
  SeriesDao(super.attachedDatabase, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  Expression<bool> get _hasUnreadProgress =>
      hasUnreadProgress(readingProgress.pagesRead.sum(), series.pages);

  Expression<int> get _onDeckPagesRead => readingProgress.pagesRead.sum();

  Expression<DateTime> get _onDeckLastRead =>
      readingProgress.lastModified.max();

  /// Whether series has at least one page stored locally.
  Expression<bool> get _hasDownloads => series.id.isInQuery(
    selectOnly(chapters)
      ..addColumns([chapters.seriesId])
      ..join([
        innerJoin(
          downloadedPages,
          downloadedPages.chapterId.equalsExp(chapters.id),
        ),
      ]),
  );

  /// Whether series has at least one non-removed bookmark on an image chapter.
  Expression<bool> get _hasBookmarks => series.id.isInQuery(
    selectOnly(chapters)
      ..addColumns([chapters.seriesId])
      ..join([
        innerJoin(db.bookmarks, db.bookmarks.chapterId.equalsExp(chapters.id)),
      ])
      ..where(
        db.bookmarks.removed.equals(false) &
            isBookmarkableChapterFormat(chapters.format),
      ),
  );

  Expression<double> get _progressRatio =>
      progressRatio(readingProgress.pagesRead.sum(), series.pages);

  OrderingTerm _orderingTerm(UnorderedSortOption column, OrderingMode mode) {
    return switch (column) {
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

  Iterable<GeneratedColumn<String>> get _titleColumns => [
    series.name,
    series.sortName,
    series.localizedName,
    series.originalName,
  ];

  BaseSelectStatement _matchingPersonIds(String token) {
    final aliasToken = token.replaceAll(RegExp(r'[\[\]",]'), '');
    final match = aliasToken.isEmpty
        ? people.name.contains(token)
        : people.name.contains(token) |
              people.aliases.cast<String>().contains(aliasToken);
    return selectOnly(people)
      ..addColumns([people.id])
      ..where(match);
  }

  BaseSelectStatement _matchingGenreIds(String token) => selectOnly(genres)
    ..addColumns([genres.id])
    ..where(genres.label.contains(token));

  BaseSelectStatement _matchingTagIds(String token) => selectOnly(tags)
    ..addColumns([tags.id])
    ..where(tags.label.contains(token));

  /// Match series title or metadata columns for a single [token].
  Expression<bool> matchesSeriesToken(String token) {
    final metadataMatch =
        db.seriesMetadata.id.isInQuery(
          selectOnly(db.seriesPeopleRoles)
            ..addColumns([db.seriesPeopleRoles.seriesMetadataId])
            ..where(
              db.seriesPeopleRoles.personId.isInQuery(
                _matchingPersonIds(token),
              ),
            ),
        ) |
        db.seriesMetadata.id.isInQuery(
          selectOnly(db.seriesGenres)
            ..addColumns([db.seriesGenres.seriesMetadataId])
            ..where(
              db.seriesGenres.genreId.isInQuery(_matchingGenreIds(token)),
            ),
        ) |
        db.seriesMetadata.id.isInQuery(
          selectOnly(db.seriesTags)
            ..addColumns([db.seriesTags.seriesMetadataId])
            ..where(db.seriesTags.tagId.isInQuery(_matchingTagIds(token))),
        );

    return containsAny(token, _titleColumns) |
        series.id.isInQuery(
          selectOnly(db.seriesMetadata)
            ..addColumns([db.seriesMetadata.seriesId])
            ..where(metadataMatch),
        );
  }

  /// Match series title or metadata columns across all tokens in [query].
  Expression<bool> matchesSeriesQuery(String query) =>
      matchesAllTokens(query, matchesSeriesToken);

  /// Get series by [seriesId]
  Future<SeriesData> getSeries(int seriesId) async {
    return await managers.series.filter((s) => s.id(seriesId)).getSingle();
  }

  /// Watch series [seriesId]
  Stream<SeriesData?> watchSeries(int seriesId) {
    return managers.series
        .filter((s) => s.id(seriesId))
        .watchSingleOrNull(distinct: true);
  }

  /// Search series by [query].
  Future<List<SeriesData>> searchSeries(String query) async {
    if (query.trim().isEmpty) return [];

    final titleRank = titleMatchRank(query, _titleColumns);

    final q =
        select(series).join([
            innerJoin(libraries, libraries.id.equalsExp(series.libraryId)),
          ])
          ..where(
            libraries.includeInSearch.equals(true) & matchesSeriesQuery(query),
          )
          ..orderBy([
            .asc(titleRank),
            .asc(series.sortName),
          ]);

    return await q.map((row) => row.readTable(series)).get();
  }

  /// Filter series by [query]. Optionally filter by [libraryId]
  Future<List<SeriesData>> filterSeries(
    String query, {
    int? libraryId,
    int? collectionId,
    UnorderedSortOption orderBy = .name,
    SortDirection direction = .ascending,
    bool hideRead = false,
    bool downloadedOnly = false,
    bool bookmarkedOnly = false,
  }) async {
    final q = select(series).join([
      leftOuterJoin(
        readingProgress,
        readingProgress.seriesId.equalsExp(series.id),
      ),
    ]);

    if (query.isNotEmpty) {
      q.where(matchesSeriesQuery(query));
    }

    if (libraryId != null) {
      q.where(series.libraryId.equals(libraryId));
    }

    if (collectionId != null) {
      q.where(
        series.id.isInQuery(
          selectOnly(db.collectionSeries)
            ..addColumns([db.collectionSeries.seriesId])
            ..where(db.collectionSeries.collectionId.equals(collectionId)),
        ),
      );
    }

    if (downloadedOnly) {
      q.where(_hasDownloads);
    }

    if (bookmarkedOnly) {
      q.where(_hasBookmarks);
    }

    final mode = direction.toOrderingMode();

    q
      ..orderBy([_orderingTerm(orderBy, mode)])
      ..groupBy(
        [series.id],
        having: hideRead ? _hasUnreadProgress : null,
      );

    return await q.map((result) => result.readTable(series)).get();
  }

  /// Watch series for chapter [chapterId]. Emits null when the chapter does not exist
  Stream<SeriesData?> watchSeriesForChapter(int chapterId) {
    return managers.chapters
        .withReferences()
        .filter((f) => f.id(chapterId))
        .asyncMap((res) async {
          final (_, refs) = res;
          return await refs.seriesId.getSingle(distinct: true);
        })
        .watchSingleOrNull();
  }

  /// Get [SingleOrNullSelectable] cover for series [seriesId]
  SingleOrNullSelectable<SeriesCover?> seriesCover({required int seriesId}) {
    return managers.seriesCovers.filter((f) => f.seriesId.id(seriesId));
  }

  /// Watch series details for series [seriesId]
  Stream<SeriesDetailWithRelations> watchSeriesDetail(int seriesId) {
    final volumesStream = managers.volumes
        .filter((f) => f.seriesId.id(seriesId))
        .orderBy((o) => o.minNumber.asc() & o.maxNumber.asc())
        .withReferences((fetch) => fetch(chaptersRefs: true))
        .map(
          (m) {
            final chapters = m.$2.chaptersRefs.prefetchedData ?? [];
            chapters.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

            return VolumeWithRelations(volume: m.$1, chapters: chapters);
          },
        )
        .watch()
        .map(
          (volumes) => volumes
              .where(
                (v) => DataConstants.isVisibleVolume(
                  minNumber: v.volume.minNumber,
                  maxNumber: v.volume.maxNumber,
                ),
              )
              .toList(),
        );

    final baseChaptersManager = managers.chapters
        .filter((f) => f.seriesId.id(seriesId))
        .orderBy(
          (o) => o.volumeId.minNumber.asc() & o.sortOrder.asc(),
        );

    final chaptersStream = baseChaptersManager
        .filter(
          (f) => f.minNumber.isBiggerThan(
            DataConstants.singleVolumeChapterMinNumber,
          ),
        )
        .watch();

    final specialsStream = baseChaptersManager
        .filter((f) => f.isSpecial.equals(true))
        .watch();

    final storylineStream = baseChaptersManager
        .filter((f) => f.isStoryline.equals(true))
        .watch();

    return Rx.combineLatest4(
      volumesStream,
      chaptersStream,
      specialsStream,
      storylineStream,
      (vList, cList, sList, slList) => SeriesDetailWithRelations(
        volumes: vList,
        chapters: cList,
        storylineChapters: slList,
        specials: sList,
      ),
    );
  }

  /// Watch pages read for series [seriesId]
  Stream<int?> watchPagesRead({required int seriesId}) {
    final pagesReadSum = readingProgress.pagesRead.sum();

    final query = selectOnly(readingProgress)
      ..addColumns([pagesReadSum])
      ..where(readingProgress.seriesId.equals(seriesId))
      ..groupBy([readingProgress.seriesId]);

    return query.watchSingleOrNull().map((row) => row?.read(pagesReadSum));
  }

  /// Get all series stored in the database, optionally filtering by [libraryId]
  MultiSelectable<SeriesData> allSeries({
    int? libraryId,
    int? collectionId,
    UnorderedSortOption orderBy = .name,
    SortDirection direction = .ascending,
    bool hideRead = false,
    bool downloadedOnly = false,
    bool bookmarkedOnly = false,
  }) {
    final query = select(series).join([
      leftOuterJoin(
        readingProgress,
        readingProgress.seriesId.equalsExp(series.id),
      ),
    ]);

    if (libraryId != null) {
      query.where(series.libraryId.equals(libraryId));
    }

    if (collectionId != null) {
      query.where(
        series.id.isInQuery(
          selectOnly(db.collectionSeries)
            ..addColumns([db.collectionSeries.seriesId])
            ..where(db.collectionSeries.collectionId.equals(collectionId)),
        ),
      );
    }

    if (downloadedOnly) {
      query.where(_hasDownloads);
    }

    if (bookmarkedOnly) {
      query.where(_hasBookmarks);
    }

    final orderMode = direction.toOrderingMode();

    query
      ..orderBy([_orderingTerm(orderBy, orderMode)])
      ..groupBy(
        [series.id],
        having: hideRead ? _hasUnreadProgress : null,
      );

    return query.map((row) => row.readTable(series));
  }

  /// Get all chapters for series [seriesId]
  MultiSelectable<Chapter> allChapters({required int seriesId}) {
    return managers.chapters
        .filter((f) => f.seriesId.id(seriesId))
        .orderBy((o) => o.sortOrder.asc());
  }

  /// A series is on deck when:
  /// - The user has read some pages but not all (partially read)
  /// - AND either:
  ///   - The last reading activity was within [UserSettings.onDeckProgressDays] days, OR
  ///   - A chapter was added within [UserSettings.onDeckUpdateDays] days
  ///
  /// Ordered by most recent reading activity, then most recently updated.
  JoinedSelectStatement _buildOnDeckQuery() {
    return select(series).join([
        innerJoin(
          readingProgress,
          readingProgress.seriesId.equalsExp(series.id),
        ),
        innerJoin(
          libraries,
          libraries.id.equalsExp(series.libraryId),
        ),
        leftOuterJoin(
          onDeckRemoval,
          onDeckRemoval.seriesId.equalsExp(series.id),
        ),
        leftOuterJoin(
          userSettings,
          userSettings.userId.equalsExp(readingProgress.userId),
        ),
      ])
      ..where(
        libraries.includeInDashboard.equals(true) &
            onDeckRemoval.seriesId.isNull(),
      )
      ..addColumns([_onDeckPagesRead, _onDeckLastRead])
      ..groupBy(
        [series.id],
        having:
            _onDeckPagesRead.isBiggerThanValue(0) &
            _onDeckPagesRead.isSmallerThan(series.pages),
      )
      ..orderBy([
        OrderingTerm.desc(_onDeckLastRead),
        OrderingTerm.desc(series.lastChapterAdded),
      ]);
  }

  List<SeriesData> _mapOnDeckRows(List<TypedResult> rows) {
    final now = _clock();

    return [
      for (final row in rows)
        if (_isOnDeckRow(row, now)) row.readTable(series),
    ];
  }

  bool _isOnDeckRow(TypedResult row, DateTime now) {
    final pagesRead = row.read(_onDeckPagesRead);
    if (pagesRead == null || pagesRead <= 0) return false;

    final seriesData = row.readTable(series);
    if (pagesRead >= seriesData.pages) return false;

    final settings = row.readTableOrNull(userSettings);
    final progressDays =
        settings?.onDeckProgressDays ?? DataConstants.onDeckProgressDays;
    final updateDays =
        settings?.onDeckUpdateDays ?? DataConstants.onDeckUpdateDays;

    final latestRead = row.read(_onDeckLastRead);
    final progressActive =
        latestRead != null &&
        !latestRead.isBefore(now.subtract(Duration(days: progressDays)));

    final lastChapterAdded = seriesData.lastChapterAdded;
    final updateActive =
        lastChapterAdded != null &&
        !lastChapterAdded.isBefore(
          now.subtract(Duration(days: updateDays)),
        );

    return progressActive || updateActive;
  }

  /// Watch series on deck.
  Stream<List<SeriesData>> watchOnDeck({
    String query = '',
    UnorderedSortOption orderBy = .lastRead,
    SortDirection direction = .descending,
    bool downloadedOnly = false,
  }) {
    final q = _buildOnDeckQuery();

    if (query.isNotEmpty) {
      q.where(matchesSeriesQuery(query));
    }

    if (downloadedOnly) {
      q.where(_hasDownloads);
    }

    q.orderBy([
      _orderingTerm(orderBy, direction.toOrderingMode()),
    ]);

    return q.watch().map(_mapOnDeckRows);
  }

  /// Get series on deck.
  Future<List<SeriesData>> getOnDeck() async {
    final rows = await _buildOnDeckQuery().get();
    return _mapOnDeckRows(rows);
  }

  /// Watch recently updated series
  Stream<List<SeriesData>> watchRecentlyUpdated({
    String query = '',
    UnorderedSortOption orderBy = .dateUpdated,
    SortDirection direction = .descending,
    bool hideRead = false,
    bool downloadedOnly = false,
  }) {
    final q =
        select(series).join([
            leftOuterJoin(
              readingProgress,
              readingProgress.seriesId.equalsExp(series.id),
            ),
          ])
          ..where(series.isRecentlyUpdated)
          ..groupBy(
            [series.id],
            having: hideRead ? _hasUnreadProgress : null,
          );

    if (query.isNotEmpty) {
      q.where(matchesSeriesQuery(query));
    }

    if (downloadedOnly) {
      q.where(_hasDownloads);
    }

    q.orderBy([_orderingTerm(orderBy, direction.toOrderingMode())]);

    return q.map((row) => row.readTable(series)).watch();
  }

  /// Watch recently added series
  Stream<List<SeriesData>> watchRecentlyAdded({
    String query = '',
    UnorderedSortOption orderBy = .dateAdded,
    SortDirection direction = .descending,
    bool hideRead = false,
    bool downloadedOnly = false,
  }) {
    final q =
        select(series).join([
            leftOuterJoin(
              readingProgress,
              readingProgress.seriesId.equalsExp(series.id),
            ),
          ])
          ..where(series.isRecentlyAdded)
          ..groupBy(
            [series.id],
            having: hideRead ? _hasUnreadProgress : null,
          );

    if (query.isNotEmpty) {
      q.where(matchesSeriesQuery(query));
    }

    if (downloadedOnly) {
      q.where(_hasDownloads);
    }

    q.orderBy([_orderingTerm(orderBy, direction.toOrderingMode())]);

    return q.map((row) => row.readTable(series)).watch();
  }

  /// Watch whether [seriesId] is want-to-read
  Stream<bool> watchWantToRead(int seriesId) {
    return managers.wantToRead
        .filter((f) => f.seriesId.id(seriesId) & f.isWantToRead(true))
        .watchSingleOrNull()
        .map((i) => i != null && i.isWantToRead);
  }

  /// Watch the want-to-read list, optionally filtered by [query], ordered by
  /// [orderBy] in [direction], and excluding fully read series when
  /// [hideRead] is true.
  Stream<List<SeriesData>> watchWantToReadList({
    String query = '',
    UnorderedSortOption orderBy = .name,
    SortDirection direction = .ascending,
    bool hideRead = false,
    bool downloadedOnly = false,
  }) {
    final q = select(series).join([
      innerJoin(wantToRead, wantToRead.seriesId.equalsExp(series.id)),
      leftOuterJoin(
        readingProgress,
        readingProgress.seriesId.equalsExp(series.id),
      ),
    ])..where(wantToRead.isWantToRead.equals(true));

    if (query.isNotEmpty) {
      q.where(matchesSeriesQuery(query));
    }

    if (downloadedOnly) {
      q.where(_hasDownloads);
    }

    q
      ..orderBy([_orderingTerm(orderBy, direction.toOrderingMode())])
      ..groupBy(
        [series.id],
        having: hideRead ? _hasUnreadProgress : null,
      );

    return q.map((res) => res.readTable(series)).watch();
  }

  /// Get the locally modified want-to-read entries
  Future<List<WantToReadData>> getDirtyWantToRead() async {
    return await managers.wantToRead.filter((f) => f.dirty(true)).get();
  }

  /// Get the want-to-read entry for [seriesId], if it exists.
  Future<WantToReadData?> getWantToRead(int seriesId) {
    return (select(
      wantToRead,
    )..where((tbl) => tbl.seriesId.equals(seriesId))).getSingleOrNull();
  }

  /// Get the list of series ids without a cover
  Future<List<int>> getMissingCovers() async {
    final query = select(series).join([
      leftOuterJoin(seriesCovers, seriesCovers.seriesId.equalsExp(series.id)),
    ]);

    query.where(seriesCovers.seriesId.isNull());

    return await query.map((row) => row.readTable(series).id).get();
  }

  /// Get the list of series ids that have never been synced or that have new
  /// remote progress or chapters since their last sync.
  Future<List<int>> getOutdatedDetailsSeriesIds() async {
    final query = selectOnly(series, distinct: true)
      ..addColumns([series.id])
      ..where(
        series.lastSynced.isNull() |
            series.remoteLastRead.isBiggerThan(series.lastSynced) |
            series.lastChapterAdded.isBiggerThan(series.lastSynced),
      )
      ..orderBy([
        OrderingTerm.desc(series.remoteLastRead),
        OrderingTerm.desc(series.lastChapterAdded),
        OrderingTerm.desc(series.isRecentlyAdded),
      ]);

    return await query.map((row) => row.read(series.id)!).get();
  }

  /// Reconcile the series table with the provided [entries]. Deletes any series
  /// not present in [entries] and upserts the provided entries.
  Future<void> reconcileSeriesBatch(Iterable<SeriesCompanion> entries) async {
    final ids = entries.map((e) => e.id.value).toSet();

    await transaction(() async {
      final localIds = await (selectOnly(
        series,
      )..addColumns([series.id])).map((row) => row.read(series.id)!).get();

      final toDelete = localIds.where((id) => !ids.contains(id));

      await chunkedOperation(
        items: toDelete,
        operation: (b) async {
          await (delete(series)..where((tbl) => tbl.id.isIn(b))).go();
        },
      );
      await upsertSeriesBatch(entries);
    });
  }

  /// Upsert a batch of series
  Future<void> upsertSeriesBatch(Iterable<SeriesCompanion> entries) async {
    await batch((batch) {
      batch.insertAllOnConflictUpdate(series, entries);
    });
  }

  /// Upsert [detailEntries]
  /// and mark their series as synced. Used to fetch details for series that
  /// have new remote progress or chapters since their last sync.
  Future<void> upsertDetailsBatch(
    Iterable<SeriesDetailCompanions> entries,
  ) async {
    if (entries.isEmpty) return;

    final ids = entries.map((d) => d.seriesId).toSet();

    await transaction(() async {
      await _upsertDetailEntries(entries);
      await chunkedOperation(
        items: ids,
        operation: (b) async {
          await (update(series)..where((t) => t.id.isIn(b))).write(
            SeriesCompanion(lastSynced: Value(DateTime.timestamp())),
          );
        },
      );
    });
  }

  Future<void> _upsertDetailEntries(
    Iterable<SeriesDetailCompanions> detailEntries,
  ) async {
    final requestedSeriesIds = detailEntries.map((d) => d.seriesId).toSet();
    final localSeries = requestedSeriesIds.isEmpty
        ? <SeriesData>[]
        : await (select(
            series,
          )..where((t) => t.id.isIn(requestedSeriesIds))).get();
    final libraryIds = {for (final s in localSeries) s.id: s.libraryId};

    final details = detailEntries.toList();

    final volumesBySeries = <int, Iterable<int>>{};
    final chaptersBySeries = <int, Iterable<int>>{};

    final allVolumes = <VolumesCompanion>{};
    final allChapters = <ChaptersCompanion>{};
    final allProgress = <ReadingProgressCompanion>[];
    final allPeople = <PeopleCompanion>{};
    final allGenres = <GenresCompanion>{};
    final allTags = <TagsCompanion>{};
    final allRoleLinks = <ChapterPeopleRolesCompanion>{};
    final allGenreLinks = <ChapterGenresCompanion>{};
    final allTagLinks = <ChapterTagsCompanion>{};

    for (final detail in details) {
      final chapters = {
        ...detail.volumes.map((volume) => volume.chapters).expand((c) => c),
        ...detail.storyline,
        ...detail.specials,
        ...detail.chapters,
      };

      final libraryId = libraryIds[detail.seriesId];
      if (libraryId != null) {
        for (final c in chapters) {
          final remotePagesRead = c.chapter.remotePagesRead;
          if (!remotePagesRead.present || (remotePagesRead.value ?? 0) <= 0) {
            continue;
          }

          final remoteLastRead = c.chapter.remoteLastRead;

          allProgress.add(
            ReadingProgressCompanion(
              chapterId: Value(c.chapter.id.value),
              volumeId: Value(c.chapter.volumeId.value),
              seriesId: Value(detail.seriesId),
              libraryId: Value(libraryId),
              pagesRead: Value(remotePagesRead.value!),
              lastModified: Value.absentIfNull(
                remoteLastRead.present ? remoteLastRead.value : null,
              ),
              dirty: const Value(false),
            ),
          );
        }
      }

      volumesBySeries[detail.seriesId] = detail.volumes.map(
        (v) => v.volume.id.value,
      );
      chaptersBySeries[detail.seriesId] = chapters.map(
        (c) => c.chapter.id.value,
      );

      allVolumes.addAll(detail.volumes.map((v) => v.volume));
      allChapters.addAll(chapters.map((c) => c.chapter));

      for (final c in chapters) {
        allPeople.addAll([
          ...c.writers,
          ...c.coverArtists,
          ...c.publishers,
          ...c.characters,
          ...c.pencillers,
          ...c.inkers,
          ...c.imprints,
          ...c.colorists,
          ...c.letterers,
          ...c.editors,
          ...c.translators,
          ...c.teams,
          ...c.locations,
        ]);
        allGenres.addAll(c.genres);
        allTags.addAll(c.tags);
      }

      allRoleLinks.addAll(chapters.expand((c) => c.chapterPeopleRoles));
      allGenreLinks.addAll(chapters.expand((c) => c.chapterGenres));
      allTagLinks.addAll(chapters.expand((c) => c.chapterTags));
    }

    await batch((batch) {
      for (final entry in volumesBySeries.entries) {
        if (entry.value.isEmpty) continue;
        batch.deleteWhere(
          volumes,
          (t) => t.seriesId.equals(entry.key) & t.id.isNotIn(entry.value),
        );
      }
      batch.insertAllOnConflictUpdate(volumes, allVolumes);
    });

    await batch((batch) {
      for (final entry in chaptersBySeries.entries) {
        if (entry.value.isEmpty) continue;
        batch.deleteWhere(
          chapters,
          (t) => t.seriesId.equals(entry.key) & t.id.isNotIn(entry.value),
        );
      }
      batch.insertAllOnConflictUpdate(chapters, allChapters);
    });

    if (allProgress.isNotEmpty) {
      await batch((batch) {
        batch.insertAll(
          readingProgress,
          allProgress,
          mode: .insertOrIgnore,
        );
      });
    }

    await chunkedOperation(
      items: allChapters.map((c) => c.id.value),
      operation: (chunk) async {
        await batch((batch) {
          batch.deleteWhere(
            chapterPeopleRoles,
            (t) => t.chapterId.isIn(chunk),
          );
          batch.deleteWhere(chapterGenres, (t) => t.chapterId.isIn(chunk));
          batch.deleteWhere(chapterTags, (t) => t.chapterId.isIn(chunk));
        });
      },
    );

    await batch((batch) {
      batch.insertAllOnConflictUpdate(people, allPeople);
      batch.insertAllOnConflictUpdate(genres, allGenres);
      batch.insertAllOnConflictUpdate(tags, allTags);
      batch.insertAllOnConflictUpdate(chapterPeopleRoles, allRoleLinks);
      batch.insertAllOnConflictUpdate(chapterGenres, allGenreLinks);
      batch.insertAllOnConflictUpdate(chapterTags, allTagLinks);
    });
  }

  /// Clear all recently updated and upsert provided [entries]
  Future<void> upsertRecentlyUpdated(Iterable<SeriesCompanion> entries) async {
    await transaction(() async {
      await clearIsRecentlyUpdated();
      await batch((batch) {
        for (final entry in entries) {
          batch.update(
            series,
            entry,
            where: (tbl) => tbl.id.equals(entry.id.value),
          );
        }
      });
    });
  }

  /// Clear all recently added and upsert provided [entries]
  Future<void> upsertRecentlyAdded(Iterable<SeriesCompanion> entries) async {
    await transaction(() async {
      await clearIsRecentlyAdded();
      await upsertSeriesBatch(entries);
    });
  }

  /// Upsert want-to-read entry
  Future<void> upsertWantToRead(WantToReadCompanion entry) async {
    await into(wantToRead).insertOnConflictUpdate(entry);
  }

  /// Reconcile want-to-read with the server [entries], preserving dirty rows
  Future<void> reconcileWantToReadFromSeriesBatch(
    Iterable<SeriesCompanion> entries,
  ) async {
    await transaction(() async {
      final dirtyIds =
          (await managers.wantToRead
                  .filter(
                    (f) => f.dirty(true),
                  )
                  .get())
              .map((entry) => entry.seriesId)
              .toSet();

      await (delete(wantToRead)..where((tbl) => tbl.dirty.equals(false))).go();

      if (entries.isEmpty) return;

      final remote = entries.where(
        (entry) => !dirtyIds.contains(entry.id.value),
      );
      final wantToReads = remote.map(
        (series) => WantToReadCompanion(seriesId: series.id),
      );

      await batch((batch) {
        batch.insertAllOnConflictUpdate(series, entries);
        batch.insertAllOnConflictUpdate(wantToRead, wantToReads);
      });
    });
  }

  /// Remove [seriesId] from want-to-read. Sets the entry as dirty.
  Future<void> removeWantToRead({required int seriesId}) async {
    await (update(
      wantToRead,
    )..where((tbl) => tbl.seriesId.equals(seriesId))).write(
      const WantToReadCompanion(isWantToRead: Value(false), dirty: Value(true)),
    );
  }

  /// Clear the dirty flag for want-to-read entries [seriesIds]
  Future<void> clearDirtyWantToRead(Iterable<int> seriesIds) async {
    await (update(
      wantToRead,
    )..where((tbl) => tbl.seriesId.isIn(seriesIds))).write(
      const WantToReadCompanion(dirty: Value(false)),
    );
  }

  /// Delete want-to-read entries for [seriesIds]
  Future<void> deleteWantToRead(Iterable<int> seriesIds) async {
    await (delete(
      wantToRead,
    )..where((tbl) => tbl.seriesId.isIn(seriesIds))).go();
  }

  /// Upsert a series cover
  Future<void> upsertSeriesCover(SeriesCoversCompanion cover) async {
    await into(seriesCovers).insertOnConflictUpdate(cover);
  }

  /// Upsert multiple series covers.
  Future<void> upsertSeriesCoversBatch(
    Iterable<SeriesCoversCompanion> covers,
  ) async {
    if (covers.isEmpty) return;

    await batch((b) => b.insertAllOnConflictUpdate(seriesCovers, covers));
  }

  /// Set all isRecentlyUpdated flags to false
  Future<void> clearIsRecentlyUpdated() async {
    await (update(series)..where((row) => row.isRecentlyUpdated)).write(
      const SeriesCompanion(isRecentlyUpdated: Value(false)),
    );
  }

  /// Clear all isRecentlyAdded flags
  Future<void> clearIsRecentlyAdded() async {
    await (update(series)..where((row) => row.isRecentlyAdded)).write(
      const SeriesCompanion(isRecentlyAdded: Value(false)),
    );
  }

  Future<List<OnDeckRemovalData>> getDirtyOnDeckRemovalSeriesIds() async {
    return await managers.onDeckRemoval.filter((f) => f.dirty(true)).get();
  }

  /// Clear the want to read list
  Future<void> clearWantToRead() async {
    await delete(wantToRead).go();
  }

  /// Clear dirty flags for OnDeckRemoval entries for series [seriesIds]
  Future<void> clearDirtyOnDeckRemovalForSeries(Iterable<int> seriesIds) async {
    await transaction(() async {
      await chunkedOperation(
        items: seriesIds,
        operation: (batch) async {
          await (update(onDeckRemoval)
                ..where((tbl) => tbl.seriesId.isIn(batch)))
              .write(const OnDeckRemovalCompanion(dirty: Value(false)));
        },
      );
    });
  }

  /// Remove on deck removal entry for series [seriesId] if present.
  Future<void> clearOnDeckRemovalForSeries(int seriesId) async {
    await managers.onDeckRemoval
        .filter((f) => f.seriesId.id(seriesId))
        .delete();
  }

  /// Remove batch from on deck removal table for series [seriesIds] if present
  /// and clean.
  Future<void> clearOnDeckRemovalForSeriesBatch(
    Iterable<int> seriesIds, {
    bool cleanOnly = true,
  }) async {
    final query = delete(onDeckRemoval)
      ..where((tbl) => tbl.seriesId.isIn(seriesIds));

    if (cleanOnly) {
      query.where((tbl) => tbl.dirty.equals(false));
    }

    await query.go();
  }

  Future<void> upsertOnDeckRemovalBatch(
    Iterable<OnDeckRemovalCompanion> entries,
  ) async {
    await batch((b) => b.insertAllOnConflictUpdate(onDeckRemoval, entries));
  }
}

class SeriesDetailWithRelations {
  final List<VolumeWithRelations> volumes;
  final List<Chapter> specials;
  final List<Chapter> chapters;
  final List<Chapter> storylineChapters;

  const SeriesDetailWithRelations({
    required this.volumes,
    required this.specials,
    required this.chapters,
    required this.storylineChapters,
  });
}

class const SeriesDetailCompanions({
  required final int seriesId,
  required final Iterable<ChapterWithRelationsCompanion> storyline,
  required final Iterable<ChapterWithRelationsCompanion> specials,
  required final Iterable<ChapterWithRelationsCompanion> chapters,
  required final Iterable<VolumeWithChaptersCompanion> volumes,
});
