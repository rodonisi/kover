import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/series_dao.dart';
import 'package:kover/database/tables/genres.dart';
import 'package:kover/database/tables/people.dart';
import 'package:kover/database/tables/series_genres.dart';
import 'package:kover/database/tables/series.dart';
import 'package:kover/database/tables/series_metadata.dart';
import 'package:kover/database/tables/series_people_roles.dart';
import 'package:kover/database/tables/series_tags.dart';
import 'package:kover/database/tables/tags.dart';
import 'package:kover/database/tables/user_series.dart';
import 'package:kover/models/enums/person_role.dart';
import 'package:rxdart/rxdart.dart';

part 'series_metadata_dao.g.dart';

@DriftAccessor(
  tables: [
    SeriesMetadata,
    People,
    Genres,
    Tags,
    SeriesPeopleRoles,
    SeriesGenres,
    SeriesTags,
    Series,
    UserSeries,
  ],
)
class SeriesMetadataDao extends DatabaseAccessor<AppDatabase>
    with _$SeriesMetadataDaoMixin {
  SeriesMetadataDao(super.attachedDatabase);

  /// Get series metadata for series [seriesId] visible to the active user.
  Stream<SeriesMetadataWithRelations> watchSeriesMetadata(
    int seriesId, {
    required int serverInstanceId,
    required int userId,
  }) {
    final metadataQuery =
        select(seriesMetadata).join([
          innerJoin(
            series,
            series.serverInstanceId.equalsExp(
                  seriesMetadata.serverInstanceId,
                ) &
                series.id.equalsExp(seriesMetadata.seriesId),
          ),
          innerJoin(
            userSeries,
            userSeries.serverInstanceId.equalsExp(series.serverInstanceId) &
                userSeries.seriesId.equalsExp(series.id),
          ),
        ])..where(
          seriesMetadata.serverInstanceId.equals(serverInstanceId) &
              seriesMetadata.seriesId.equals(seriesId) &
              userSeries.userId.equals(userId) &
              series.id.isInQuery(
                db.seriesDao.visibleSeriesIds(
                  serverInstanceId: serverInstanceId,
                  userId: userId,
                ),
              ),
        );

    return metadataQuery.watchSingleOrNull().whereNotNull().switchMap((row) {
      final metadata = row.readTable(seriesMetadata);
      final tagsStream =
          (select(tags).join([
                innerJoin(
                  seriesTags,
                  seriesTags.serverInstanceId.equalsExp(
                        tags.serverInstanceId,
                      ) &
                      seriesTags.tagId.equalsExp(tags.id),
                ),
              ])..where(
                seriesTags.serverInstanceId.equals(
                      metadata.serverInstanceId,
                    ) &
                    seriesTags.seriesMetadataId.equals(metadata.id),
              ))
              .watch()
              .map(
                (rows) => rows.map((r) => r.readTable(tags)).toList(),
              );

      final genresStream =
          (select(genres).join([
                innerJoin(
                  seriesGenres,
                  seriesGenres.serverInstanceId.equalsExp(
                        genres.serverInstanceId,
                      ) &
                      seriesGenres.genreId.equalsExp(genres.id),
                ),
              ])..where(
                seriesGenres.serverInstanceId.equals(
                      metadata.serverInstanceId,
                    ) &
                    seriesGenres.seriesMetadataId.equals(metadata.id),
              ))
              .watch()
              .map(
                (rows) => rows.map((r) => r.readTable(genres)).toList(),
              );

      final peopleStream =
          (select(people).join([
                innerJoin(
                  seriesPeopleRoles,
                  seriesPeopleRoles.serverInstanceId.equalsExp(
                        people.serverInstanceId,
                      ) &
                      seriesPeopleRoles.personId.equalsExp(people.id),
                ),
              ])..where(
                seriesPeopleRoles.serverInstanceId.equals(
                      metadata.serverInstanceId,
                    ) &
                    seriesPeopleRoles.seriesMetadataId.equals(metadata.id),
              ))
              .watch()
              .map((rows) {
                final map = <PersonRole, List<PeopleData>>{};
                for (final row in rows) {
                  final person = row.readTable(people);
                  final role = row.readTable(seriesPeopleRoles).role;
                  map.putIfAbsent(role, () => []).add(person);
                }
                return map;
              });

      return Rx.combineLatest3(tagsStream, genresStream, peopleStream, (
        t,
        g,
        p,
      ) {
        return SeriesMetadataWithRelations(
          metadata: metadata,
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
    });
  }

  /// Get the list of series ids without metadata visible to the active user.
  Future<List<int>> getMissingSeriesIds({
    required int serverInstanceId,
    required int userId,
  }) async {
    final query =
        select(series).join([
            innerJoin(
              userSeries,
              userSeries.serverInstanceId.equalsExp(series.serverInstanceId) &
                  userSeries.seriesId.equalsExp(series.id),
            ),
            leftOuterJoin(
              seriesMetadata,
              seriesMetadata.serverInstanceId.equalsExp(
                    series.serverInstanceId,
                  ) &
                  seriesMetadata.seriesId.equalsExp(series.id),
            ),
          ])
          ..where(
            series.serverInstanceId.equals(serverInstanceId) &
                userSeries.userId.equals(userId) &
                series.id.isInQuery(
                  db.seriesDao.visibleSeriesIds(
                    serverInstanceId: serverInstanceId,
                    userId: userId,
                  ),
                ),
          )
          ..where(
            seriesMetadata.seriesId.isNull() |
                seriesMetadata.lastUpdated.isSmallerThan(
                  series.lastChapterAdded,
                ),
          )
          ..orderBy([
            OrderingTerm.desc(userSeries.isRecentlyAdded),
            OrderingTerm.desc(series.lastChapterAdded),
          ]);

    return await query.map((row) => row.readTable(series).id).get();
  }

  /// Upsert batch of [SeriesMetadataCompanions]
  Future<void> upsertMetadataBatch(
    Iterable<SeriesMetadataCompanions> metadata, {
    required int serverInstanceId,
  }) async {
    final items = metadata
        .map(
          (m) => SeriesMetadataCompanions(
            metadata: m.metadata.copyWith(
              serverInstanceId: Value(serverInstanceId),
            ),
            genres: m.genres.map(
              (g) => g.copyWith(serverInstanceId: Value(serverInstanceId)),
            ),
            writers: m.writers.map(
              (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
            ),
            coverArtists: m.coverArtists.map(
              (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
            ),
            publishers: m.publishers.map(
              (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
            ),
            characters: m.characters.map(
              (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
            ),
            pencillers: m.pencillers.map(
              (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
            ),
            inkers: m.inkers.map(
              (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
            ),
            imprints: m.imprints.map(
              (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
            ),
            colorists: m.colorists.map(
              (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
            ),
            letterers: m.letterers.map(
              (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
            ),
            editors: m.editors.map(
              (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
            ),
            translators: m.translators.map(
              (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
            ),
            teams: m.teams.map(
              (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
            ),
            locations: m.locations.map(
              (p) => p.copyWith(serverInstanceId: Value(serverInstanceId)),
            ),
            tags: m.tags.map(
              (t) => t.copyWith(serverInstanceId: Value(serverInstanceId)),
            ),
          ),
        )
        .toList();
    if (items.isEmpty) return;
    final meta = items.map((m) => m.metadata);
    final metadataIds = items.map((m) => m.metadata.id.value);
    final ps = items
        .expand(
          (m) => [
            ...m.writers,
            ...m.coverArtists,
            ...m.publishers,
            ...m.characters,
            ...m.pencillers,
            ...m.inkers,
            ...m.imprints,
            ...m.colorists,
            ...m.letterers,
            ...m.editors,
            ...m.translators,
            ...m.teams,
            ...m.locations,
          ],
        )
        .toList();
    final peopleLinks = items.expand((m) => m.seriesPeopleRoles).toList();
    final gs = items.expand((m) => m.genres).toList();
    final genresLinks = items.expand((m) => m.seriesGenres).toList();
    final ts = items.expand((m) => m.tags).toList();
    final tagsLinks = items.expand((m) => m.seriesTags).toList();

    await batch((batch) {
      batch.deleteWhere(
        seriesPeopleRoles,
        (t) =>
            t.serverInstanceId.equals(serverInstanceId) &
            t.seriesMetadataId.isIn(metadataIds),
      );
      batch.deleteWhere(
        seriesGenres,
        (t) =>
            t.serverInstanceId.equals(serverInstanceId) &
            t.seriesMetadataId.isIn(metadataIds),
      );
      batch.deleteWhere(
        seriesTags,
        (t) =>
            t.serverInstanceId.equals(serverInstanceId) &
            t.seriesMetadataId.isIn(metadataIds),
      );
      batch.insertAllOnConflictUpdate(seriesMetadata, meta);
      batch.insertAllOnConflictUpdate(people, ps);
      batch.insertAllOnConflictUpdate(seriesPeopleRoles, peopleLinks);
      batch.insertAllOnConflictUpdate(genres, gs);
      batch.insertAllOnConflictUpdate(seriesGenres, genresLinks);
      batch.insertAllOnConflictUpdate(tags, ts);
      batch.insertAllOnConflictUpdate(seriesTags, tagsLinks);
    });
  }

  Future<void> upsertMetadataAndDetails({
    required int serverInstanceId,
    required int userId,
    required SeriesMetadataCompanions metadata,
    required SeriesDetailCompanions details,
  }) async {
    await transaction(() async {
      await upsertMetadataBatch([metadata], serverInstanceId: serverInstanceId);
      await attachedDatabase.seriesDao.upsertDetailsBatch(
        [details],
        serverInstanceId: serverInstanceId,
        userId: userId,
      );
    });
  }
}

class const SeriesMetadataWithRelations({
  required final SeriesMetadataData metadata,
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

class const SeriesMetadataCompanions({
  required final SeriesMetadataCompanion metadata,
  required final Iterable<GenresCompanion> genres,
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
  required final Iterable<TagsCompanion> tags,
}) {
  SeriesPeopleRolesCompanion _mappingWithRole(
    PeopleCompanion person,
    PersonRole role,
  ) {
    return SeriesPeopleRolesCompanion.insert(
      serverInstanceId: metadata.serverInstanceId.value,
      seriesMetadataId: metadata.id.value,
      personId: person.id.value,
      role: role,
    );
  }
}

extension on SeriesMetadataCompanions {
  Iterable<SeriesPeopleRolesCompanion> get seriesPeopleRoles {
    return [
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
  }

  Iterable<SeriesGenresCompanion> get seriesGenres {
    return genres.map(
      (g) => SeriesGenresCompanion.insert(
        serverInstanceId: metadata.serverInstanceId.value,
        seriesMetadataId: metadata.id.value,
        genreId: g.id.value,
      ),
    );
  }

  Iterable<SeriesTagsCompanion> get seriesTags {
    return tags.map(
      (t) => SeriesTagsCompanion.insert(
        serverInstanceId: metadata.serverInstanceId.value,
        seriesMetadataId: metadata.id.value,
        tagId: t.id.value,
      ),
    );
  }
}
