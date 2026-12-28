import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/api/openapi.swagger.dart' show ProgressDto;
import 'package:kover/database/app_database.dart';
import 'package:kover/mapping/dto/progress_dto_mappings.dart';
import 'package:kover/models/enums/age_rating.dart';
import 'package:kover/models/enums/format.dart';
import 'package:kover/models/enums/library_type.dart';
import 'package:kover/models/enums/publication_status.dart';

void main() {
  late AppDatabase database;

  setUp(() {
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

  Future<void> seedSeries() async {
    final now = DateTime.utc(2026);
    await database
        .into(database.libraries)
        .insert(
          LibrariesCompanion.insert(
            id: const Value(1),
            name: 'Library',
            type: LibraryType.manga,
          ),
        );
    await database
        .into(database.series)
        .insert(
          SeriesCompanion.insert(
            id: const Value(1),
            libraryId: 1,
            name: 'Series',
            format: Format.epub,
            created: now,
          ),
        );
    await database.batch((batch) {
      batch.insertAll(database.volumes, [
        VolumesCompanion.insert(
          id: const Value(1),
          seriesId: 1,
          minNumber: 1,
          maxNumber: 1,
          pages: 10,
          created: now,
          lastModified: now,
        ),
        VolumesCompanion.insert(
          id: const Value(2),
          seriesId: 1,
          minNumber: -100000,
          maxNumber: -100000,
          pages: 10,
          created: now,
          lastModified: now,
        ),
        VolumesCompanion.insert(
          id: const Value(3),
          seriesId: 1,
          minNumber: 100000,
          maxNumber: 100000,
          pages: 10,
          created: now,
          lastModified: now,
        ),
      ]);
      batch.insertAll(database.chapters, [
        _chapter(id: 10, volumeId: 1, now: now),
        _chapter(id: 20, volumeId: 2, now: now),
        _chapter(id: 30, volumeId: 3, now: now, isSpecial: true),
      ]);
    });
  }

  test(
    'continuePoint prefers numbered volumes over loose-leaf chapters',
    () async {
      await seedSeries();

      final chapter = await database.readerDao
          .continuePoint(seriesId: 1)
          .getSingle();

      expect(chapter.id, 10);
    },
  );

  test('watchNextChapter orders loose-leaf chapters before specials', () async {
    await seedSeries();

    final chapter = await database.readerDao
        .watchNextChapter(seriesId: 1, chapterId: 10)
        .first;

    expect(chapter?.id, 20);
  });

  test(
    'watchPrevChapter orders loose-leaf chapters after numbered volumes',
    () async {
      await seedSeries();

      final chapter = await database.readerDao
          .watchPrevChapter(seriesId: 1, chapterId: 30)
          .first;

      expect(chapter?.id, 20);
    },
  );

  test('mergeProgressBatch ignores Kavita no-progress responses', () async {
    await seedSeries();

    final dirty = await database.readerDao.mergeProgressBatch([
      const ProgressDto(
        volumeId: 0,
        chapterId: 10,
        pageNum: 0,
        seriesId: 0,
        libraryId: 0,
      ).toReadingProgressCompanion(),
    ]);

    expect(dirty, isEmpty);
    expect(await database.readerDao.getProgress(10), isNull);
  });

  test('mergeProgressBatch stores unread progress with references', () async {
    await seedSeries();
    await database
        .into(database.readingProgress)
        .insert(
          ReadingProgressCompanion.insert(
            chapterId: const Value(10),
            volumeId: 1,
            seriesId: 1,
            libraryId: 1,
            pagesRead: const Value(4),
            lastModified: Value(DateTime.utc(2026, 1, 1)),
          ),
        );

    await database.readerDao.mergeProgressBatch([
      ReadingProgressCompanion(
        chapterId: const Value(10),
        volumeId: const Value(1),
        seriesId: const Value(1),
        libraryId: const Value(1),
        pagesRead: const Value(0),
        lastModified: Value(DateTime.utc(2026, 1, 2)),
        dirty: const Value(false),
      ),
    ]);

    expect((await database.readerDao.getProgress(10))?.pagesRead, 0);
  });
}

ChaptersCompanion _chapter({
  required int id,
  required int volumeId,
  required DateTime now,
  bool isSpecial = false,
}) {
  return ChaptersCompanion.insert(
    id: Value(id),
    volumeId: volumeId,
    seriesId: 1,
    format: Format.epub,
    minNumber: 0,
    maxNumber: 0,
    sortOrder: 1,
    pages: 10,
    wordCount: 0,
    ageRating: AgeRating.unknown,
    publicationStatus: PublicationStatus.unknown,
    releaseDate: now,
    created: now,
    lastModified: now,
    isSpecial: Value(isSpecial),
  );
}
