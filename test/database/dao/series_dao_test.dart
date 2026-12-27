import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:fake_async/fake_async.dart';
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
import 'package:kover/utils/constants/data_constants.dart';
import 'package:kover/utils/storage/storage_adapter.dart';

import '../../helpers/database_scope.dart';

void main() {
  const server = testServerInstanceId;
  const user = testUserId;
  late AppDatabase database;

  setUp(() async {
    database = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await seedScope(database);
  });

  tearDown(() async {
    await database.close();
  });

  Future<void> insertLibrary(int id) async {
    await database
        .into(database.libraries)
        .insert(
          LibrariesCompanion.insert(
            serverInstanceId: server,
            id: id,
            name: 'lib$id',
            type: LibraryType.manga,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await database
        .into(database.userLibraries)
        .insert(
          UserLibrariesCompanion.insert(
            userId: user,
            serverInstanceId: server,
            libraryId: id,
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  Future<void> insertSeries(
    int id, {
    String? name,
    DateTime? lastSynced,
    DateTime? lastChapterAdded,
    DateTime? remoteLastRead,
    int pages = 0,
  }) async {
    await database
        .into(database.series)
        .insert(
          SeriesCompanion(
            serverInstanceId: const Value(server),
            id: Value(id),
            libraryId: const Value(1),
            name: Value(name ?? 'name$id'),
            sortName: name == null ? const Value.absent() : Value(name),
            format: const Value(Format.epub),
            created: Value(DateTime.now()),
            pages: Value(pages),
            lastChapterAdded: Value.absentIfNull(lastChapterAdded),
          ),
        );
    await database
        .into(database.userSeries)
        .insert(
          UserSeriesCompanion.insert(
            userId: user,
            serverInstanceId: server,
            seriesId: id,
            lastSynced: Value.absentIfNull(lastSynced),
            remoteLastRead: Value.absentIfNull(remoteLastRead),
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  Future<void> insertParents({int seriesId = 1, int volumeId = 0}) async {
    final now = DateTime.now();
    await database
        .into(database.libraries)
        .insert(
          LibrariesCompanion.insert(
            serverInstanceId: server,
            id: 1,
            name: 'L',
            type: LibraryType.manga,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await database
        .into(database.userLibraries)
        .insert(
          UserLibrariesCompanion.insert(
            userId: user,
            serverInstanceId: server,
            libraryId: 1,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await database
        .into(database.series)
        .insert(
          SeriesCompanion.insert(
            serverInstanceId: server,
            id: seriesId,
            libraryId: 1,
            name: 'S$seriesId',
            format: Format.epub,
            created: now,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await database
        .into(database.userSeries)
        .insert(
          UserSeriesCompanion.insert(
            userId: user,
            serverInstanceId: server,
            seriesId: seriesId,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await database
        .into(database.volumes)
        .insert(
          VolumesCompanion.insert(
            serverInstanceId: server,
            id: volumeId,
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
            serverInstanceId: server,
            id: id,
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
    await database
        .into(database.userChapters)
        .insert(
          UserChaptersCompanion.insert(
            userId: user,
            serverInstanceId: server,
            chapterId: id,
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  Future<void> insertDownloadedPage(int chapterId) async {
    await database
        .into(database.downloadedPages)
        .insert(
          DownloadedPagesCompanion.insert(
            serverInstanceId: server,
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
            serverInstanceId: server,
            userId: user,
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
    DateTime? lastModified,
  }) async {
    await insertParents(seriesId: seriesId, volumeId: volumeId);
    await database
        .into(database.readingProgress)
        .insert(
          ReadingProgressCompanion.insert(
            userId: user,
            serverInstanceId: server,
            chapterId: chapterId,
            volumeId: volumeId,
            seriesId: seriesId,
            libraryId: 1,
            pagesRead: Value(pagesRead),
            lastModified: Value(lastModified ?? DateTime.now()),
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
        serverInstanceId: const Value(server),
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
      ),
      userChapter: UserChaptersCompanion.insert(
        userId: user,
        serverInstanceId: server,
        chapterId: id,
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

  Future<void> seedOnDeckSeries(
    int id, {
    String? name,
    int pages = 10,
    int pagesRead = 2,
    DateTime? lastRead,
    DateTime? lastChapterAdded,
  }) async {
    await insertLibrary(1);
    await insertSeries(
      id,
      name: name,
      pages: pages,
      lastChapterAdded: lastChapterAdded,
    );
    await insertChapter(id * 10, seriesId: id);
    await insertReadingProgress(
      chapterId: id * 10,
      seriesId: id,
      pagesRead: pagesRead,
      lastModified: lastRead,
    );
  }

  Future<void> insertServerSettings({
    int progressDays = DataConstants.onDeckProgressDays,
    int updateDays = DataConstants.onDeckUpdateDays,
  }) async {
    await database
        .into(database.userSettings)
        .insertOnConflictUpdate(
          UserSettingsCompanion.insert(
            userId: const Value(user),
            onDeckProgressDays: Value(progressDays),
            onDeckUpdateDays: Value(updateDays),
          ),
        );
  }

  Future<void> insertOnDeckRemoval(int seriesId) async {
    await database
        .into(database.onDeckRemoval)
        .insert(
          OnDeckRemovalCompanion.insert(
            userId: user,
            serverInstanceId: server,
            seriesId: seriesId,
          ),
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

          final result = await database.seriesDao.getOutdatedDetailsSeriesIds(
            serverInstanceId: server,
            userId: user,
          );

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
            .allSeries(
              serverInstanceId: server,
              userId: user,
              downloadedOnly: true,
            )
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
            .allSeries(
              serverInstanceId: server,
              userId: user,
              downloadedOnly: true,
            )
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
              .allSeries(
                serverInstanceId: server,
                userId: user,
                bookmarkedOnly: true,
              )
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
            .watchOnDeck(
              serverInstanceId: server,
              userId: user,
              downloadedOnly: true,
            )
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

        await database.seriesDao.upsertDetailsBatch(
          serverInstanceId: server,
          userId: user,
          [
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
          ],
        );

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

        await database.seriesDao.upsertDetailsBatch(
          serverInstanceId: server,
          userId: user,
          [
            detailWithChapters([
              chapterWithProgress(id: 10, seriesId: 1, pagesRead: 2),
            ]),
          ],
        );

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
                userId: Value(user),
                serverInstanceId: Value(server),
                seriesId: Value(1),
                isWantToRead: Value(true),
              ),
            );
        await database
            .into(database.wantToRead)
            .insert(
              const WantToReadCompanion(
                userId: Value(user),
                serverInstanceId: Value(server),
                seriesId: Value(2),
                isWantToRead: Value(false),
                dirty: Value(true),
              ),
            );
        await database
            .into(database.wantToRead)
            .insert(
              const WantToReadCompanion(
                userId: Value(user),
                serverInstanceId: Value(server),
                seriesId: Value(3),
                isWantToRead: Value(true),
                dirty: Value(true),
              ),
            );

        await database.seriesDao.reconcileWantToReadFromSeriesBatch(
          serverInstanceId: server,
          userId: user,
          [
            SeriesCompanion(
              serverInstanceId: const Value(server),
              id: const Value(2),
              libraryId: const Value(1),
              name: const Value('remote2'),
              format: const Value(Format.epub),
              created: Value(DateTime(2024)),
            ),
            SeriesCompanion(
              serverInstanceId: const Value(server),
              id: const Value(3),
              libraryId: const Value(1),
              name: const Value('remote3'),
              format: const Value(Format.epub),
              created: Value(DateTime(2024)),
            ),
            SeriesCompanion(
              serverInstanceId: const Value(server),
              id: const Value(4),
              libraryId: const Value(1),
              name: const Value('remote4'),
              format: const Value(Format.epub),
              created: Value(DateTime(2024)),
            ),
          ],
        );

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
                serverInstanceId: server,
                id: id,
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
                serverInstanceId: server,
                id: 1,
                seriesId: 1,
                ageRating: AgeRating.unknown,
                maxCount: 1,
                totalCount: 1,
                publicationStatus: PublicationStatus.unknown,
              ),
            );
        await database
            .into(database.people)
            .insert(
              PeopleCompanion.insert(
                serverInstanceId: server,
                id: 1,
                name: 'p',
              ),
            );
        await database
            .into(database.seriesPeopleRoles)
            .insert(
              SeriesPeopleRolesCompanion.insert(
                serverInstanceId: server,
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

        await database.seriesDao.upsertDetailsBatch(
          serverInstanceId: server,
          userId: user,
          [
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
                    serverInstanceId: server,
                    id: 112,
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
          ],
        );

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
                serverInstanceId: server,
                id: 1,
                seriesId: 1,
                ageRating: AgeRating.unknown,
                maxCount: 1,
                totalCount: 1,
                publicationStatus: PublicationStatus.unknown,
              ),
            );
        await database
            .into(database.people)
            .insert(
              PeopleCompanion.insert(
                serverInstanceId: server,
                id: 1,
                name: 'p',
              ),
            );
        await database
            .into(database.seriesPeopleRoles)
            .insert(
              SeriesPeopleRolesCompanion.insert(
                serverInstanceId: server,
                seriesMetadataId: 1,
                personId: 1,
                role: PersonRole.writer,
              ),
            );

        await database.clearDb(serverInstanceId: server);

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

    group('on deck query', () {
      test(
        'watchOnDeck emits empty after clearDb without resubscribing',
        () async {
          await seedOnDeckSeries(1);

          final emissions = <List<int>>[];
          final subscription = database.seriesDao
              .watchOnDeck(serverInstanceId: server, userId: user)
              .listen(
                (rows) => emissions.add(rows.map((s) => s.id).toList()),
              );
          addTearDown(subscription.cancel);

          await pumpEventQueue();
          expect(
            emissions,
            equals([
              [1],
            ]),
          );

          await database.clearDb(serverInstanceId: server);
          await pumpEventQueue();

          expect(emissions.last, isEmpty);
        },
      );

      group('cutoff evaluation', () {
        late DateTime now;
        late SeriesDao dao;

        setUp(() {
          now = DateTime(2026, 1, 10, 12);
          dao = SeriesDao(database, clock: () => now);
        });

        test('includes entries at and after the cutoffs', () async {
          final progressCutoff = now.subtract(
            const Duration(days: DataConstants.onDeckProgressDays),
          );
          final updateCutoff = now.subtract(
            const Duration(days: DataConstants.onDeckUpdateDays),
          );
          final old = DateTime(2024);

          await seedOnDeckSeries(
            1,
            lastRead: progressCutoff.subtract(const Duration(seconds: 1)),
            lastChapterAdded: old,
          );
          await seedOnDeckSeries(
            2,
            lastRead: progressCutoff,
            lastChapterAdded: old,
          );
          await seedOnDeckSeries(
            3,
            lastRead: progressCutoff.add(const Duration(seconds: 1)),
            lastChapterAdded: old,
          );
          await seedOnDeckSeries(
            4,
            lastRead: old,
            lastChapterAdded: updateCutoff.subtract(
              const Duration(seconds: 1),
            ),
          );
          await seedOnDeckSeries(
            5,
            lastRead: old,
            lastChapterAdded: updateCutoff,
          );
          await seedOnDeckSeries(
            6,
            lastRead: old,
            lastChapterAdded: updateCutoff.add(const Duration(seconds: 1)),
          );

          final expected = {2, 3, 5, 6};

          final fetched = await dao.getOnDeck(
            serverInstanceId: server,
            userId: user,
          );
          expect(fetched.map((s) => s.id).toSet(), equals(expected));

          final watched = await dao
              .watchOnDeck(serverInstanceId: server, userId: user)
              .first;
          expect(watched.map((s) => s.id).toSet(), equals(expected));
        });

        test(
          'advancing clock expires entries on write or stream reopen',
          () async {
            await insertServerSettings(progressDays: 1, updateDays: 1);
            await seedOnDeckSeries(
              1,
              lastRead: now.subtract(const Duration(hours: 1)),
              lastChapterAdded: DateTime(2024),
            );

            expect(
              (await dao.getOnDeck(
                serverInstanceId: server,
                userId: user,
              )).map((s) => s.id),
              equals([1]),
            );

            final emissions = <List<int>>[];
            final subscription = dao
                .watchOnDeck(serverInstanceId: server, userId: user)
                .listen(
                  (rows) => emissions.add(rows.map((s) => s.id).toList()),
                );
            addTearDown(subscription.cancel);
            await pumpEventQueue();
            expect(emissions.last, equals([1]));

            now = now.add(const Duration(days: 2));

            expect(
              await dao.getOnDeck(serverInstanceId: server, userId: user),
              isEmpty,
            );

            await (database.update(database.series)
                  ..where((tbl) => tbl.id.equals(1)))
                .write(const SeriesCompanion(name: Value('renamed')));
            await pumpEventQueue();
            expect(emissions.last, isEmpty);

            expect(
              await dao
                  .watchOnDeck(serverInstanceId: server, userId: user)
                  .first,
              isEmpty,
            );
          },
        );

        test(
          'settings changes re-filter watched results and delete uses defaults',
          () async {
            await seedOnDeckSeries(
              1,
              lastRead: now.subtract(const Duration(days: 10)),
              lastChapterAdded: DateTime(2024),
            );

            final emissions = <List<int>>[];
            final subscription = dao
                .watchOnDeck(serverInstanceId: server, userId: user)
                .listen(
                  (rows) => emissions.add(rows.map((s) => s.id).toList()),
                );
            addTearDown(subscription.cancel);

            await pumpEventQueue();
            expect(emissions.last, equals([1]));

            await insertServerSettings(progressDays: 5, updateDays: 7);
            await pumpEventQueue();
            expect(emissions.last, isEmpty);

            await insertServerSettings(progressDays: 20, updateDays: 7);
            await pumpEventQueue();
            expect(emissions.last, equals([1]));

            await insertServerSettings(progressDays: 5, updateDays: 7);
            await pumpEventQueue();
            expect(emissions.last, isEmpty);

            await (database.delete(
              database.userSettings,
            )..where((tbl) => tbl.userId.equals(user))).go();
            await pumpEventQueue();
            expect(emissions.last, equals([1]));
          },
        );

        test('update days setting re-filters watched results', () async {
          await seedOnDeckSeries(
            1,
            lastRead: DateTime(2024),
            lastChapterAdded: now.subtract(const Duration(days: 10)),
          );

          final emissions = <List<int>>[];
          final subscription = dao
              .watchOnDeck(serverInstanceId: server, userId: user)
              .listen(
                (rows) => emissions.add(rows.map((s) => s.id).toList()),
              );
          addTearDown(subscription.cancel);

          await pumpEventQueue();
          expect(emissions.last, isEmpty);

          await insertServerSettings(progressDays: 30, updateDays: 15);
          await pumpEventQueue();
          expect(emissions.last, equals([1]));

          await (database.delete(
            database.userSettings,
          )..where((tbl) => tbl.userId.equals(user))).go();
          await pumpEventQueue();
          expect(emissions.last, isEmpty);
        });
      });

      test(
        'reacts to watched table writes and ignores unrelated writes',
        () async {
          await seedOnDeckSeries(1);

          final emissions = <List<int>>[];
          final subscription = database.seriesDao
              .watchOnDeck(serverInstanceId: server, userId: user)
              .listen(
                (rows) => emissions.add(rows.map((s) => s.id).toList()),
              );
          addTearDown(subscription.cancel);

          await pumpEventQueue();
          expect(
            emissions,
            equals([
              [1],
            ]),
          );

          Future<void> expectEmission(
            Future<void> Function() write,
            List<int> expected,
          ) async {
            final before = emissions.length;
            await write();
            await pumpEventQueue();
            expect(emissions.length, greaterThan(before));
            expect(emissions.last, equals(expected));
          }

          await expectEmission(() => insertSeries(2), [1]);

          await expectEmission(
            () =>
                (database.update(database.series)
                      ..where((tbl) => tbl.id.equals(1)))
                    .write(const SeriesCompanion(name: Value('renamed'))),
            [1],
          );

          await expectEmission(
            () => (database.delete(
              database.series,
            )..where((tbl) => tbl.id.equals(2))).go(),
            [1],
          );

          await expectEmission(
            () =>
                (database.update(database.readingProgress)
                      ..where((tbl) => tbl.chapterId.equals(10)))
                    .write(const ReadingProgressCompanion(pagesRead: Value(3))),
            [1],
          );

          await expectEmission(
            () => (database.delete(
              database.readingProgress,
            )..where((tbl) => tbl.chapterId.equals(10))).go(),
            [],
          );

          await expectEmission(
            () => insertReadingProgress(
              chapterId: 10,
              seriesId: 1,
              pagesRead: 2,
            ),
            [1],
          );

          await expectEmission(
            () =>
                (database.update(
                  database.libraries,
                )..where((tbl) => tbl.id.equals(1))).write(
                  const LibrariesCompanion(includeInDashboard: Value(false)),
                ),
            [],
          );

          await expectEmission(
            () =>
                (database.update(
                  database.libraries,
                )..where((tbl) => tbl.id.equals(1))).write(
                  const LibrariesCompanion(includeInDashboard: Value(true)),
                ),
            [1],
          );

          await expectEmission(() => insertOnDeckRemoval(1), []);

          await expectEmission(
            () => (database.delete(
              database.onDeckRemoval,
            )..where((tbl) => tbl.seriesId.equals(1))).go(),
            [1],
          );

          await expectEmission(
            () => insertServerSettings(progressDays: 30, updateDays: 7),
            [1],
          );

          await expectEmission(
            () => insertServerSettings(progressDays: 1, updateDays: 1),
            [1],
          );

          await expectEmission(
            () => (database.delete(
              database.userSettings,
            )..where((tbl) => tbl.userId.equals(user))).go(),
            [1],
          );

          final before = emissions.length;
          await database
              .into(database.riverpodStorage)
              .insert(
                RiverpodStorageCompanion.insert(key: 'k', data: 'v'),
              );
          await pumpEventQueue();
          expect(emissions.length, equals(before));
        },
      );

      test(
        'watchOnDeck and getOnDeck match eligibility, search, sort and dedup',
        () async {
          final now = DateTime(2026, 1, 10, 12);
          final dao = SeriesDao(database, clock: () => now);

          await seedOnDeckSeries(
            1,
            name: 'Alpha',
            pages: 10,
            pagesRead: 2,
            lastRead: now.subtract(const Duration(days: 1)),
            lastChapterAdded: now.subtract(const Duration(days: 1)),
          );
          await insertChapter(11, seriesId: 1);
          await insertReadingProgress(
            chapterId: 11,
            seriesId: 1,
            pagesRead: 2,
            lastModified: now.subtract(const Duration(days: 2)),
          );

          await seedOnDeckSeries(
            2,
            name: 'Beta',
            lastRead: now.subtract(const Duration(days: 40)),
            lastChapterAdded: DateTime(2024),
          );

          await seedOnDeckSeries(
            3,
            name: 'Gamma',
            lastRead: DateTime(2024),
            lastChapterAdded: now.subtract(const Duration(days: 2)),
          );

          await seedOnDeckSeries(
            4,
            name: 'Delta',
            lastRead: now.subtract(const Duration(hours: 1)),
            lastChapterAdded: now.subtract(const Duration(hours: 1)),
          );
          await insertOnDeckRemoval(4);

          await seedOnDeckSeries(
            5,
            name: 'Epsilon',
            pages: 10,
            pagesRead: 10,
            lastRead: now.subtract(const Duration(hours: 1)),
          );

          await seedOnDeckSeries(
            6,
            name: 'Zeta',
            lastRead: now.subtract(const Duration(hours: 5)),
            lastChapterAdded: now.subtract(const Duration(days: 3)),
          );
          await insertDownloadedPage(60);

          final fetched = await dao.getOnDeck(
            serverInstanceId: server,
            userId: user,
          );
          final watched = await dao
              .watchOnDeck(serverInstanceId: server, userId: user)
              .first;

          expect(fetched.map((s) => s.id).toList(), equals([6, 1, 3]));
          expect(
            watched.map((s) => s.id).toList(),
            equals(fetched.map((s) => s.id).toList()),
          );
          expect(
            watched.where((s) => s.id == 1),
            hasLength(1),
          );

          final downloaded = await dao
              .watchOnDeck(
                serverInstanceId: server,
                userId: user,
                downloadedOnly: true,
              )
              .first;
          expect(downloaded.map((s) => s.id).toList(), equals([6]));

          final search = await dao
              .watchOnDeck(
                serverInstanceId: server,
                userId: user,
                query: 'Alpha',
              )
              .first;
          expect(search.map((s) => s.id).toList(), equals([1]));

          final sorted = await dao
              .watchOnDeck(
                serverInstanceId: server,
                userId: user,
                orderBy: .name,
                direction: .ascending,
              )
              .first;
          expect(sorted.map((s) => s.id).toList(), equals([1, 3, 6]));

          final descending = await dao
              .watchOnDeck(
                serverInstanceId: server,
                userId: user,
                orderBy: .name,
                direction: .descending,
              )
              .first;
          expect(descending.map((s) => s.id).toList(), equals([6, 3, 1]));

          await insertServerSettings(progressDays: 2, updateDays: 1);
          final filtered = await dao.getOnDeck(
            serverInstanceId: server,
            userId: user,
          );
          final filteredWatched = await dao
              .watchOnDeck(serverInstanceId: server, userId: user)
              .first;
          expect(filtered.map((s) => s.id).toList(), equals([6, 1]));
          expect(
            filteredWatched.map((s) => s.id).toList(),
            equals(filtered.map((s) => s.id).toList()),
          );
        },
      );

      test('schedules no timers', () async {
        await insertLibrary(1);
        await seedOnDeckSeries(1);

        fakeAsync((async) {
          final subscription = database.seriesDao
              .watchOnDeck(serverInstanceId: server, userId: user)
              .listen((_) {});
          async.flushMicrotasks();

          expect(async.pendingTimers, isEmpty);

          subscription.cancel();
          async.flushMicrotasks();
        });
      });
    });
  });
}
