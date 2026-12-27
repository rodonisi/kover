import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/catalog_reference_helpers.dart';
import 'package:kover/database/dao/chapters_dao.dart';
import 'package:kover/database/dao/list_query_helpers.dart';
import 'package:kover/database/dao/volumes_dao.dart';
import 'package:kover/database/tables/annotations.dart';
import 'package:kover/database/tables/reading_lists.dart';
import 'package:kover/database/tables/bookmarks.dart';
import 'package:kover/database/tables/chapter_genres.dart';
import 'package:kover/database/tables/chapter_people_roles.dart';
import 'package:kover/database/tables/chapter_tags.dart';
import 'package:kover/database/tables/chapters.dart';
import 'package:kover/database/tables/collection_series.dart';
import 'package:kover/database/tables/download.dart';
import 'package:kover/database/tables/genres.dart';
import 'package:kover/database/tables/libraries.dart';
import 'package:kover/database/tables/on_deck_removal.dart';
import 'package:kover/database/tables/people.dart';
import 'package:kover/database/tables/progress.dart';
import 'package:kover/database/tables/series.dart';
import 'package:kover/database/tables/series_covers.dart';
import 'package:kover/database/tables/series_genres.dart';
import 'package:kover/database/tables/series_metadata.dart';
import 'package:kover/database/tables/series_people_roles.dart';
import 'package:kover/database/tables/series_tags.dart';
import 'package:kover/database/tables/tags.dart';
import 'package:kover/database/tables/user_chapters.dart';
import 'package:kover/database/tables/user_collections.dart';
import 'package:kover/database/tables/user_libraries.dart';
import 'package:kover/database/tables/user_series.dart';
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
    UserSeries,
    UserChapters,
    CollectionSeries,
    UserCollections,
    UserLibraries,
    Annotations,
    ReadingListsChapters,
    SeriesMetadata,
    SeriesPeopleRoles,
    SeriesGenres,
    SeriesTags,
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

  /// Whether series has at least one non-removed bookmark by [userId] on an
  /// image chapter.
  Expression<bool> _hasBookmarks(
    int serverInstanceId,
    int userId,
  ) => series.id.isInQuery(
    selectOnly(chapters)
      ..addColumns([chapters.seriesId])
      ..join([
        innerJoin(
          bookmarks,
          bookmarks.serverInstanceId.equalsExp(chapters.serverInstanceId) &
              bookmarks.chapterId.equalsExp(chapters.id),
        ),
      ])
      ..where(
        chapters.serverInstanceId.equals(serverInstanceId) &
            bookmarks.serverInstanceId.equals(serverInstanceId) &
            bookmarks.userId.equals(userId) &
            bookmarks.removed.equals(false) &
            isBookmarkableChapterFormat(chapters.format),
      ),
  );

  Expression<double> get _progressRatio =>
      progressRatio(readingProgress.pagesRead.sum(), series.pages);

  /// Series ids visible to the active account through both series membership
  /// and library membership.
  BaseSelectStatement visibleSeriesIds({
    required int serverInstanceId,
    required int userId,
  }) {
    return selectOnly(series)
      ..addColumns([series.id])
      ..join([
        innerJoin(
          userSeries,
          userSeries.serverInstanceId.equalsExp(series.serverInstanceId) &
              userSeries.seriesId.equalsExp(series.id),
        ),
        innerJoin(
          userLibraries,
          userLibraries.serverInstanceId.equalsExp(series.serverInstanceId) &
              userLibraries.libraryId.equalsExp(series.libraryId),
        ),
      ])
      ..where(
        series.serverInstanceId.equals(serverInstanceId) &
            userSeries.userId.equals(userId) &
            userLibraries.userId.equals(userId),
      );
  }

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

  BaseSelectStatement _matchingPersonIds(String token, int serverInstanceId) {
    final aliasToken = token.replaceAll(RegExp(r'[\[\]",]'), '');
    final match = aliasToken.isEmpty
        ? people.name.contains(token)
        : people.name.contains(token) |
              people.aliases.cast<String>().contains(aliasToken);
    return selectOnly(people)
      ..addColumns([people.id])
      ..where(people.serverInstanceId.equals(serverInstanceId) & match);
  }

  BaseSelectStatement _matchingGenreIds(String token, int serverInstanceId) =>
      selectOnly(genres)
        ..addColumns([genres.id])
        ..where(
          genres.serverInstanceId.equals(serverInstanceId) &
              genres.label.contains(token),
        );

  BaseSelectStatement _matchingTagIds(String token, int serverInstanceId) =>
      selectOnly(tags)
        ..addColumns([tags.id])
        ..where(
          tags.serverInstanceId.equals(serverInstanceId) &
              tags.label.contains(token),
        );

  /// Match series title or metadata columns for a single [token].
  Expression<bool> matchesSeriesToken(
    String token, {
    required int serverInstanceId,
  }) {
    final metadataMatch =
        seriesMetadata.id.isInQuery(
          selectOnly(seriesPeopleRoles)
            ..addColumns([seriesPeopleRoles.seriesMetadataId])
            ..where(
              seriesPeopleRoles.serverInstanceId.equals(serverInstanceId) &
                  seriesPeopleRoles.personId.isInQuery(
                    _matchingPersonIds(token, serverInstanceId),
                  ),
            ),
        ) |
        seriesMetadata.id.isInQuery(
          selectOnly(seriesGenres)
            ..addColumns([seriesGenres.seriesMetadataId])
            ..where(
              seriesGenres.serverInstanceId.equals(serverInstanceId) &
                  seriesGenres.genreId.isInQuery(
                    _matchingGenreIds(token, serverInstanceId),
                  ),
            ),
        ) |
        seriesMetadata.id.isInQuery(
          selectOnly(seriesTags)
            ..addColumns([seriesTags.seriesMetadataId])
            ..where(
              seriesTags.serverInstanceId.equals(serverInstanceId) &
                  seriesTags.tagId.isInQuery(
                    _matchingTagIds(token, serverInstanceId),
                  ),
            ),
        );

    return containsAny(token, _titleColumns) |
        series.id.isInQuery(
          selectOnly(seriesMetadata)
            ..addColumns([seriesMetadata.seriesId])
            ..where(
              seriesMetadata.serverInstanceId.equals(serverInstanceId) &
                  metadataMatch,
            ),
        );
  }

  /// Match series title or metadata columns across all tokens in [query].
  Expression<bool> matchesSeriesQuery(
    String query, {
    required int serverInstanceId,
  }) => matchesAllTokens(
    query,
    (token) => matchesSeriesToken(token, serverInstanceId: serverInstanceId),
  );

  /// Get series by [seriesId] visible to the active user.
  Future<SeriesData> getSeries(
    int seriesId, {
    required int serverInstanceId,
    required int userId,
  }) async {
    return await (select(series)..where(
          (s) =>
              s.serverInstanceId.equals(serverInstanceId) &
              s.id.equals(seriesId) &
              s.id.isInQuery(
                visibleSeriesIds(
                  serverInstanceId: serverInstanceId,
                  userId: userId,
                ),
              ),
        ))
        .getSingle();
  }

  /// Watch series [seriesId] visible to the active user.
  Stream<SeriesData?> watchSeries(
    int seriesId, {
    required int serverInstanceId,
    required int userId,
  }) {
    return (select(series)..where(
          (s) =>
              s.serverInstanceId.equals(serverInstanceId) &
              s.id.equals(seriesId) &
              s.id.isInQuery(
                visibleSeriesIds(
                  serverInstanceId: serverInstanceId,
                  userId: userId,
                ),
              ),
        ))
        .watchSingleOrNull();
  }

  /// Watch the per-user sync metadata for [seriesId].
  Stream<UserSery?> watchUserSeries(
    int seriesId, {
    required int serverInstanceId,
    required int userId,
  }) {
    return (select(userSeries)..where(
          (u) =>
              u.serverInstanceId.equals(serverInstanceId) &
              u.userId.equals(userId) &
              u.seriesId.equals(seriesId),
        ))
        .watchSingleOrNull();
  }

  /// Search series by [query].
  Future<List<SeriesData>> searchSeries(
    String query, {
    required int serverInstanceId,
    required int userId,
  }) async {
    if (query.trim().isEmpty) return [];

    final titleRank = titleMatchRank(query, _titleColumns);

    final q =
        select(series).join([
            innerJoin(
              libraries,
              libraries.serverInstanceId.equalsExp(
                    series.serverInstanceId,
                  ) &
                  libraries.id.equalsExp(series.libraryId),
            ),
          ])
          ..where(
            series.serverInstanceId.equals(serverInstanceId) &
                libraries.includeInSearch.equals(true) &
                series.id.isInQuery(
                  visibleSeriesIds(
                    serverInstanceId: serverInstanceId,
                    userId: userId,
                  ),
                ) &
                matchesSeriesQuery(
                  query,
                  serverInstanceId: serverInstanceId,
                ),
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
    required int serverInstanceId,
    required int userId,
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
        readingProgress.serverInstanceId.equalsExp(
              series.serverInstanceId,
            ) &
            readingProgress.userId.equals(userId) &
            readingProgress.seriesId.equalsExp(series.id),
      ),
    ]);

    q.where(series.serverInstanceId.equals(serverInstanceId));

    if (query.isNotEmpty) {
      q.where(
        series.id.isInQuery(
              visibleSeriesIds(
                serverInstanceId: serverInstanceId,
                userId: userId,
              ),
            ) &
            matchesSeriesQuery(query, serverInstanceId: serverInstanceId),
      );
    } else {
      q.where(
        series.id.isInQuery(
          visibleSeriesIds(
            serverInstanceId: serverInstanceId,
            userId: userId,
          ),
        ),
      );
    }

    if (libraryId != null) {
      q.where(series.libraryId.equals(libraryId));
    }

    if (collectionId != null) {
      q.where(
        series.id.isInQuery(
          selectOnly(collectionSeries)
            ..addColumns([collectionSeries.seriesId])
            ..where(
              collectionSeries.serverInstanceId.equals(serverInstanceId) &
                  collectionSeries.collectionId.equals(collectionId) &
                  collectionSeries.collectionId.isInQuery(
                    selectOnly(userCollections)
                      ..addColumns([userCollections.collectionId])
                      ..where(
                        userCollections.serverInstanceId.equals(
                              serverInstanceId,
                            ) &
                            userCollections.userId.equals(userId),
                      ),
                  ),
            ),
        ),
      );
    }

    if (downloadedOnly) {
      q.where(_hasDownloads(serverInstanceId));
    }

    if (bookmarkedOnly) {
      q.where(_hasBookmarks(serverInstanceId, userId));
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
  Stream<SeriesData?> watchSeriesForChapter(
    int chapterId, {
    required int serverInstanceId,
    required int userId,
  }) {
    final query =
        select(series).join([
          innerJoin(
            chapters,
            chapters.serverInstanceId.equalsExp(series.serverInstanceId) &
                chapters.seriesId.equalsExp(series.id),
          ),
          innerJoin(
            userSeries,
            userSeries.serverInstanceId.equalsExp(series.serverInstanceId) &
                userSeries.seriesId.equalsExp(series.id),
          ),
        ])..where(
          series.serverInstanceId.equals(serverInstanceId) &
              chapters.id.equals(chapterId) &
              userSeries.userId.equals(userId) &
              series.id.isInQuery(
                visibleSeriesIds(
                  serverInstanceId: serverInstanceId,
                  userId: userId,
                ),
              ) &
              chapters.id.isInQuery(
                db.chaptersDao.visibleChapterIds(
                  serverInstanceId: serverInstanceId,
                  userId: userId,
                ),
              ),
        );

    return query.watchSingleOrNull().map((row) => row?.readTable(series));
  }

  /// Get cover for series [seriesId]
  Selectable<SeriesCover> seriesCover({
    required int serverInstanceId,
    required int seriesId,
  }) {
    return select(seriesCovers)..where(
      (f) =>
          f.serverInstanceId.equals(serverInstanceId) &
          f.seriesId.equals(seriesId),
    );
  }

  /// Watch series details for series [seriesId]
  Stream<SeriesDetailWithRelations> watchSeriesDetail(
    int seriesId, {
    required int serverInstanceId,
    required int userId,
  }) {
    final volumesStream =
        (select(volumes)
              ..where(
                (v) =>
                    v.serverInstanceId.equals(serverInstanceId) &
                    v.seriesId.equals(seriesId) &
                    v.seriesId.isInQuery(
                      visibleSeriesIds(
                        serverInstanceId: serverInstanceId,
                        userId: userId,
                      ),
                    ),
              )
              ..orderBy([
                (v) => OrderingTerm.asc(v.minNumber),
                (v) => OrderingTerm.asc(v.maxNumber),
              ]))
            .watch();
    final chaptersStream =
        (select(chapters).join([
                innerJoin(
                  volumes,
                  volumes.serverInstanceId.equalsExp(
                        chapters.serverInstanceId,
                      ) &
                      volumes.id.equalsExp(chapters.volumeId),
                ),
                innerJoin(
                  userChapters,
                  userChapters.serverInstanceId.equalsExp(
                        chapters.serverInstanceId,
                      ) &
                      userChapters.chapterId.equalsExp(chapters.id),
                ),
              ])
              ..where(
                chapters.serverInstanceId.equals(serverInstanceId) &
                    chapters.seriesId.equals(seriesId) &
                    userChapters.userId.equals(userId) &
                    chapters.seriesId.isInQuery(
                      visibleSeriesIds(
                        serverInstanceId: serverInstanceId,
                        userId: userId,
                      ),
                    ),
              )
              ..orderBy([
                OrderingTerm.asc(volumes.minNumber),
                OrderingTerm.asc(chapters.sortOrder),
              ]))
            .watch()
            .map(
              (rows) => rows.map((row) => row.readTable(chapters)).toList(),
            );

    return Rx.combineLatest2(volumesStream, chaptersStream, (
      vList,
      cList,
    ) {
      final volumeDetails = vList
          .where(
            (v) => DataConstants.isVisibleVolume(
              minNumber: v.minNumber,
              maxNumber: v.maxNumber,
            ),
          )
          .map(
            (volume) => VolumeWithRelations(
              volume: volume,
              chapters: cList.where((c) => c.volumeId == volume.id).toList(),
            ),
          )
          .toList();

      return SeriesDetailWithRelations(
        volumes: volumeDetails,
        chapters: cList
            .where(
              (c) => c.minNumber > DataConstants.singleVolumeChapterMinNumber,
            )
            .toList(),
        storylineChapters: cList.where((c) => c.isStoryline).toList(),
        specials: cList.where((c) => c.isSpecial).toList(),
      );
    });
  }

  /// Watch pages read for series [seriesId]
  Stream<int?> watchPagesRead({
    required int serverInstanceId,
    required int userId,
    required int seriesId,
  }) {
    final pagesReadSum = readingProgress.pagesRead.sum();

    final query = selectOnly(readingProgress)
      ..addColumns([pagesReadSum])
      ..where(
        readingProgress.serverInstanceId.equals(serverInstanceId) &
            readingProgress.userId.equals(userId) &
            readingProgress.seriesId.equals(seriesId),
      )
      ..groupBy([readingProgress.seriesId]);

    return query.watchSingleOrNull().map((row) => row?.read(pagesReadSum));
  }

  /// Get all series stored in the database, optionally filtering by [libraryId]
  MultiSelectable<SeriesData> allSeries({
    required int serverInstanceId,
    required int userId,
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
        readingProgress.serverInstanceId.equalsExp(
              series.serverInstanceId,
            ) &
            readingProgress.userId.equals(userId) &
            readingProgress.seriesId.equalsExp(series.id),
      ),
    ]);

    query.where(
      series.serverInstanceId.equals(serverInstanceId) &
          series.id.isInQuery(
            visibleSeriesIds(
              serverInstanceId: serverInstanceId,
              userId: userId,
            ),
          ),
    );

    if (libraryId != null) {
      query.where(series.libraryId.equals(libraryId));
    }

    if (collectionId != null) {
      query.where(
        series.id.isInQuery(
          selectOnly(collectionSeries)
            ..addColumns([collectionSeries.seriesId])
            ..where(
              collectionSeries.serverInstanceId.equals(serverInstanceId) &
                  collectionSeries.collectionId.equals(collectionId) &
                  collectionSeries.collectionId.isInQuery(
                    selectOnly(userCollections)
                      ..addColumns([userCollections.collectionId])
                      ..where(
                        userCollections.serverInstanceId.equals(
                              serverInstanceId,
                            ) &
                            userCollections.userId.equals(userId),
                      ),
                  ),
            ),
        ),
      );
    }

    if (downloadedOnly) {
      query.where(_hasDownloads(serverInstanceId));
    }

    if (bookmarkedOnly) {
      query.where(_hasBookmarks(serverInstanceId, userId));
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
  MultiSelectable<Chapter> allChapters({
    required int serverInstanceId,
    required int userId,
    required int seriesId,
  }) {
    final query =
        select(chapters).join([
            innerJoin(
              userChapters,
              userChapters.serverInstanceId.equalsExp(
                    chapters.serverInstanceId,
                  ) &
                  userChapters.chapterId.equalsExp(chapters.id),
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
                ),
          )
          ..orderBy([OrderingTerm.asc(chapters.sortOrder)]);

    return query.map((row) => row.readTable(chapters));
  }

  /// A series is on deck when:
  /// - The user has read some pages but not all (partially read)
  /// - AND either:
  ///   - The last reading activity was within [UserSettings.onDeckProgressDays] days, OR
  ///   - A chapter was added within [UserSettings.onDeckUpdateDays] days
  ///
  /// Ordered by most recent reading activity, then most recently updated.
  JoinedSelectStatement _buildOnDeckQuery({
    required int serverInstanceId,
    required int userId,
  }) {
    return select(series).join([
        innerJoin(
          readingProgress,
          readingProgress.serverInstanceId.equalsExp(
                series.serverInstanceId,
              ) &
              readingProgress.userId.equals(userId) &
              readingProgress.seriesId.equalsExp(series.id),
        ),
        innerJoin(
          libraries,
          libraries.serverInstanceId.equalsExp(series.serverInstanceId) &
              libraries.id.equalsExp(series.libraryId),
        ),
        innerJoin(
          userSeries,
          userSeries.serverInstanceId.equalsExp(series.serverInstanceId) &
              userSeries.seriesId.equalsExp(series.id),
        ),
        leftOuterJoin(
          onDeckRemoval,
          onDeckRemoval.serverInstanceId.equalsExp(
                series.serverInstanceId,
              ) &
              onDeckRemoval.userId.equals(userId) &
              onDeckRemoval.seriesId.equalsExp(series.id),
        ),
        leftOuterJoin(
          userSettings,
          userSettings.userId.equals(userId),
        ),
      ])
      ..where(
        series.serverInstanceId.equals(serverInstanceId) &
            userSeries.userId.equals(userId) &
            series.id.isInQuery(
              visibleSeriesIds(
                serverInstanceId: serverInstanceId,
                userId: userId,
              ),
            ) &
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
    required int serverInstanceId,
    required int userId,
    String query = '',
    UnorderedSortOption orderBy = .lastRead,
    SortDirection direction = .descending,
    bool downloadedOnly = false,
  }) {
    final q = _buildOnDeckQuery(
      serverInstanceId: serverInstanceId,
      userId: userId,
    );

    if (query.isNotEmpty) {
      q.where(
        matchesSeriesQuery(query, serverInstanceId: serverInstanceId),
      );
    }

    if (downloadedOnly) {
      q.where(_hasDownloads(serverInstanceId));
    }

    q.orderBy([
      _orderingTerm(orderBy, direction.toOrderingMode()),
    ]);

    return q.watch().map(_mapOnDeckRows);
  }

  /// Get series on deck.
  Future<List<SeriesData>> getOnDeck({
    required int serverInstanceId,
    required int userId,
  }) async {
    final rows = await _buildOnDeckQuery(
      serverInstanceId: serverInstanceId,
      userId: userId,
    ).get();
    return _mapOnDeckRows(rows);
  }

  /// Watch recently updated series
  Stream<List<SeriesData>> watchRecentlyUpdated({
    required int serverInstanceId,
    required int userId,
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
              readingProgress.serverInstanceId.equalsExp(
                    series.serverInstanceId,
                  ) &
                  readingProgress.userId.equals(userId) &
                  readingProgress.seriesId.equalsExp(series.id),
            ),
            innerJoin(
              userSeries,
              userSeries.serverInstanceId.equalsExp(series.serverInstanceId) &
                  userSeries.seriesId.equalsExp(series.id),
            ),
          ])
          ..where(
            series.serverInstanceId.equals(serverInstanceId) &
                userSeries.userId.equals(userId) &
                userSeries.isRecentlyUpdated.equals(true) &
                series.id.isInQuery(
                  visibleSeriesIds(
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
        matchesSeriesQuery(query, serverInstanceId: serverInstanceId),
      );
    }

    if (downloadedOnly) {
      q.where(_hasDownloads(serverInstanceId));
    }

    q.orderBy([_orderingTerm(orderBy, direction.toOrderingMode())]);

    return q.map((row) => row.readTable(series)).watch();
  }

  /// Watch recently added series
  Stream<List<SeriesData>> watchRecentlyAdded({
    required int serverInstanceId,
    required int userId,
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
              readingProgress.serverInstanceId.equalsExp(
                    series.serverInstanceId,
                  ) &
                  readingProgress.userId.equals(userId) &
                  readingProgress.seriesId.equalsExp(series.id),
            ),
            innerJoin(
              userSeries,
              userSeries.serverInstanceId.equalsExp(series.serverInstanceId) &
                  userSeries.seriesId.equalsExp(series.id),
            ),
          ])
          ..where(
            series.serverInstanceId.equals(serverInstanceId) &
                userSeries.userId.equals(userId) &
                userSeries.isRecentlyAdded.equals(true) &
                series.id.isInQuery(
                  visibleSeriesIds(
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
        matchesSeriesQuery(query, serverInstanceId: serverInstanceId),
      );
    }

    if (downloadedOnly) {
      q.where(_hasDownloads(serverInstanceId));
    }

    q.orderBy([_orderingTerm(orderBy, direction.toOrderingMode())]);

    return q.map((row) => row.readTable(series)).watch();
  }

  /// Watch whether [seriesId] is want-to-read
  Stream<bool> watchWantToRead(
    int seriesId, {
    required int serverInstanceId,
    required int userId,
  }) {
    return (select(wantToRead)..where(
          (t) =>
              t.serverInstanceId.equals(serverInstanceId) &
              t.userId.equals(userId) &
              t.seriesId.equals(seriesId),
        ))
        .watchSingleOrNull()
        .map((entry) => entry != null && entry.isWantToRead);
  }

  /// Watch the want-to-read list, optionally filtered by [query], ordered by
  /// [orderBy] in [direction], and excluding fully read series when
  /// [hideRead] is true.
  Stream<List<SeriesData>> watchWantToReadList({
    required int serverInstanceId,
    required int userId,
    String query = '',
    UnorderedSortOption orderBy = .name,
    SortDirection direction = .ascending,
    bool hideRead = false,
    bool downloadedOnly = false,
  }) {
    final q =
        select(series).join([
          innerJoin(
            wantToRead,
            wantToRead.serverInstanceId.equalsExp(
                  series.serverInstanceId,
                ) &
                wantToRead.seriesId.equalsExp(series.id),
          ),
          leftOuterJoin(
            readingProgress,
            readingProgress.serverInstanceId.equalsExp(
                  series.serverInstanceId,
                ) &
                readingProgress.userId.equals(userId) &
                readingProgress.seriesId.equalsExp(series.id),
          ),
        ])..where(
          series.serverInstanceId.equals(serverInstanceId) &
              wantToRead.serverInstanceId.equals(serverInstanceId) &
              wantToRead.userId.equals(userId) &
              wantToRead.isWantToRead.equals(true) &
              series.id.isInQuery(
                visibleSeriesIds(
                  serverInstanceId: serverInstanceId,
                  userId: userId,
                ),
              ),
        );

    if (query.isNotEmpty) {
      q.where(
        matchesSeriesQuery(query, serverInstanceId: serverInstanceId),
      );
    }

    if (downloadedOnly) {
      q.where(_hasDownloads(serverInstanceId));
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
  Future<List<WantToReadData>> getDirtyWantToRead({
    required int serverInstanceId,
    required int userId,
  }) async {
    return await (select(wantToRead)..where(
          (t) =>
              t.serverInstanceId.equals(serverInstanceId) &
              t.userId.equals(userId) &
              t.dirty.equals(true),
        ))
        .get();
  }

  /// Get the want-to-read entry for [seriesId], if it exists.
  Future<WantToReadData?> getWantToRead(
    int seriesId, {
    required int serverInstanceId,
    required int userId,
  }) {
    return (select(wantToRead)..where(
          (tbl) =>
              tbl.serverInstanceId.equals(serverInstanceId) &
              tbl.userId.equals(userId) &
              tbl.seriesId.equals(seriesId),
        ))
        .getSingleOrNull();
  }

  /// Get the list of series ids without a cover
  Future<List<int>> getMissingCovers({required int serverInstanceId}) async {
    final query = select(series).join([
      leftOuterJoin(
        seriesCovers,
        seriesCovers.serverInstanceId.equalsExp(
              series.serverInstanceId,
            ) &
            seriesCovers.seriesId.equalsExp(series.id),
      ),
    ])..where(series.serverInstanceId.equals(serverInstanceId));

    query.where(seriesCovers.seriesId.isNull());

    return await query.map((row) => row.readTable(series).id).get();
  }

  /// Get the list of series ids that may need their details synced.
  ///
  /// Per-user sync tracking lives in [UserSeries].
  Future<List<int>> getOutdatedDetailsSeriesIds({
    required int serverInstanceId,
    required int userId,
  }) async {
    final query = selectOnly(series, distinct: true)
      ..addColumns([series.id])
      ..join([
        innerJoin(
          userSeries,
          userSeries.serverInstanceId.equalsExp(series.serverInstanceId) &
              userSeries.seriesId.equalsExp(series.id),
        ),
        innerJoin(
          userLibraries,
          userLibraries.serverInstanceId.equalsExp(series.serverInstanceId) &
              userLibraries.libraryId.equalsExp(series.libraryId),
        ),
      ])
      ..where(
        series.serverInstanceId.equals(serverInstanceId) &
            userSeries.userId.equals(userId) &
            userLibraries.userId.equals(userId) &
            (userSeries.lastSynced.isNull() |
                userSeries.remoteLastRead.isBiggerThan(
                  userSeries.lastSynced,
                ) |
                series.lastChapterAdded.isBiggerThan(
                  userSeries.lastSynced,
                )),
      )
      ..orderBy([
        OrderingTerm.desc(userSeries.remoteLastRead),
        OrderingTerm.desc(series.lastChapterAdded),
        OrderingTerm.desc(userSeries.isRecentlyAdded),
      ]);

    return await query.map((row) => row.read(series.id)!).get();
  }

  /// Reconcile the series table with the provided [entries]. Deletes the
  /// active user's stale memberships and unreferenced shared series not in
  /// [entries] and upserts the provided entries.
  Future<void> reconcileSeriesBatch(
    Iterable<SeriesCompanion> entries, {
    required int serverInstanceId,
    required int userId,
    Map<int, DateTime?> remoteLastReadBySeriesId = const {},
  }) async {
    final scoped = entries
        .map(
          (e) => e.copyWith(serverInstanceId: Value(serverInstanceId)),
        )
        .toList();
    final ids = scoped.map((e) => e.id.value).toSet();

    await transaction(() async {
      await upsertSeriesBatch(scoped, serverInstanceId: serverInstanceId);

      final existingMemberships =
          await (select(userSeries)..where(
                (u) =>
                    u.serverInstanceId.equals(serverInstanceId) &
                    u.userId.equals(userId),
              ))
              .get();
      final existingById = {
        for (final membership in existingMemberships)
          membership.seriesId: membership,
      };
      final removedSeriesIds = existingById.keys
          .where((seriesId) => !ids.contains(seriesId))
          .toList();
      await _deleteUserChaptersForSeries(
        serverInstanceId: serverInstanceId,
        userId: userId,
        seriesIds: removedSeriesIds,
      );
      final newMemberships = <UserSeriesCompanion>[];
      for (final entry in scoped) {
        final seriesId = entry.id.value;
        if (existingById.containsKey(seriesId)) {
          final remoteLastRead = remoteLastReadBySeriesId[seriesId];
          if (remoteLastRead != null) {
            await (update(userSeries)..where(
                  (u) =>
                      u.serverInstanceId.equals(serverInstanceId) &
                      u.userId.equals(userId) &
                      u.seriesId.equals(seriesId),
                ))
                .write(
                  UserSeriesCompanion(
                    remoteLastRead: Value(remoteLastRead),
                  ),
                );
          }
        } else {
          newMemberships.add(
            UserSeriesCompanion.insert(
              userId: userId,
              serverInstanceId: serverInstanceId,
              seriesId: seriesId,
              remoteLastRead: Value(
                remoteLastReadBySeriesId[seriesId],
              ),
            ),
          );
        }
      }
      if (newMemberships.isNotEmpty) {
        await batch((batch) {
          batch.insertAllOnConflictUpdate(userSeries, newMemberships);
        });
      }

      if (ids.isEmpty) {
        await (delete(userSeries)..where(
              (u) =>
                  u.serverInstanceId.equals(serverInstanceId) &
                  u.userId.equals(userId),
            ))
            .go();
      } else {
        await (delete(userSeries)..where(
              (u) =>
                  u.serverInstanceId.equals(serverInstanceId) &
                  u.userId.equals(userId) &
                  u.seriesId.isNotIn(ids),
            ))
            .go();
      }

      await (delete(series)..where(
            (t) =>
                t.serverInstanceId.equals(serverInstanceId) &
                (ids.isEmpty ? const Constant(true) : t.id.isNotIn(ids)) &
                isSeriesReferenced(
                  db,
                  t.id,
                  serverInstanceId: serverInstanceId,
                ).not(),
          ))
          .go();
    });
  }

  /// Upsert a batch of series
  Future<void> upsertSeriesBatch(
    Iterable<SeriesCompanion> entries, {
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
    await batch((batch) {
      batch.insertAllOnConflictUpdate(series, scoped);
    });
  }

  Future<void> _deleteUserChaptersForSeries({
    required int serverInstanceId,
    required int userId,
    required Iterable<int> seriesIds,
  }) async {
    final ids = seriesIds.toSet();
    if (ids.isEmpty) return;
    final chapterIds = selectOnly(chapters)
      ..addColumns([chapters.id])
      ..where(
        chapters.serverInstanceId.equals(serverInstanceId) &
            chapters.seriesId.isIn(ids),
      );
    await (delete(userChapters)..where(
          (t) =>
              t.serverInstanceId.equals(serverInstanceId) &
              t.userId.equals(userId) &
              t.chapterId.isInQuery(chapterIds),
        ))
        .go();
  }

  Future<void> _ensureUserSeriesMemberships({
    required int serverInstanceId,
    required int userId,
    required Iterable<int> seriesIds,
  }) async {
    final ids = seriesIds.toSet();
    if (ids.isEmpty) return;
    final existingSeriesIds =
        await (selectOnly(series)
              ..addColumns([series.id])
              ..where(
                series.serverInstanceId.equals(serverInstanceId) &
                    series.id.isIn(ids),
              ))
            .map((row) => row.read(series.id)!)
            .get();
    if (existingSeriesIds.isEmpty) return;
    final existingMembershipIds =
        await (selectOnly(userSeries)
              ..addColumns([userSeries.seriesId])
              ..where(
                userSeries.serverInstanceId.equals(serverInstanceId) &
                    userSeries.userId.equals(userId) &
                    userSeries.seriesId.isIn(existingSeriesIds),
              ))
            .map((row) => row.read(userSeries.seriesId)!)
            .get();
    final existingSet = existingMembershipIds.toSet();
    final missing = [
      for (final id in existingSeriesIds)
        if (!existingSet.contains(id)) id,
    ];
    if (missing.isEmpty) return;
    await batch((batch) {
      batch.insertAllOnConflictUpdate(
        userSeries,
        [
          for (final id in missing)
            UserSeriesCompanion.insert(
              userId: userId,
              serverInstanceId: serverInstanceId,
              seriesId: id,
            ),
        ],
      );
    });
  }

  /// Upsert [detailEntries]. Used to fetch details for series that have new
  /// remote progress or chapters since their last sync.
  Future<void> upsertDetailsBatch(
    Iterable<SeriesDetailCompanions> entries, {
    required int serverInstanceId,
    required int userId,
  }) async {
    if (entries.isEmpty) return;

    final ids = entries.map((d) => d.seriesId).toSet();

    await transaction(() async {
      await _upsertDetailEntries(
        entries,
        serverInstanceId: serverInstanceId,
        userId: userId,
      );
      final now = DateTime.timestamp();
      await _ensureUserSeriesMemberships(
        serverInstanceId: serverInstanceId,
        userId: userId,
        seriesIds: ids,
      );
      await chunkedOperation(
        items: ids,
        operation: (b) async {
          await (update(userSeries)..where(
                (t) =>
                    t.serverInstanceId.equals(serverInstanceId) &
                    t.userId.equals(userId) &
                    t.seriesId.isIn(b),
              ))
              .write(UserSeriesCompanion(lastSynced: Value(now)));
        },
      );
    });
  }

  ChapterWithRelationsCompanion _stampChapter(
    ChapterWithRelationsCompanion chapter, {
    required int serverInstanceId,
    required int userId,
  }) {
    final nextChapter = chapter.chapter.copyWith(
      serverInstanceId: Value(serverInstanceId),
    );
    final chapterId = nextChapter.id.value;
    final userChapter =
        (chapter.userChapter ??
                UserChaptersCompanion.insert(
                  userId: userId,
                  serverInstanceId: serverInstanceId,
                  chapterId: chapterId,
                ))
            .copyWith(
              userId: Value(userId),
              serverInstanceId: Value(serverInstanceId),
              chapterId: Value(chapterId),
            );
    return ChapterWithRelationsCompanion(
      chapter: nextChapter,
      userChapter: userChapter,
      writers: chapter.writers.map(
        (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
      ),
      coverArtists: chapter.coverArtists.map(
        (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
      ),
      publishers: chapter.publishers.map(
        (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
      ),
      characters: chapter.characters.map(
        (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
      ),
      pencillers: chapter.pencillers.map(
        (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
      ),
      inkers: chapter.inkers.map(
        (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
      ),
      imprints: chapter.imprints.map(
        (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
      ),
      colorists: chapter.colorists.map(
        (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
      ),
      letterers: chapter.letterers.map(
        (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
      ),
      editors: chapter.editors.map(
        (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
      ),
      translators: chapter.translators.map(
        (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
      ),
      teams: chapter.teams.map(
        (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
      ),
      locations: chapter.locations.map(
        (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
      ),
      genres: chapter.genres.map(
        (g) => g.copyWith(serverInstanceId: Value(serverInstanceId)),
      ),
      tags: chapter.tags.map(
        (t) => t.copyWith(serverInstanceId: Value(serverInstanceId)),
      ),
    );
  }

  Future<Set<int>> _referencedChapterIds(
    int serverInstanceId,
    Set<int> chapterIds,
  ) async {
    if (chapterIds.isEmpty) return const {};
    final referenced = <int>{};
    referenced.addAll(
      await (selectOnly(userChapters)
            ..addColumns([userChapters.chapterId])
            ..where(
              userChapters.serverInstanceId.equals(serverInstanceId) &
                  userChapters.chapterId.isIn(chapterIds),
            ))
          .map((row) => row.read(userChapters.chapterId)!)
          .get(),
    );
    referenced.addAll(
      await (selectOnly(readingProgress)
            ..addColumns([readingProgress.chapterId])
            ..where(
              readingProgress.serverInstanceId.equals(serverInstanceId) &
                  readingProgress.chapterId.isIn(chapterIds),
            ))
          .map((row) => row.read(readingProgress.chapterId)!)
          .get(),
    );
    referenced.addAll(
      await (selectOnly(bookmarks)
            ..addColumns([bookmarks.chapterId])
            ..where(
              bookmarks.serverInstanceId.equals(serverInstanceId) &
                  bookmarks.chapterId.isIn(chapterIds),
            ))
          .map((row) => row.read(bookmarks.chapterId)!)
          .get(),
    );
    referenced.addAll(
      await (selectOnly(annotations)
            ..addColumns([annotations.chapterId])
            ..where(
              annotations.serverInstanceId.equals(serverInstanceId) &
                  annotations.chapterId.isIn(chapterIds),
            ))
          .map((row) => row.read(annotations.chapterId)!)
          .get(),
    );
    referenced.addAll(
      await (selectOnly(readingListsChapters)
            ..addColumns([readingListsChapters.chapterId])
            ..where(
              readingListsChapters.serverInstanceId.equals(serverInstanceId) &
                  readingListsChapters.chapterId.isIn(chapterIds),
            ))
          .map((row) => row.read(readingListsChapters.chapterId)!)
          .get(),
    );
    referenced.addAll(
      await (selectOnly(downloadedPages)
            ..addColumns([downloadedPages.chapterId])
            ..where(
              downloadedPages.serverInstanceId.equals(serverInstanceId) &
                  downloadedPages.chapterId.isIn(chapterIds),
            ))
          .map((row) => row.read(downloadedPages.chapterId)!)
          .get(),
    );
    return referenced;
  }

  Future<Set<int>> _referencedVolumeIds(
    int serverInstanceId,
    Set<int> volumeIds,
  ) async {
    if (volumeIds.isEmpty) return const {};
    final referenced = <int>{};
    referenced.addAll(
      await (selectOnly(readingProgress)
            ..addColumns([readingProgress.volumeId])
            ..where(
              readingProgress.serverInstanceId.equals(serverInstanceId) &
                  readingProgress.volumeId.isIn(volumeIds),
            ))
          .map((row) => row.read(readingProgress.volumeId)!)
          .get(),
    );
    referenced.addAll(
      await (selectOnly(bookmarks)
            ..addColumns([bookmarks.volumeId])
            ..where(
              bookmarks.serverInstanceId.equals(serverInstanceId) &
                  bookmarks.volumeId.isIn(volumeIds),
            ))
          .map((row) => row.read(bookmarks.volumeId)!)
          .get(),
    );
    referenced.addAll(
      await (selectOnly(annotations)
            ..addColumns([annotations.volumeId])
            ..where(
              annotations.serverInstanceId.equals(serverInstanceId) &
                  annotations.volumeId.isIn(volumeIds),
            ))
          .map((row) => row.read(annotations.volumeId)!)
          .get(),
    );
    return referenced;
  }

  Future<void> _upsertDetailEntries(
    Iterable<SeriesDetailCompanions> detailEntries, {
    required int serverInstanceId,
    required int userId,
  }) async {
    final requestedSeriesIds = detailEntries.map((d) => d.seriesId).toSet();
    final localSeries = requestedSeriesIds.isEmpty
        ? <SeriesData>[]
        : await (select(series)..where(
                (t) =>
                    t.serverInstanceId.equals(serverInstanceId) &
                    t.id.isIn(requestedSeriesIds),
              ))
              .get();
    final libraryIds = {for (final s in localSeries) s.id: s.libraryId};

    final details = detailEntries
        .map(
          (detail) => SeriesDetailCompanions(
            seriesId: detail.seriesId,
            storyline: detail.storyline.map(
              (c) => _stampChapter(
                c,
                serverInstanceId: serverInstanceId,
                userId: userId,
              ),
            ),
            specials: detail.specials.map(
              (c) => _stampChapter(
                c,
                serverInstanceId: serverInstanceId,
                userId: userId,
              ),
            ),
            chapters: detail.chapters.map(
              (c) => _stampChapter(
                c,
                serverInstanceId: serverInstanceId,
                userId: userId,
              ),
            ),
            volumes: detail.volumes.map(
              (v) => VolumeWithChaptersCompanion(
                volume: v.volume.copyWith(
                  serverInstanceId: Value(serverInstanceId),
                ),
                chapters: v.chapters.map(
                  (c) => _stampChapter(
                    c,
                    serverInstanceId: serverInstanceId,
                    userId: userId,
                  ),
                ),
              ),
            ),
          ),
        )
        .toList();

    final volumesBySeries = <int, Iterable<int>>{};
    final chaptersBySeries = <int, Iterable<int>>{};

    final allVolumes = <VolumesCompanion>{};
    final allChapters = <ChaptersCompanion>{};
    final allProgress = <ReadingProgressCompanion>[];
    final allUserChapters = <UserChaptersCompanion>{};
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
          final userChapter = c.userChapter;
          final remotePagesRead = userChapter?.remotePagesRead;
          if (remotePagesRead == null ||
              !remotePagesRead.present ||
              (remotePagesRead.value ?? 0) <= 0) {
            continue;
          }
          final remoteLastRead = userChapter?.remoteLastRead;
          allProgress.add(
            ReadingProgressCompanion(
              serverInstanceId: Value(serverInstanceId),
              userId: Value(userId),
              chapterId: Value(c.chapter.id.value),
              volumeId: Value(c.chapter.volumeId.value),
              seriesId: Value(detail.seriesId),
              libraryId: Value(libraryId),
              pagesRead: Value(remotePagesRead.value!),
              lastModified: Value.absentIfNull(
                remoteLastRead != null && remoteLastRead.present
                    ? remoteLastRead.value
                    : null,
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
        if (c.userChapter != null) {
          allUserChapters.add(c.userChapter!);
        }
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

    final staleChapterIds = <int>{};
    for (final entry in chaptersBySeries.entries) {
      final newIds = entry.value.toSet();
      final existingIds =
          await (selectOnly(chapters)
                ..addColumns([chapters.id])
                ..where(
                  chapters.serverInstanceId.equals(serverInstanceId) &
                      chapters.seriesId.equals(entry.key),
                ))
              .map((row) => row.read(chapters.id)!)
              .get();
      staleChapterIds.addAll(existingIds.where((id) => !newIds.contains(id)));
    }
    final staleVolumeIds = <int>{};
    for (final entry in volumesBySeries.entries) {
      final newIds = entry.value.toSet();
      final existingIds =
          await (selectOnly(volumes)
                ..addColumns([volumes.id])
                ..where(
                  volumes.serverInstanceId.equals(serverInstanceId) &
                      volumes.seriesId.equals(entry.key),
                ))
              .map((row) => row.read(volumes.id)!)
              .get();
      staleVolumeIds.addAll(existingIds.where((id) => !newIds.contains(id)));
    }

    await _deleteUserChaptersForSeries(
      serverInstanceId: serverInstanceId,
      userId: userId,
      seriesIds: requestedSeriesIds,
    );

    await batch((batch) {
      batch.insertAllOnConflictUpdate(volumes, allVolumes);
    });

    await batch((batch) {
      batch.insertAllOnConflictUpdate(chapters, allChapters);
    });

    if (staleChapterIds.isNotEmpty) {
      final referenced = await _referencedChapterIds(
        serverInstanceId,
        staleChapterIds,
      );
      final deletable = staleChapterIds.difference(referenced);
      if (deletable.isNotEmpty) {
        await (delete(chapters)..where(
              (t) =>
                  t.serverInstanceId.equals(serverInstanceId) &
                  t.id.isIn(deletable),
            ))
            .go();
      }
    }

    if (staleVolumeIds.isNotEmpty) {
      final referenced = await _referencedVolumeIds(
        serverInstanceId,
        staleVolumeIds,
      );
      final volumesWithChapters =
          await (selectOnly(chapters)
                ..addColumns([chapters.volumeId])
                ..where(
                  chapters.serverInstanceId.equals(serverInstanceId) &
                      chapters.volumeId.isIn(staleVolumeIds),
                ))
              .map((row) => row.read(chapters.volumeId)!)
              .get();
      final deletable = staleVolumeIds.difference({
        ...referenced,
        ...volumesWithChapters,
      });
      if (deletable.isNotEmpty) {
        await (delete(volumes)..where(
              (t) =>
                  t.serverInstanceId.equals(serverInstanceId) &
                  t.id.isIn(deletable),
            ))
            .go();
      }
    }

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
            (t) =>
                t.serverInstanceId.equals(serverInstanceId) &
                t.chapterId.isIn(chunk),
          );
          batch.deleteWhere(
            chapterGenres,
            (t) =>
                t.serverInstanceId.equals(serverInstanceId) &
                t.chapterId.isIn(chunk),
          );
          batch.deleteWhere(
            chapterTags,
            (t) =>
                t.serverInstanceId.equals(serverInstanceId) &
                t.chapterId.isIn(chunk),
          );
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
      batch.insertAllOnConflictUpdate(userChapters, allUserChapters);
    });
  }

  Future<void> _updateUserSeriesRemoteLastRead({
    required int serverInstanceId,
    required int userId,
    required Map<int, DateTime?> remoteLastReadBySeriesId,
  }) async {
    for (final entry in remoteLastReadBySeriesId.entries) {
      final remoteLastRead = entry.value;
      if (remoteLastRead == null) continue;
      await (update(userSeries)..where(
            (t) =>
                t.serverInstanceId.equals(serverInstanceId) &
                t.userId.equals(userId) &
                t.seriesId.equals(entry.key),
          ))
          .write(UserSeriesCompanion(remoteLastRead: Value(remoteLastRead)));
    }
  }

  /// Clear all recently updated and upsert provided [entries]
  Future<void> upsertRecentlyUpdated(
    Iterable<SeriesCompanion> entries, {
    required int serverInstanceId,
    required int userId,
    Map<int, DateTime?> remoteLastReadBySeriesId = const {},
  }) async {
    await transaction(() async {
      await clearIsRecentlyUpdated(
        serverInstanceId: serverInstanceId,
        userId: userId,
      );
      await batch((batch) {
        for (final entry in entries) {
          batch.update(
            series,
            entry.copyWith(serverInstanceId: Value(serverInstanceId)),
            where: (tbl) =>
                tbl.serverInstanceId.equals(serverInstanceId) &
                tbl.id.equals(entry.id.value),
          );
        }
      });
      await _ensureUserSeriesMemberships(
        serverInstanceId: serverInstanceId,
        userId: userId,
        seriesIds: entries.map((e) => e.id.value),
      );
      final entryIds = entries.map((e) => e.id.value).toList();
      if (entryIds.isNotEmpty) {
        await (update(userSeries)..where(
              (t) =>
                  t.serverInstanceId.equals(serverInstanceId) &
                  t.userId.equals(userId) &
                  t.seriesId.isIn(entryIds),
            ))
            .write(const UserSeriesCompanion(isRecentlyUpdated: Value(true)));
      }
      await _updateUserSeriesRemoteLastRead(
        serverInstanceId: serverInstanceId,
        userId: userId,
        remoteLastReadBySeriesId: remoteLastReadBySeriesId,
      );
    });
  }

  /// Clear all recently added and upsert provided [entries]
  Future<void> upsertRecentlyAdded(
    Iterable<SeriesCompanion> entries, {
    required int serverInstanceId,
    required int userId,
    Map<int, DateTime?> remoteLastReadBySeriesId = const {},
  }) async {
    await transaction(() async {
      await clearIsRecentlyAdded(
        serverInstanceId: serverInstanceId,
        userId: userId,
      );
      await upsertSeriesBatch(entries, serverInstanceId: serverInstanceId);
      await _ensureUserSeriesMemberships(
        serverInstanceId: serverInstanceId,
        userId: userId,
        seriesIds: entries.map((e) => e.id.value),
      );
      final entryIds = entries.map((e) => e.id.value).toList();
      if (entryIds.isNotEmpty) {
        await (update(userSeries)..where(
              (t) =>
                  t.serverInstanceId.equals(serverInstanceId) &
                  t.userId.equals(userId) &
                  t.seriesId.isIn(entryIds),
            ))
            .write(const UserSeriesCompanion(isRecentlyAdded: Value(true)));
      }
      await _updateUserSeriesRemoteLastRead(
        serverInstanceId: serverInstanceId,
        userId: userId,
        remoteLastReadBySeriesId: remoteLastReadBySeriesId,
      );
    });
  }

  /// Upsert want-to-read entry
  Future<void> upsertWantToRead(
    WantToReadCompanion entry, {
    required int serverInstanceId,
    required int userId,
  }) async {
    await into(wantToRead).insertOnConflictUpdate(
      entry.copyWith(
        serverInstanceId: Value(serverInstanceId),
        userId: Value(userId),
      ),
    );
  }

  /// Reconcile want-to-read with the server [entries], preserving dirty rows
  Future<void> reconcileWantToReadFromSeriesBatch(
    Iterable<SeriesCompanion> entries, {
    required int serverInstanceId,
    required int userId,
  }) async {
    await transaction(() async {
      final dirtyIds =
          (await (select(wantToRead)..where(
                    (t) =>
                        t.serverInstanceId.equals(serverInstanceId) &
                        t.userId.equals(userId) &
                        t.dirty.equals(true),
                  ))
                  .get())
              .map((entry) => entry.seriesId)
              .toSet();

      await (delete(wantToRead)..where(
            (tbl) =>
                tbl.serverInstanceId.equals(serverInstanceId) &
                tbl.userId.equals(userId) &
                tbl.dirty.equals(false),
          ))
          .go();

      final scopedEntries = entries
          .map(
            (entry) => entry.copyWith(
              serverInstanceId: Value(serverInstanceId),
            ),
          )
          .toList();

      if (scopedEntries.isEmpty) return;

      await upsertSeriesBatch(
        scopedEntries,
        serverInstanceId: serverInstanceId,
      );
      await _ensureUserSeriesMemberships(
        serverInstanceId: serverInstanceId,
        userId: userId,
        seriesIds: scopedEntries.map((e) => e.id.value),
      );

      final wantToReads = [
        for (final series in scopedEntries)
          if (!dirtyIds.contains(series.id.value))
            WantToReadCompanion.insert(
              userId: userId,
              serverInstanceId: serverInstanceId,
              seriesId: series.id.value,
            ),
      ];

      if (wantToReads.isNotEmpty) {
        await batch((batch) {
          batch.insertAllOnConflictUpdate(wantToRead, wantToReads);
        });
      }
    });
  }

  /// Remove [seriesId] from want-to-read. Sets the entry as dirty.
  Future<void> removeWantToRead({
    required int serverInstanceId,
    required int userId,
    required int seriesId,
  }) async {
    await (update(wantToRead)..where(
          (tbl) =>
              tbl.serverInstanceId.equals(serverInstanceId) &
              tbl.userId.equals(userId) &
              tbl.seriesId.equals(seriesId),
        ))
        .write(
          const WantToReadCompanion(
            isWantToRead: Value(false),
            dirty: Value(true),
          ),
        );
  }

  /// Clear the dirty flag for want-to-read entries [seriesIds]
  Future<void> clearDirtyWantToRead(
    Iterable<int> seriesIds, {
    required int serverInstanceId,
    required int userId,
  }) async {
    await (update(wantToRead)..where(
          (tbl) =>
              tbl.serverInstanceId.equals(serverInstanceId) &
              tbl.userId.equals(userId) &
              tbl.seriesId.isIn(seriesIds),
        ))
        .write(const WantToReadCompanion(dirty: Value(false)));
  }

  /// Delete want-to-read entries for [seriesIds]
  Future<void> deleteWantToRead(
    Iterable<int> seriesIds, {
    required int serverInstanceId,
    required int userId,
  }) async {
    await (delete(wantToRead)..where(
          (tbl) =>
              tbl.serverInstanceId.equals(serverInstanceId) &
              tbl.userId.equals(userId) &
              tbl.seriesId.isIn(seriesIds),
        ))
        .go();
  }

  /// Upsert a series cover
  Future<void> upsertSeriesCover(
    SeriesCoversCompanion cover, {
    required int serverInstanceId,
  }) async {
    await into(seriesCovers).insertOnConflictUpdate(
      cover.copyWith(serverInstanceId: Value(serverInstanceId)),
    );
  }

  /// Upsert multiple series covers.
  Future<void> upsertSeriesCoversBatch(
    Iterable<SeriesCoversCompanion> covers, {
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

    await batch((b) => b.insertAllOnConflictUpdate(seriesCovers, scoped));
  }

  /// Set all isRecentlyUpdated flags to false for [userId]
  Future<void> clearIsRecentlyUpdated({
    required int serverInstanceId,
    required int userId,
  }) async {
    await (update(userSeries)..where(
          (row) =>
              row.serverInstanceId.equals(serverInstanceId) &
              row.userId.equals(userId) &
              row.isRecentlyUpdated.equals(true),
        ))
        .write(const UserSeriesCompanion(isRecentlyUpdated: Value(false)));
  }

  /// Clear all isRecentlyAdded flags for [userId]
  Future<void> clearIsRecentlyAdded({
    required int serverInstanceId,
    required int userId,
  }) async {
    await (update(userSeries)..where(
          (row) =>
              row.serverInstanceId.equals(serverInstanceId) &
              row.userId.equals(userId) &
              row.isRecentlyAdded.equals(true),
        ))
        .write(const UserSeriesCompanion(isRecentlyAdded: Value(false)));
  }

  Future<List<OnDeckRemovalData>> getDirtyOnDeckRemovalSeriesIds({
    required int serverInstanceId,
    required int userId,
  }) async {
    return await (select(onDeckRemoval)..where(
          (t) =>
              t.serverInstanceId.equals(serverInstanceId) &
              t.userId.equals(userId) &
              t.dirty.equals(true),
        ))
        .get();
  }

  /// Clear the want to read list
  Future<void> clearWantToRead({
    required int serverInstanceId,
    required int userId,
  }) async {
    await (delete(wantToRead)..where(
          (t) =>
              t.serverInstanceId.equals(serverInstanceId) &
              t.userId.equals(userId),
        ))
        .go();
  }

  /// Clear dirty flags for OnDeckRemoval entries for series [seriesIds]
  Future<void> clearDirtyOnDeckRemovalForSeries(
    Iterable<int> seriesIds, {
    required int serverInstanceId,
    required int userId,
  }) async {
    await transaction(() async {
      await chunkedOperation(
        items: seriesIds,
        operation: (batch) async {
          await (update(onDeckRemoval)..where(
                (tbl) =>
                    tbl.serverInstanceId.equals(serverInstanceId) &
                    tbl.userId.equals(userId) &
                    tbl.seriesId.isIn(batch),
              ))
              .write(const OnDeckRemovalCompanion(dirty: Value(false)));
        },
      );
    });
  }

  /// Remove on deck removal entry for series [seriesId] if present.
  Future<void> clearOnDeckRemovalForSeries(
    int seriesId, {
    required int serverInstanceId,
    required int userId,
  }) async {
    await (delete(onDeckRemoval)..where(
          (t) =>
              t.serverInstanceId.equals(serverInstanceId) &
              t.userId.equals(userId) &
              t.seriesId.equals(seriesId),
        ))
        .go();
  }

  /// Remove batch from on deck removal table for series [seriesIds] if present
  /// and clean.
  Future<void> clearOnDeckRemovalForSeriesBatch(
    Iterable<int> seriesIds, {
    required int serverInstanceId,
    required int userId,
    bool cleanOnly = true,
  }) async {
    final query = delete(onDeckRemoval)
      ..where(
        (tbl) =>
            tbl.serverInstanceId.equals(serverInstanceId) &
            tbl.userId.equals(userId) &
            tbl.seriesId.isIn(seriesIds),
      );

    if (cleanOnly) {
      query.where((tbl) => tbl.dirty.equals(false));
    }

    await query.go();
  }

  Future<void> upsertOnDeckRemovalBatch(
    Iterable<OnDeckRemovalCompanion> entries, {
    required int serverInstanceId,
    required int userId,
  }) async {
    final scoped = entries
        .map(
          (entry) => entry.copyWith(
            serverInstanceId: Value(serverInstanceId),
            userId: Value(userId),
          ),
        )
        .toList();
    if (scoped.isEmpty) return;
    await batch((b) => b.insertAllOnConflictUpdate(onDeckRemoval, scoped));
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
