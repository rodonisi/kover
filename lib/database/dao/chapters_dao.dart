import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/list_query_helpers.dart';
import 'package:kover/database/tables/chapter_covers.dart';
import 'package:kover/database/tables/chapter_genres.dart';
import 'package:kover/database/tables/chapter_people_roles.dart';
import 'package:kover/database/tables/chapter_tags.dart';
import 'package:kover/database/tables/chapters.dart';
import 'package:kover/database/tables/download.dart';
import 'package:kover/database/tables/genres.dart';
import 'package:kover/database/tables/libraries.dart';
import 'package:kover/database/tables/people.dart';
import 'package:kover/database/tables/progress.dart';
import 'package:kover/database/tables/series.dart';
import 'package:kover/database/tables/series_metadata.dart';
import 'package:kover/database/tables/tags.dart';
import 'package:kover/mapping/enums/sort_direction.dart';
import 'package:kover/models/enums/order_by_option.dart';
import 'package:kover/models/enums/person_role.dart';
import 'package:kover/models/enums/sort_direction.dart';
import 'package:kover/utils/constants/data_constants.dart';
import 'package:rxdart/rxdart.dart';

part 'chapters_dao.g.dart';

enum ChapterKind {
  chapters,
  storyline,
  specials,
}

@DriftAccessor(
  tables: [
    Chapters,
    ChapterCovers,
    ReadingProgress,
    Series,
    Libraries,
    People,
    Genres,
    Tags,
    ChapterPeopleRoles,
    ChapterGenres,
    ChapterTags,
    DownloadedPages,
  ],
)
class ChaptersDao extends DatabaseAccessor<AppDatabase>
    with _$ChaptersDaoMixin {
  ChaptersDao(super.attachedDatabase);

  /// Whether chapter has at least one page stored locally.
  Expression<bool> get _hasDownloads => chapters.id.isInQuery(
    selectOnly(downloadedPages)..addColumns([downloadedPages.chapterId]),
  );

  Expression<bool> _matchesChapterToken(String token) =>
      containsAny(token, [chapters.title, chapters.titleName, chapters.isbn]);

  Expression<bool> _matchesChapterQuery(String query) =>
      matchesAllTokens(query, _matchesChapterToken);

  /// Get a [SingleOrNullSelectable] for chapter [chapterId]
  Selectable<Chapter> chapter(int chapterId) {
    return managers.chapters.filter((f) => f.id.equals(chapterId));
  }

  /// Get the IDs of all chapters stored locally.
  Future<Set<int>> getExistingChapterIds() async {
    final query = selectOnly(chapters)..addColumns([chapters.id]);
    final ids = await query.map((row) => row.read(chapters.id)!).get();
    return ids.toSet();
  }

  /// Search chapters by [query]. Optionally filter by [volumeId] and/or [seriesId]
  Future<List<Chapter>> searchChapters(
    String query, {
    int? volumeId,
    int? seriesId,
  }) async {
    if (query.trim().isEmpty) return [];

    final titles = [chapters.title, chapters.titleName];
    final titleRank = titleMatchRank(query, titles);
    final matchesSearch = matchesTokensWithParent(
      query,
      _matchesChapterToken,
      db.seriesDao.matchesSeriesToken,
    );

    final q =
        select(chapters).join([
          innerJoin(series, series.id.equalsExp(chapters.seriesId)),
          innerJoin(libraries, libraries.id.equalsExp(series.libraryId)),
          leftOuterJoin(db.volumes, db.volumes.id.equalsExp(chapters.volumeId)),
        ])..where(
          libraries.includeInSearch.equals(true) & matchesSearch,
        );

    if (volumeId != null) {
      q.where(chapters.volumeId.equals(volumeId));
    }

    if (seriesId != null) {
      q.where(chapters.seriesId.equals(seriesId));
    }

    q.orderBy([
      .asc(titleRank),
      .asc(db.volumes.minNumber),
      .asc(chapters.sortOrder),
      .asc(chapters.seriesId),
      .asc(chapters.titleName),
      .asc(chapters.title),
    ]);

    return await q.map((row) => row.readTable(chapters)).get();
  }

  /// Watch chapters for series [seriesId], sliced by [kind], optionally
  /// restricted to [volumeId], filtered by [query] (chapter title), excluding
  /// fully read chapters when [hideRead] is true, and excluding chapters
  /// without any downloaded page when [downloadedOnly] is true.
  MultiSelectable<Chapter> watchFilteredChapters({
    required int seriesId,
    int? volumeId,
    ChapterKind kind = .chapters,
    String query = '',
    OrderedSortOption orderBy = .sortOrder,
    SortDirection direction = .ascending,
    bool hideRead = false,
    bool downloadedOnly = false,
  }) {
    final pagesReadSum = readingProgress.pagesRead.sum();

    final q = select(chapters).join([
      leftOuterJoin(
        readingProgress,
        readingProgress.chapterId.equalsExp(chapters.id),
      ),
    ]);

    q.where(
      chapters.seriesId.equals(seriesId) &
          switch (kind) {
            // Single-volume "book" chapters (minNumber == -100000) are surfaced
            // as volumes at series level, so they are excluded there. When
            // scoped to a volume they are the actual chapters and must be kept.
            .chapters =>
              volumeId == null
                  ? chapters.minNumber.isBiggerThanValue(
                      DataConstants.singleVolumeChapterMinNumber,
                    )
                  : const Constant(true),
            .storyline => chapters.isStoryline.equals(true),
            .specials => chapters.isSpecial.equals(true),
          },
    );

    if (volumeId != null) {
      q.where(chapters.volumeId.equals(volumeId));
    }

    if (query.isNotEmpty) {
      q.where(_matchesChapterQuery(query));
    }

    if (downloadedOnly) {
      q.where(_hasDownloads);
    }

    q
      ..orderBy([
        OrderingTerm(
          expression: switch (orderBy) {
            .sortOrder => chapters.sortOrder,
            .name => chapters.title,
            .progress => pagesReadSum,
            .lastRead => readingProgress.lastModified.max(),
            .dateAdded => chapters.created,
            .dateUpdated => chapters.lastModified,
          },
          mode: direction.toOrderingMode(),
        ),
      ])
      ..groupBy(
        [chapters.id],
        having: hideRead
            ? hasUnreadProgress(pagesReadSum, chapters.pages)
            : null,
      );

    return q.map((row) => row.readTable(chapters));
  }

  /// Watch pages read for chapter [chapterId]
  Stream<int?> watchPagesRead({required int chapterId}) {
    final query = selectOnly(readingProgress)
      ..where(readingProgress.chapterId.equals(chapterId))
      ..addColumns([readingProgress.pagesRead]);

    return query.watchSingleOrNull().map(
      (row) => row?.read(readingProgress.pagesRead),
    );
  }

  /// Get [SingleOrNullSelectable] cover for chapter [chapterId]. Returns null if no cover is present
  SingleOrNullSelectable<ChapterCover?> chapterCover({required int chapterId}) {
    return managers.chapterCovers.filter((f) => f.chapterId.id(chapterId));
  }

  /// Get the list chapter ids missing a cover
  Future<List<int>> getMissingCovers() async {
    final query = select(chapters).join([
      leftOuterJoin(
        chapterCovers,
        chapterCovers.chapterId.equalsExp(chapters.id),
      ),
    ]);

    query.where(chapterCovers.chapterId.isNull());

    return await query.map((row) => row.readTable(chapters).id).get();
  }

  /// Upsert a chapter cover
  Future<void> upsertChapterCover(ChapterCoversCompanion cover) async {
    await into(chapterCovers).insertOnConflictUpdate(cover);
  }

  /// Upsert multiple chapter covers in a single batch to avoid per-insert
  /// [notifyUpdates] cascades that can block the main thread.
  Future<void> upsertChapterCoversBatch(
    Iterable<ChapterCoversCompanion> covers,
  ) async {
    if (covers.isEmpty) return;

    await batch((b) => b.insertAllOnConflictUpdate(chapterCovers, covers));
  }

  /// Watch relations (tags, genres, people) for chapter [chapterId]
  Stream<ChapterRelations> watchChapterRelations(int chapterId) {
    final tagsStream =
        (select(tags).join([
          innerJoin(chapterTags, chapterTags.tagId.equalsExp(tags.id)),
        ])..where(chapterTags.chapterId.equals(chapterId))).watch().map(
          (rows) => rows.map((r) => r.readTable(tags)).toList(),
        );

    final genresStream =
        (select(genres).join([
          innerJoin(
            chapterGenres,
            chapterGenres.genreId.equalsExp(genres.id),
          ),
        ])..where(chapterGenres.chapterId.equals(chapterId))).watch().map(
          (rows) => rows.map((r) => r.readTable(genres)).toList(),
        );

    final peopleStream =
        (select(people).join([
          innerJoin(
            chapterPeopleRoles,
            chapterPeopleRoles.personId.equalsExp(people.id),
          ),
        ])..where(chapterPeopleRoles.chapterId.equals(chapterId))).watch().map((
          rows,
        ) {
          final map = <PersonRole, List<PeopleData>>{};
          for (final row in rows) {
            final person = row.readTable(people);
            final role = row.readTable(chapterPeopleRoles).role;
            map.putIfAbsent(role, () => []).add(person);
          }
          return map;
        });

    return Rx.combineLatest3(tagsStream, genresStream, peopleStream, (t, g, p) {
      return ChapterRelations(
        tags: t,
        genres: g,
        writers: p[PersonRole.writer] ?? [],
        publishers: p[PersonRole.publisher] ?? [],
        characters: p[PersonRole.character] ?? [],
        coverArtists: p[PersonRole.coverArtist] ?? [],
        pencillers: p[PersonRole.penciller] ?? [],
        inkers: p[PersonRole.inker] ?? [],
        imprints: p[PersonRole.imprint] ?? [],
        colorists: p[PersonRole.colorist] ?? [],
        letterers: p[PersonRole.letterer] ?? [],
        editors: p[PersonRole.editor] ?? [],
        translators: p[PersonRole.translator] ?? [],
        teams: p[PersonRole.team] ?? [],
        locations: p[PersonRole.location] ?? [],
      );
    });
  }
}

