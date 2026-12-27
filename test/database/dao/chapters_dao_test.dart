import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/enums/age_rating.dart';
import 'package:kover/models/enums/format.dart';
import 'package:kover/models/enums/library_type.dart';
import 'package:kover/models/enums/publication_status.dart';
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
  });

  tearDown(() async {
    await database.close();
  });

  Future<void> insertChapter(
    int id, {
    required int seriesId,
    double minNumber = 0,
    int volumeId = 0,
  }) async {
    final now = DateTime.now();
    await seedScope(database);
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
    await database
        .into(database.chapters)
        .insert(
          ChaptersCompanion.insert(
            serverInstanceId: server,
            id: id,
            volumeId: volumeId,
            seriesId: seriesId,
            format: .epub,
            minNumber: minNumber,
            maxNumber: minNumber,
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

  group('ChaptersDao watchFilteredChapters downloadedOnly', () {
    test('returns only chapters with a downloaded page', () async {
      await insertChapter(10, seriesId: 1);
      await insertChapter(20, seriesId: 1);
      await insertChapter(30, seriesId: 1);

      await insertDownloadedPage(20);

      final result = await database.chaptersDao
          .watchFilteredChapters(
            serverInstanceId: server,
            userId: user,
            seriesId: 1,
            downloadedOnly: true,
          )
          .get();

      expect(result.map((c) => c.id).toSet(), equals({20}));
    });
  });

  group('ChaptersDao watchFilteredChapters volume scope', () {
    test('keeps single-volume book chapters when scoped to a volume', () async {
      await insertChapter(10, seriesId: 1, volumeId: 1, minNumber: -100000);

      final result = await database.chaptersDao
          .watchFilteredChapters(
            serverInstanceId: server,
            userId: user,
            seriesId: 1,
            volumeId: 1,
          )
          .get();

      expect(result.map((c) => c.id).toSet(), equals({10}));
    });

    test('excludes single-volume book chapters at series scope', () async {
      await insertChapter(10, seriesId: 1, volumeId: 1, minNumber: -100000);
      await insertChapter(20, seriesId: 1, volumeId: 1);

      final result = await database.chaptersDao
          .watchFilteredChapters(
            serverInstanceId: server,
            userId: user,
            seriesId: 1,
          )
          .get();

      expect(result.map((c) => c.id).toSet(), equals({20}));
    });
  });

  group('ChaptersDao getExistingChapterIds', () {
    test('returns all locally stored chapter ids', () async {
      await insertChapter(10, seriesId: 1);
      await insertChapter(20, seriesId: 1);

      final result = await database.chaptersDao.getExistingChapterIds(
        serverInstanceId: server,
        userId: user,
      );

      expect(result, equals({10, 20}));
    });
  });
}
