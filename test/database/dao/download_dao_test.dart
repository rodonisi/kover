import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:fake_async/fake_async.dart';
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
  late AppDatabase database;

  setUp(() async {
    database = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        // Recommended for widget tests to avoid test errors.
        closeStreamsSynchronously: true,
      ),
    );

    await seedScope(database);

    // Parent rows referenced by the chapter fixtures below.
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
        );
    for (final seriesId in [0, 1, 2]) {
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
          );
    }
    for (final (volumeId, seriesId) in [(0, 0), (1, 1), (2, 1), (3, 2)]) {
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
          );
    }
    await database
        .into(database.chapters)
        .insert(
          ChaptersCompanion.insert(
            serverInstanceId: server,
            id: 42,
            volumeId: 0,
            seriesId: 0,
            format: .epub,
            minNumber: 0,
            maxNumber: 0,
            sortOrder: 0,
            ageRating: AgeRating.unknown,
            publicationStatus: PublicationStatus.unknown,
            wordCount: 0,
            releaseDate: now,
            created: now,
            lastModified: now,
            pages: 3,
          ),
        );
  });

  tearDown(() async {
    await database.close();
  });

  group('DownloadDao', () {
    group('isChapterDownloaded', () {
      test(
        'when all pages of a chapter are downloaded, then returns true',
        () {
          fakeAsync((async) {
            bool? result;
            const chapterId = 0;

            database
                .into(database.chapters)
                .insert(
                  ChaptersCompanion.insert(
                    serverInstanceId: server,
                    id: chapterId,
                    volumeId: 0,
                    seriesId: 0,
                    format: .epub,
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

            for (var i = 0; i < 3; i++) {
              database
                  .into(database.downloadedPages)
                  .insert(
                    DownloadedPagesCompanion.insert(
                      serverInstanceId: server,
                      chapterId: chapterId,
                      page: i,
                      path: StorageAdapter.chapterPageKey(chapterId, i),
                    ),
                  );
            }

            database.downloadDao
                .isChapterDownloaded(
                  serverInstanceId: server,
                  chapterId: chapterId,
                )
                .getSingle()
                .then((v) => result = v);

            async.flushMicrotasks();

            expect(result, isTrue);
          });
        },
      );

      test(
        'when a pdf format has one page of one downloaded, then returns true',
        () {
          fakeAsync((async) {
            bool? result;
            const chapterId = 0;

            database
                .into(database.chapters)
                .insert(
                  ChaptersCompanion.insert(
                    serverInstanceId: server,
                    id: chapterId,
                    volumeId: 0,
                    seriesId: 0,
                    format: .pdf,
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

            database
                .into(database.downloadedPages)
                .insert(
                  DownloadedPagesCompanion.insert(
                    serverInstanceId: server,
                    chapterId: chapterId,
                    page: 0,
                    path: StorageAdapter.chapterPageKey(chapterId, 0),
                  ),
                );

            database.downloadDao
                .isChapterDownloaded(
                  serverInstanceId: server,
                  chapterId: chapterId,
                )
                .getSingle()
                .then((v) => result = v);

            async.flushMicrotasks();

            expect(result, isTrue);
          });
        },
      );

      test(
        'when not all pages of a chapter are downloaded, then returns false',
        () {
          fakeAsync((async) {
            bool? result;
            const chapterId = 0;

            database
                .into(database.chapters)
                .insert(
                  ChaptersCompanion.insert(
                    serverInstanceId: server,
                    id: chapterId,
                    volumeId: 0,
                    seriesId: 0,
                    format: .epub,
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

            for (var i = 0; i < 2; i++) {
              database
                  .into(database.downloadedPages)
                  .insert(
                    DownloadedPagesCompanion.insert(
                      serverInstanceId: server,
                      chapterId: chapterId,
                      page: i,
                      path: StorageAdapter.chapterPageKey(chapterId, i),
                    ),
                  );
            }

            database.downloadDao
                .isChapterDownloaded(
                  serverInstanceId: server,
                  chapterId: chapterId,
                )
                .getSingle()
                .then((v) => result = v);

            async.flushMicrotasks();

            expect(result, isFalse);
          });
        },
      );

      test(
        'when a pdf is not downloaded, then returns false',
        () {
          fakeAsync((async) {
            bool? result;
            const chapterId = 0;

            database
                .into(database.chapters)
                .insert(
                  ChaptersCompanion.insert(
                    serverInstanceId: server,
                    id: chapterId,
                    volumeId: 0,
                    seriesId: 0,
                    format: .pdf,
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

            database.downloadDao
                .isChapterDownloaded(
                  serverInstanceId: server,
                  chapterId: chapterId,
                )
                .getSingle()
                .then((v) => result = v);

            async.flushMicrotasks();

            expect(result, isFalse);
          });
        },
      );
    });

    group('downloadedPageNumbers', () {
      test('returns stored page indices, including holes', () async {
        const chapterId = 42;

        for (final page in [0, 2, 3]) {
          await database
              .into(database.downloadedPages)
              .insert(
                DownloadedPagesCompanion.insert(
                  serverInstanceId: server,
                  chapterId: chapterId,
                  page: page,
                  path: StorageAdapter.chapterPageKey(chapterId, page),
                ),
              );
        }

        final pages = await database.downloadDao.downloadedPageNumbers(
          serverInstanceId: server,
          chapterId: chapterId,
        );

        expect(pages, {0, 2, 3});
      });
    });

    group('chapter without downloaded pages', () {
      test('isChapterDownloaded returns false', () async {
        const chapterId = 42;

        final downloaded = await database.downloadDao
            .isChapterDownloaded(
              serverInstanceId: server,
              chapterId: chapterId,
            )
            .getSingle();

        expect(downloaded, isFalse);
      });

      test('dowloadPercent returns 0', () async {
        const chapterId = 42;

        final percent = await database.downloadDao
            .dowloadPercent(
              serverInstanceId: server,
              chapterId: chapterId,
            )
            .getSingle();

        expect(percent, 0.0);
      });
    });

    group('deleteVolume and deleteSeries', () {
      test('deletes pages and returns chapter ids', () async {
        final now = DateTime.utc(2026);
        for (final (id, volId, serId) in [(10, 1, 1), (11, 2, 1), (20, 3, 2)]) {
          await database
              .into(database.chapters)
              .insert(
                ChaptersCompanion.insert(
                  serverInstanceId: server,
                  id: id,
                  volumeId: volId,
                  seriesId: serId,
                  format: .image,
                  minNumber: 1,
                  maxNumber: 1,
                  sortOrder: 1,
                  ageRating: AgeRating.unknown,
                  publicationStatus: PublicationStatus.unknown,
                  wordCount: 0,
                  releaseDate: now,
                  created: now,
                  lastModified: now,
                  pages: 1,
                ),
              );
          await database.downloadDao.insertPage(
            serverInstanceId: server,
            DownloadedPagesCompanion.insert(
              serverInstanceId: server,
              chapterId: id,
              page: 0,
              path: StorageAdapter.chapterPageKey(id, 0),
            ),
          );
        }

        final volIds = await database.downloadDao.deleteVolume(
          serverInstanceId: server,
          volumeId: 1,
        );
        expect(volIds, [10]);
        expect(
          await database.downloadDao.downloadedPageNumbers(
            serverInstanceId: server,
            chapterId: 10,
          ),
          isEmpty,
        );
        expect(
          await database.downloadDao.downloadedPageNumbers(
            serverInstanceId: server,
            chapterId: 11,
          ),
          {0},
        );

        final serIds = await database.downloadDao.deleteSeries(
          serverInstanceId: server,
          seriesId: 1,
        );
        expect(serIds.toSet(), {10, 11});
        expect(
          await database.downloadDao.downloadedPageNumbers(
            serverInstanceId: server,
            chapterId: 11,
          ),
          isEmpty,
        );
        expect(
          await database.downloadDao.downloadedPageNumbers(
            serverInstanceId: server,
            chapterId: 20,
          ),
          {0},
        );
      });
    });
  });
}
