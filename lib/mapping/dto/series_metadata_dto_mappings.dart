import 'package:drift/drift.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/series_metadata_dao.dart';
import 'package:kover/mapping/dto/age_rating_mappings.dart';
import 'package:kover/mapping/dto/person_dto_mappings.dart';
import 'package:kover/mapping/dto/publication_status_mappings.dart';

extension SeriesMetadataDtoMappings on SeriesMetadataDto {
  static Iterable<PeopleCompanion> convertPersonDtoList(
    Iterable<PersonDto>? l, {
    required int serverInstanceId,
  }) {
    return (l ?? []).map(
      (e) => e.toPeopleCompanion(serverInstanceId: serverInstanceId),
    );
  }

  SeriesMetadataCompanions toSeriesMetadataCompanions({
    required int serverInstanceId,
  }) {
    final genresList = genres?.toList() ?? [];
    final tagsList = tags?.toList() ?? [];

    return SeriesMetadataCompanions(
      metadata: SeriesMetadataCompanion.insert(
        serverInstanceId: serverInstanceId,
        id: id!,
        seriesId: seriesId!,
        summary: Value(summary),
        ageRating: ageRating?.toLocal() ?? .unknown,
        releaseYear: Value(releaseYear),
        language: Value(language),
        lastUpdated: Value(DateTime.timestamp()),
        maxCount: maxCount ?? 0,
        totalCount: totalCount ?? 0,
        publicationStatus: publicationStatus?.toLocal() ?? .unknown,
      ),
      writers: convertPersonDtoList(
        writers,
        serverInstanceId: serverInstanceId,
      ),
      coverArtists: convertPersonDtoList(
        coverArtists,
        serverInstanceId: serverInstanceId,
      ),
      publishers: convertPersonDtoList(
        publishers,
        serverInstanceId: serverInstanceId,
      ),
      characters: convertPersonDtoList(
        characters,
        serverInstanceId: serverInstanceId,
      ),
      pencillers: convertPersonDtoList(
        pencillers,
        serverInstanceId: serverInstanceId,
      ),
      inkers: convertPersonDtoList(
        inkers,
        serverInstanceId: serverInstanceId,
      ),
      imprints: convertPersonDtoList(
        imprints,
        serverInstanceId: serverInstanceId,
      ),
      colorists: convertPersonDtoList(
        colorists,
        serverInstanceId: serverInstanceId,
      ),
      letterers: convertPersonDtoList(
        letterers,
        serverInstanceId: serverInstanceId,
      ),
      editors: convertPersonDtoList(
        editors,
        serverInstanceId: serverInstanceId,
      ),
      translators: convertPersonDtoList(
        translators,
        serverInstanceId: serverInstanceId,
      ),
      teams: convertPersonDtoList(
        teams,
        serverInstanceId: serverInstanceId,
      ),
      locations: convertPersonDtoList(
        locations,
        serverInstanceId: serverInstanceId,
      ),
      genres: genresList
          .map(
            (genre) => GenresCompanion.insert(
              serverInstanceId: serverInstanceId,
              id: genre.id!,
              label: genre.title!,
            ),
          )
          .toList(),
      tags: tagsList
          .map(
            (tag) => TagsCompanion.insert(
              serverInstanceId: serverInstanceId,
              id: tag.id!,
              label: tag.title!,
            ),
          )
          .toList(),
    );
  }
}
