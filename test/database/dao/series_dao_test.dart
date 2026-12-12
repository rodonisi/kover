import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/chapters_dao.dart';
import 'package:kover/database/dao/series_dao.dart';
import 'package:kover/database/dao/volumes_dao.dart';
import 'package:kover/models/enums/age_rating.dart';
import 'package:kover/models/enums/format.dart';
import 'package:kover/models/enums/library_type.dart';
import 'package:kover/models/enums/person_role.dart';
import 'package:kover/models/enums/publication_status.dart';
import 'package:kover/utils/storage/storage_adapter.dart';

void main() {
  late AppDatabase database;

  setUp(() async {
    database = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
  });

  tearDown(() async {
    await database.close();
  });

  Future<void> insertLibrary(int id) async {
    await database
        .into(database.libraries)
        .insert(
          LibrariesCompanion.insert(
            id: Value(id),
            name: 'lib$id',
            type: LibraryType.manga,
          ),
        );
  }

  Future<void> insertSeries(
    int id, {
    DateTime? lastSynced,
    DateTime? lastChapterAdded,
    DateTime? remoteLastRead,
    int pages = 0,
  }) async {
    await database
        .into(database.series)
        .insert(
          SeriesCompanion(
            id: Value(id),
            libraryId: const Value(1),
            name: Value('name$id'),
            format: const Value(Format.epub),
            created: Value(DateTime.now()),
            pages: Value(pages),
            lastChapterAdded: Value.absentIfNull(lastChapterAdded),
            lastSynced: Value.absentIfNull(lastSynced),
            remoteLastRead: Value.absentIfNull(remoteLastRead),
          ),
        );
  }

  Future<void> insertParents({int seriesId = 1, int volumeId = 0}) async {
    final now = DateTime.now();
    await database
        .into(database.libraries)
        .insert(
          LibrariesCompanion.insert(
            id: const Value(1),
            name: 'L',
            type: LibraryType.manga,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await database
        .into(database.series)
        .insert(
          SeriesCompanion.insert(
            id: Value(seriesId),
            libraryId: 1,
            name: 'S$seriesId',
            format: Format.epub,
            created: now,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await database
        .into(database.volumes)
        .insert(
          VolumesCompanion.insert(
            id: Value(volumeId),
            seriesId: seriesId,
            minNumber: 0,
            maxNumber: 0,
            pages: 0,
            created: now,
            lastModified: now,
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  Future<void> insertChapter(
    int id, {
    required int seriesId,
    Format format = .epub,
    int volumeId = 0,
  }) async {
    await insertParents(seriesId: seriesId, volumeId: volumeId);
    await database
        .into(database.chapters)
        .insert(
          ChaptersCompanion.insert(
            id: Value(id),
            volumeId: volumeId,
            seriesId: seriesId,
            format: format,
            minNumber: 0,
            maxNumber: 0,
            sortOrder: 0,
            ageRating: AgeRating.unknown,
            publicationStatus: PublicationStatus.unknown,
            wordCount: 0,
            releaseDate: DateTime.now(),
            created: DateTime.now(),
            lastModified: DateTime.now(),
            pages: 3,
          ),
        );
  }

  Future<void> insertDownloadedPage(int chapterId) async {
    await database
        .into(database.downloadedPages)
        .insert(
          DownloadedPagesCompanion.insert(
            chapterId: chapterId,
            page: 0,
            path: StorageAdapter.chapterPageKey(chapterId, 0),
          ),
        );
  }

  Future<void> insertBookmark({
    required int seriesId,
    required int chapterId,
    int volumeId = 0,
    bool removed = false,
  }) async {
    await insertParents(seriesId: seriesId, volumeId: volumeId);
    await database
        .into(database.bookmarks)
        .insert(
          BookmarksCompanion.insert(
            seriesId: seriesId,
            volumeId: volumeId,
            chapterId: chapterId,
            page: 0,
            imageOffset: const Value(0),
            removed: Value(removed),
          ),
        );
  }

  Future<void> insertReadingProgress({
    required int chapterId,
    required int seriesId,
    required int pagesRead,
    int volumeId = 0,
  }) async {
    await insertParents(seriesId: seriesId, volumeId: volumeId);
    await database
        .into(database.readingProgress)
        .insert(
          ReadingProgressCompanion.insert(
            chapterId: Value(chapterId),
            volumeId: volumeId,
            seriesId: seriesId,
            libraryId: 1,
            pagesRead: Value(pagesRead),
            lastModified: Value(DateTime.now()),
          ),
        );
  }

  ChapterWithRelationsCompanion chapterWithProgress({
    required int id,
    required int seriesId,
    required int pagesRead,
    Format format = Format.epub,
    DateTime? remoteLastRead,
    int volumeId = 0,
  }) {
    return ChapterWithRelationsCompanion(
      chapter: ChaptersCompanion(
        id: Value(id),
        volumeId: Value(volumeId),
        seriesId: Value(seriesId),
        format: Value(format),
        minNumber: const Value(0),
        maxNumber: const Value(0),
        sortOrder: const Value(0),
        pages: const Value(10),
        wordCount: const Value(0),
        ageRating: const Value(AgeRating.unknown),
        releaseDate: Value(DateTime.now()),
        publicationStatus: const Value(PublicationStatus.unknown),
        created: Value(DateTime.now()),
        lastModified: Value(DateTime.now()),
        remotePagesRead: Value(pagesRead),
        remoteLastRead: Value.absentIfNull(remoteLastRead),
      ),
      writers: const [],
      coverArtists: const [],
      publishers: const [],
      characters: const [],
      pencillers: const [],
      inkers: const [],
      imprints: const [],
      colorists: const [],
      letterers: const [],
      editors: const [],
      translators: const [],
      teams: const [],
      locations: const [],
      genres: const [],
      tags: const [],
    );
  }

  SeriesDetailCompanions detailWithChapters(
    List<ChapterWithRelationsCompanion> chapters,
  ) {
    return SeriesDetailCompanions(
      seriesId: 1,
      storyline: const [],
      specials: const [],
      chapters: chapters,
      volumes: const [],
    );
  }

  group('SeriesDao', () {
    group('getOutdatedDetailsSeriesIds', () {
      test(
        'returns only series that are never synced or changed since sync',
        () async {
          await insertLibrary(1);

          final synced = DateTime(2024, 1, 1, 12);

          // never synced -> selected
          await insertSeries(1, lastSynced: null);
          // synced, no changes -> not selected
          await insertSeries(
            2,
            lastSynced: synced,
            lastChapterAdded: synced.subtract(const Duration(days: 1)),
          );
          // new chapter since sync -> selected
          await insertSeries(
            3,
            lastSynced: synced,
            lastChapterAdded: synced.add(const Duration(hours: 1)),
          );
          // new read since sync -> selected
          await insertSeries(
            4,
            lastSynced: synced,
            lastChapterAdded: synced,
            remoteLastRead: synced.add(const Duration(hours: 2)),
          );
          // unchanged -> not selected
          await insertSeries(
            5,
            lastSynced: synced,
            lastChapterAdded: synced,
            remoteLastRead: synced,
          );

          final result = await database.seriesDao.getOutdatedDetailsSeriesIds();

          expect(result.toSet(), equals({1, 3, 4}));
        },
      );
    });

    group('allSeries downloadedOnly', () {
      test('returns only series with a downloaded page', () async {
        await insertLibrary(1);

        await insertSeries(1);
        await insertSeries(2);
        await insertSeries(3);

        await insertChapter(10, seriesId: 1);
        await insertChapter(20, seriesId: 2);

        await insertDownloadedPage(10);

        final result = await database.seriesDao
            .allSeries(downloadedOnly: true)
            .get();

        expect(result.map((s) => s.id).toSet(), equals({1}));
      });

      test('emits again when a page is downloaded', () async {
        await insertLibrary(1);

        await insertSeries(1);
        await insertSeries(2);
        await insertChapter(10, seriesId: 1);
        await insertChapter(20, seriesId: 2);

        final stream = database.seriesDao
            .allSeries(downloadedOnly: true)
            .watch()
            .map((rows) => rows.map((s) => s.id).toSet());

        final completer = Completer<Set<int>>();
        final subscription = stream.listen((ids) {
          if (ids.contains(2) && !completer.isCompleted) {
            completer.complete(ids);
          }
        });

        await insertDownloadedPage(20);

        expect(
          await completer.future,
          equals({2}),
        );

        await subscription.cancel();
      });
    });

    group('allSeries bookmarkedOnly', () {
      test(
        'returns only series with a non-removed bookmark on an image chapter',
        () async {
          await insertLibrary(1);

          await insertSeries(1);
          await insertSeries(2);
          await insertSeries(3);

          await insertChapter(10, seriesId: 1, format: .image);
          await insertChapter(20, seriesId: 2, format: .epub);
          await insertChapter(30, seriesId: 3, format: .image);

          await insertBookmark(seriesId: 1, chapterId: 10);
          await insertBookmark(seriesId: 2, chapterId: 20);
          await insertBookmark(seriesId: 3, chapterId: 30, removed: true);

          final result = await database.seriesDao
              .allSeries(bookmarkedOnly: true)
              .get();

          expect(result.map((s) => s.id).toSet(), equals({1}));
        },
      );
    });

    group('watchOnDeck downloadedOnly', () {
      test('returns only on deck series with a downloaded page', () async {
        await insertLibrary(1);

        await insertSeries(1, pages: 10);
        await insertSeries(2, pages: 10);

        await insertChapter(10, seriesId: 1);
        await insertChapter(20, seriesId: 2);

        await insertReadingProgress(
          chapterId: 10,
          seriesId: 1,
          pagesRead: 2,
        );
        await insertReadingProgress(
          chapterId: 20,
          seriesId: 2,
          pagesRead: 2,
        );

        await insertDownloadedPage(10);

        final result = await database.seriesDao
            .watchOnDeck(downloadedOnly: true)
            .first;

        expect(result.map((s) => s.id).toSet(), equals({1}));
      });
    });

    group('upsertDetailsBatch progress', () {
      test('seeds progress for chapters with read pages', () async {
        await insertLibrary(1);
        await insertSeries(1);
        await insertParents(seriesId: 1);

        final remoteLastRead = DateTime(2024, 1, 1);

        await database.seriesDao.upsertDetailsBatch([
          detailWithChapters([
            chapterWithProgress(
              id: 10,
              seriesId: 1,
              pagesRead: 2,
              remoteLastRead: remoteLastRead,
            ),
            chapterWithProgress(id: 20, seriesId: 1, pagesRead: 0),
            chapterWithProgress(
              id: 30,
              seriesId: 1,
              pagesRead: 3,
              format: Format.image,
            ),
          ]),
        ]);

        final progress = await database.select(database.readingProgress).get();

        expect(progress, hasLength(2));

        final epub = progress.singleWhere((p) => p.chapterId == 10);
        expect(epub.seriesId, 1);
        expect(epub.libraryId, 1);
        expect(epub.pagesRead, 2);
        expect(epub.lastModified, remoteLastRead);

        final image = progress.singleWhere((p) => p.chapterId == 30);
        expect(image.pagesRead, 3);
      });

      test('does not overwrite existing local progress', () async {
        await insertLibrary(1);
        await insertSeries(1);
        await insertChapter(10, seriesId: 1);
        await insertReadingProgress(
          chapterId: 10,
          seriesId: 1,
          pagesRead: 1,
        );

        await database.seriesDao.upsertDetailsBatch([
          detailWithChapters([
            chapterWithProgress(id: 10, seriesId: 1, pagesRead: 2),
          ]),
        ]);

        final progress = await database
            .select(database.readingProgress)
            .getSingle();

        expect(progress.pagesRead, 1);
      });
    });

    group('reconcileWantToReadFromSeriesBatch', () {
      test('deletes clean rows and preserves dirty rows', () async {
        await insertLibrary(1);
        await insertSeries(1);
        await insertSeries(2);
        await insertSeries(3);

        await database
            .into(database.wantToRead)
            .insert(
              const WantToReadCompanion(
                seriesId: Value(1),
                isWantToRead: Value(true),
              ),
            );
        await database
            .into(database.wantToRead)
            .insert(
              const WantToReadCompanion(
                seriesId: Value(2),
                isWantToRead: Value(false),
                dirty: Value(true),
              ),
            );
        await database
            .into(database.wantToRead)
            .insert(
              const WantToReadCompanion(
                seriesId: Value(3),
                isWantToRead: Value(true),
                dirty: Value(true),
              ),
            );

        await database.seriesDao.reconcileWantToReadFromSeriesBatch([
          SeriesCompanion(
            id: const Value(2),
            libraryId: const Value(1),
            name: const Value('remote2'),
            format: const Value(Format.epub),
            created: Value(DateTime(2024)),
          ),
          SeriesCompanion(
            id: const Value(3),
            libraryId: const Value(1),
            name: const Value('remote3'),
            format: const Value(Format.epub),
            created: Value(DateTime(2024)),
          ),
          SeriesCompanion(
            id: const Value(4),
            libraryId: const Value(1),
            name: const Value('remote4'),
            format: const Value(Format.epub),
            created: Value(DateTime(2024)),
          ),
        ]);

        final rows = await database.select(database.wantToRead).get();

        expect(rows.map((row) => row.seriesId), unorderedEquals([2, 3, 4]));

        final removed = rows.singleWhere((row) => row.seriesId == 2);
        expect(removed.isWantToRead, isFalse);
        expect(removed.dirty, isTrue);

        final added = rows.singleWhere((row) => row.seriesId == 3);
        expect(added.isWantToRead, isTrue);
        expect(added.dirty, isTrue);

        final remote = rows.singleWhere((row) => row.seriesId == 4);
        expect(remote.isWantToRead, isTrue);
        expect(remote.dirty, isFalse);

        final seriesIds = (await database.select(database.series).get()).map(
          (series) => series.id,
        );
        expect(seriesIds, contains(4));
      });
    });

    group('foreign keys', () {
      Future<void> insertVolume(int id, {required int seriesId}) async {
        await database
            .into(database.volumes)
            .insert(
              VolumesCompanion.insert(
                id: Value(id),
                seriesId: seriesId,
                minNumber: 1,
                maxNumber: 1,
                pages: 10,
                created: DateTime.now(),
                lastModified: DateTime.now(),
              ),
            );
      }

      test(
        'cascades volume deletion to chapters, progress and bookmarks',
        () async {
          await insertLibrary(1);
          await insertSeries(1);
          await insertVolume(5, seriesId: 1);
          await insertChapter(10, seriesId: 1, volumeId: 5);
          await insertReadingProgress(
            chapterId: 10,
            seriesId: 1,
            pagesRead: 1,
            volumeId: 5,
          );
          await insertBookmark(seriesId: 1, chapterId: 10, volumeId: 5);

          await (database.delete(
            database.volumes,
          )..where((t) => t.id.equals(5))).go();

          expect(await database.select(database.chapters).get(), isEmpty);
          expect(
            await database.select(database.readingProgress).get(),
            isEmpty,
          );
          expect(await database.select(database.bookmarks).get(), isEmpty);
        },
      );

      test('cascades series deletion through metadata links', () async {
        await insertLibrary(1);
        await insertSeries(1);
        await database
            .into(database.seriesMetadata)
            .insert(
              SeriesMetadataCompanion.insert(
                id: const Value(1),
                seriesId: 1,
                ageRating: AgeRating.unknown,
                maxCount: 1,
                totalCount: 1,
                publicationStatus: PublicationStatus.unknown,
              ),
            );
        await database
            .into(database.people)
            .insert(PeopleCompanion.insert(id: const Value(1), name: 'p'));
        await database
            .into(database.seriesPeopleRoles)
            .insert(
              SeriesPeopleRolesCompanion.insert(
                seriesMetadataId: 1,
                personId: 1,
                role: PersonRole.writer,
              ),
            );

        await (database.delete(
          database.series,
        )..where((t) => t.id.equals(1))).go();

        expect(await database.select(database.seriesMetadata).get(), isEmpty);
        expect(
          await database.select(database.seriesPeopleRoles).get(),
          isEmpty,
        );
        expect(await database.select(database.people).get(), hasLength(1));
      });

      test('stores the parent volume before its chapters', () async {
        await insertLibrary(1);
        await insertSeries(1);

        await database.seriesDao.upsertDetailsBatch([
          SeriesDetailCompanions(
            seriesId: 1,
            storyline: const [],
            specials: const [],
            chapters: [
              chapterWithProgress(
                id: 10,
                seriesId: 1,
                pagesRead: 1,
                volumeId: 112,
              ),
            ],
            volumes: [
              VolumeWithChaptersCompanion(
                volume: VolumesCompanion.insert(
                  id: const Value(112),
                  seriesId: 1,
                  minNumber: -100000,
                  maxNumber: -100000,
                  pages: 10,
                  created: DateTime.now(),
                  lastModified: DateTime.now(),
                ),
                chapters: const [],
              ),
            ],
          ),
        ]);

        final chapter = await database.select(database.chapters).getSingle();
        expect(chapter.volumeId, 112);
        expect(
          (await database.select(database.readingProgress).getSingle())
              .volumeId,
          112,
        );
      });

      test('clearDb removes all content with foreign keys enabled', () async {
        await insertLibrary(1);
        await insertSeries(1);
        await insertVolume(5, seriesId: 1);
        await insertChapter(10, seriesId: 1, volumeId: 5);
        await insertReadingProgress(
          chapterId: 10,
          seriesId: 1,
          pagesRead: 1,
          volumeId: 5,
        );
        await insertBookmark(seriesId: 1, chapterId: 10, volumeId: 5);
        await insertDownloadedPage(10);
        await database
            .into(database.seriesMetadata)
            .insert(
              SeriesMetadataCompanion.insert(
                id: const Value(1),
                seriesId: 1,
                ageRating: AgeRating.unknown,
                maxCount: 1,
                totalCount: 1,
                publicationStatus: PublicationStatus.unknown,
              ),
            );
        await database
            .into(database.people)
            .insert(PeopleCompanion.insert(id: const Value(1), name: 'p'));
        await database
            .into(database.seriesPeopleRoles)
            .insert(
              SeriesPeopleRolesCompanion.insert(
                seriesMetadataId: 1,
                personId: 1,
                role: PersonRole.writer,
              ),
            );

        await database.clearDb();

        for (final table in <TableInfo<Table, Object>>[
          database.libraries,
          database.series,
          database.volumes,
          database.chapters,
          database.readingProgress,
          database.bookmarks,
          database.downloadedPages,
          database.seriesMetadata,
          database.seriesPeopleRoles,
          database.people,
        ]) {
          expect(
            await database.select(table).get(),
            isEmpty,
            reason: table.actualTableName,
          );
        }
      });
    });
  });
}