class const ChapterRelations({
  required final List<PeopleData> writers,
  required final List<PeopleData> coverArtists,
  required final List<PeopleData> publishers,
  required final List<PeopleData> characters,
  required final List<PeopleData> pencillers,
  required final List<PeopleData> inkers,
  required final List<PeopleData> imprints,
  required final List<PeopleData> colorists,
  required final List<PeopleData> letterers,
  required final List<PeopleData> editors,
  required final List<PeopleData> translators,
  required final List<PeopleData> teams,
  required final List<PeopleData> locations,
  required final List<Genre> genres,
  required final List<Tag> tags,
});

class const ChapterWithRelationsCompanion({
  required final ChaptersCompanion chapter,
  required final Iterable<PeopleCompanion> writers,
  required final Iterable<PeopleCompanion> coverArtists,
  required final Iterable<PeopleCompanion> publishers,
  required final Iterable<PeopleCompanion> characters,
  required final Iterable<PeopleCompanion> pencillers,
  required final Iterable<PeopleCompanion> inkers,
  required final Iterable<PeopleCompanion> imprints,
  required final Iterable<PeopleCompanion> colorists,
  required final Iterable<PeopleCompanion> letterers,
  required final Iterable<PeopleCompanion> editors,
  required final Iterable<PeopleCompanion> translators,
  required final Iterable<PeopleCompanion> teams,
  required final Iterable<PeopleCompanion> locations,
  required final Iterable<GenresCompanion> genres,
  required final Iterable<TagsCompanion> tags,
}) {
  ChapterPeopleRolesCompanion _mappingWithRole(
    PeopleCompanion person,
    PersonRole role,
  ) {
    return ChapterPeopleRolesCompanion.insert(
      chapterId: chapter.id.value,
      personId: person.id.value,
      role: role,
    );
  }

  Iterable<ChapterPeopleRolesCompanion> get chapterPeopleRoles => [
    ...writers.map((p) => _mappingWithRole(p, .writer)),
    ...coverArtists.map((p) => _mappingWithRole(p, .coverArtist)),
    ...publishers.map((p) => _mappingWithRole(p, .publisher)),
    ...characters.map((p) => _mappingWithRole(p, .character)),
    ...pencillers.map((p) => _mappingWithRole(p, .penciller)),
    ...inkers.map((p) => _mappingWithRole(p, .inker)),
    ...imprints.map((p) => _mappingWithRole(p, .imprint)),
    ...colorists.map((p) => _mappingWithRole(p, .colorist)),
    ...letterers.map((p) => _mappingWithRole(p, .letterer)),
    ...editors.map((p) => _mappingWithRole(p, .editor)),
    ...translators.map((p) => _mappingWithRole(p, .translator)),
    ...teams.map((p) => _mappingWithRole(p, .team)),
    ...locations.map((p) => _mappingWithRole(p, .location)),
  ];

  Iterable<ChapterGenresCompanion> get chapterGenres {
    return genres.map(
      (g) => ChapterGenresCompanion.insert(
        chapterId: chapter.id.value,
        genreId: g.id.value,
      ),
    );
  }

  Iterable<ChapterTagsCompanion> get chapterTags {
    return tags.map(
      (t) => ChapterTagsCompanion.insert(
        chapterId: chapter.id.value,
        tagId: t.id.value,
      ),
    );
  }

  ChapterWithRelationsCompanion replace({
    Value<int>? seriesId,
    Value<bool>? isStoryline,
    Value<bool>? isSpecial,
    Value<int>? volumeId,
  }) {
    var next = chapter;
    if (seriesId != null ||
        isStoryline != null ||
        isSpecial != null ||
        volumeId != null) {
      next = next.copyWith(
        seriesId: seriesId,
        isStoryline: isStoryline,
        isSpecial: isSpecial,
        volumeId: volumeId,
      );
    }
    return ChapterWithRelationsCompanion(
      chapter: next,
      writers: writers,
      coverArtists: coverArtists,
      publishers: publishers,
      characters: characters,
      pencillers: pencillers,
      inkers: inkers,
      imprints: imprints,
      colorists: colorists,
      letterers: letterers,
      editors: editors,
      translators: translators,
      teams: teams,
      locations: locations,
      genres: genres,
      tags: tags,
    );
  }
}
