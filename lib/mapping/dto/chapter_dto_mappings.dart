import 'package:drift/drift.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/chapters_dao.dart';
import 'package:kover/mapping/dto/age_rating_mappings.dart';
import 'package:kover/mapping/dto/person_dto_mappings.dart';
import 'package:kover/mapping/dto/publication_status_mappings.dart';
import 'package:kover/models/enums/format.dart';
import 'package:kover/utils/extensions/date_time.dart';

extension ChapterDtoMappings on ChapterDto {
  static Iterable<PeopleCompanion> convertPersonDtoList(
    Iterable<PersonDto>? l, {
    required int serverInstanceId,
  }) {
    return (l ?? []).map(
      (e) => e.toPeopleCompanion(serverInstanceId: serverInstanceId),
    );
  }

  ChapterWithRelationsCompanion toChapterCompanions({
    required int serverInstanceId,
    required int userId,
  }) {
    final genresList = genres?.toList() ?? [];
    final tagsList = tags?.toList() ?? [];

    return ChapterWithRelationsCompanion(
      chapter: ChaptersCompanion(
        serverInstanceId: Value(serverInstanceId),
        id: Value(id!),
        volumeId: Value(volumeId!),
        title: Value(title),
        titleName: Value(titleName),
        description: Value(summary),
        summary: Value(summary),
        isbn: Value(isbn),
        format: Value(
          format != null ? Format.fromDtoFormat(format!) : .unknown,
        ),
        language: Value.absentIfNull(language),
        minNumber: Value(minNumber!),
        maxNumber: Value(maxNumber!),
        sortOrder: Value.absentIfNull(sortOrder),
        pages: Value(pages!),
        wordCount: Value.absentIfNull(wordCount),
        minHoursToRead: Value.absentIfNull(minHoursToRead),
        maxHoursToRead: Value.absentIfNull(maxHoursToRead),
        avgHoursToRead: Value.absentIfNull(avgHoursToRead),
        ageRating: Value(ageRating?.toLocal() ?? .unknown),
        isSpecial: Value.absentIfNull(isSpecial),
        releaseDate: Value.absentIfNull(releaseDate?.normalizeUtc()),
        publicationStatus: Value(
          publicationStatus?.toLocal() ?? .unknown,
        ),
        webLinks: Value.absentIfNull(webLinks),
        totalReads: Value.absentIfNull(totalReads),
        created: Value.absentIfNull(createdUtc?.normalizeUtc()),
        lastModified: Value.absentIfNull(lastModifiedUtc?.normalizeUtc()),
      ),
      userChapter: UserChaptersCompanion.insert(
        userId: userId,
        serverInstanceId: serverInstanceId,
        chapterId: id!,
        remotePagesRead: Value(pagesRead),
        remoteLastRead: Value(
          lastReadingProgressUtc?.normalizeUtc(),
        ),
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
