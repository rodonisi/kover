import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/enums/age_rating.dart';
import 'package:kover/models/enums/format.dart';
import 'package:kover/models/enums/library_type.dart';
import 'package:kover/models/enums/publication_status.dart';

import '../../helpers/database_scope.dart';

void main() {
  const server = testServerInstanceId;
  const user = testUserId;
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await seedScope(db);
    await db
        .into(db.libraries)
        .insert(
          LibrariesCompanion.insert(
            serverInstanceId: server,
            id: 1,
            name: 'L',
            type: LibraryType.manga,
          ),
        );
    await db
        .into(db.series)
        .insert(
          SeriesCompanion.insert(
            serverInstanceId: server,
            id: 1,
            libraryId: 1,
            name: 'S',
            format: Format.epub,
            created: DateTime.now(),
          ),
        );
    await db
        .into(db.volumes)
        .insert(
          VolumesCompanion.insert(
            serverInstanceId: server,
            id: 1,
            seriesId: 1,
            minNumber: 0,
            maxNumber: 0,
            pages: 10,
            created: DateTime.now(),
            lastModified: DateTime.now(),
          ),
        );
    await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            serverInstanceId: server,
            id: 1,
            volumeId: 1,
            seriesId: 1,
            format: Format.image,
            minNumber: 0,
            maxNumber: 0,
            sortOrder: 0,
            ageRating: AgeRating.unknown,
            publicationStatus: PublicationStatus.unknown,
            wordCount: 0,
            releaseDate: DateTime.now(),
            created: DateTime.now(),
            lastModified: DateTime.now(),
            pages: 10,
          ),
        );
  });

  tearDown(() => db.close());

  Future<BookmarkData> upsert(BookmarksCompanion entry) =>
      db.bookmarkDao.upsert(
        entry,
        serverInstanceId: server,
        userId: user,
      );

  Future<BookmarkData?> getBookmark({
    required int chapterId,
    required int page,
    int imageOffset = 0,
    String? xPath,
  }) => db.bookmarkDao.getBookmark(
    serverInstanceId: server,
    userId: user,
    chapterId: chapterId,
    page: page,
    imageOffset: imageOffset,
    xPath: xPath,
  );

  Future<void> markRemoved(int id) =>
      db.bookmarkDao.markRemoved(id, serverInstanceId: server, userId: user);

  Future<List<BookmarkData>> getDirtyBookmarks() =>
      db.bookmarkDao.getDirtyBookmarks(serverInstanceId: server, userId: user);

  Stream<List<BookmarkData>> watchBookmarks({
    int? seriesId,
    int? volumeId,
    int? chapterId,
  }) => db.bookmarkDao.watchBookmarks(
    serverInstanceId: server,
    userId: user,
    seriesId: seriesId,
    volumeId: volumeId,
    chapterId: chapterId,
  );

  BookmarksCompanion entry({
    int page = 0,
    String xPath = '',
    int imageOffset = -1,
  }) {
    return BookmarksCompanion.insert(
      serverInstanceId: server,
      userId: user,
      seriesId: 1,
      volumeId: 1,
      chapterId: 1,
      page: page,
      xPath: Value(xPath),
      imageOffset: Value(imageOffset),
    );
  }

  BookmarksCompanion bookmark({
    required int seriesId,
    required int volumeId,
    required int chapterId,
    int page = 0,
  }) {
    return BookmarksCompanion.insert(
      serverInstanceId: server,
      userId: user,
      seriesId: seriesId,
      volumeId: volumeId,
      chapterId: chapterId,
      page: page,
      imageOffset: const Value(-1),
    );
  }

  Future<void> insertSeries(int id, String name) {
    return db
        .into(db.series)
        .insert(
          SeriesCompanion.insert(
            serverInstanceId: server,
            id: id,
            libraryId: 1,
            name: name,
            format: Format.epub,
            created: DateTime.now(),
          ),
        );
  }

  Future<void> insertVolume(int id, int seriesId) {
    return db
        .into(db.volumes)
        .insert(
          VolumesCompanion.insert(
            serverInstanceId: server,
            id: id,
            seriesId: seriesId,
            minNumber: 0,
            maxNumber: 0,
            pages: 10,
            created: DateTime.now(),
            lastModified: DateTime.now(),
          ),
        );
  }

  Future<void> insertChapter({
    required int id,
    required int volumeId,
    required int seriesId,
    double sortOrder = 0,
  }) {
    return db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            serverInstanceId: server,
            id: id,
            volumeId: volumeId,
            seriesId: seriesId,
            format: Format.image,
            minNumber: 0,
            maxNumber: 0,
            sortOrder: sortOrder,
            ageRating: AgeRating.unknown,
            publicationStatus: PublicationStatus.unknown,
            wordCount: 0,
            releaseDate: DateTime.now(),
            created: DateTime.now(),
            lastModified: DateTime.now(),
            pages: 10,
          ),
        );
  }

  test('upsert does not duplicate the same natural key', () async {
    await upsert(entry());
    await upsert(entry());
    final all = await db.select(db.bookmarks).get();
    expect(all, hasLength(1));
  });

  test('upsert updates an existing tombstone', () async {
    final row = await upsert(entry());
    await markRemoved(row.id);
    await upsert(
      entry().copyWith(dirty: const Value(true), removed: const Value(false)),
    );
    final all = await db.select(db.bookmarks).get();
    expect(all, hasLength(1));
    expect(all.single.removed, isFalse);
    expect(all.single.dirty, isTrue);
  });

  test('markRemoved sets dirty and removed', () async {
    final row = await upsert(entry());
    await markRemoved(row.id);
    final stored = await getBookmark(
      chapterId: 1,
      page: 0,
      xPath: '',
      imageOffset: -1,
    );
    expect(stored!.removed, isTrue);
    expect(stored.dirty, isTrue);
  });

  test('watchBookmarks hides removed rows', () async {
    final row = await upsert(entry(page: 1));
    await upsert(entry(page: 2));
    await markRemoved(row.id);
    final list = await watchBookmarks(chapterId: 1).first;
    expect(list.map((b) => b.page), [2]);
  });

  test('getDirtyBookmarks returns dirty rows only', () async {
    await upsert(entry(page: 1).copyWith(dirty: const Value(true)));
    await upsert(entry(page: 2));
    final dirty = await getDirtyBookmarks();
    expect(dirty.map((b) => b.page), [1]);
  });

  test(
    'watchBookmarks orders by chapter sort order then page',
    () async {
      await insertChapter(id: 2, volumeId: 1, seriesId: 1, sortOrder: 2);
      await insertChapter(id: 3, volumeId: 1, seriesId: 1, sortOrder: 1);

      await upsert(entry(page: 1));
      await upsert(bookmark(seriesId: 1, volumeId: 1, chapterId: 2));
      await upsert(bookmark(seriesId: 1, volumeId: 1, chapterId: 3));

      final list = await watchBookmarks(seriesId: 1).first;
      expect(list.map((b) => b.chapterId), [1, 3, 2]);
    },
  );

  test('watchBookmarks filters by series, volume and chapter', () async {
    await insertSeries(2, 'A');
    await insertVolume(2, 2);
    await insertChapter(id: 2, volumeId: 2, seriesId: 2);

    await upsert(entry());
    await upsert(bookmark(seriesId: 2, volumeId: 2, chapterId: 2));

    final bySeries = await watchBookmarks(seriesId: 2).first;
    expect(bySeries.map((b) => b.chapterId), [2]);

    final byVolume = await watchBookmarks(volumeId: 1).first;
    expect(byVolume.map((b) => b.chapterId), [1]);

    final byChapter = await watchBookmarks(chapterId: 2).first;
    expect(byChapter.map((b) => b.chapterId), [2]);
  });

  test('watchBookmarks ignores removed bookmarks', () async {
    final row = await upsert(entry());
    await markRemoved(row.id);

    final list = await watchBookmarks(seriesId: 1).first;
    expect(list, isEmpty);
  });
}
