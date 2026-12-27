import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/chapters_dao.dart';
import 'package:kover/database/dao/series_dao.dart';
import 'package:kover/models/enums/age_rating.dart';
import 'package:kover/models/enums/filter_type.dart';
import 'package:kover/models/enums/font_provider.dart';
import 'package:kover/models/enums/format.dart';
import 'package:kover/models/enums/library_type.dart';
import 'package:kover/models/enums/order_by_option.dart';
import 'package:kover/models/enums/publication_status.dart';
import 'package:kover/models/enums/sort_direction.dart';

import '../../helpers/database_scope.dart';

void main() {
  late AppDatabase db;

  const server1 = 1;
  const server2 = 2;
  const userA = 1;
  const userB = 2;
  const userC = 3;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await seedScope(
      db,
      serverInstanceId: server1,
      userId: userA,
      remoteUserId: 10,
      username: 'a',
    );
    await seedScope(
      db,
      serverInstanceId: server1,
      userId: userB,
      remoteUserId: 20,
      username: 'b',
    );
    await seedScope(
      db,
      serverInstanceId: server2,
      userId: userC,
      remoteUserId: 10,
      username: 'c',
    );
  });

  tearDown(() => db.close());

  Future<void> insertLibrary(
    int server,
    int id, {
    String? name,
  }) async {
    await db
        .into(db.libraries)
        .insert(
          LibrariesCompanion.insert(
            serverInstanceId: server,
            id: id,
            name: name ?? 'Library $id',
            type: LibraryType.manga,
          ),
        );
  }

  SeriesCompanion seriesCompanion(
    int id, {
    int libraryId = 1,
    String? name,
    DateTime? lastChapterAdded,
    int pages = 10,
  }) {
    return SeriesCompanion.insert(
      serverInstanceId: server1,
      id: id,
      libraryId: libraryId,
      name: name ?? 'Series $id',
      format: Format.epub,
      created: DateTime.utc(2026),
      pages: Value(pages),
      lastChapterAdded: Value(lastChapterAdded),
    );
  }

  Future<void> insertSeries(
    int server,
    int id, {
    int libraryId = 1,
    String? name,
    DateTime? lastChapterAdded,
    int pages = 10,
  }) async {
    final companion = seriesCompanion(
      id,
      libraryId: libraryId,
      name: name,
      lastChapterAdded: lastChapterAdded,
      pages: pages,
    ).copyWith(serverInstanceId: Value(server));
    await db.into(db.series).insert(companion);
  }

  Future<void> insertVolume(
    int server,
    int id, {
    int seriesId = 1,
    String? name,
  }) async {
    await db
        .into(db.volumes)
        .insert(
          VolumesCompanion.insert(
            serverInstanceId: server,
            id: id,
            seriesId: seriesId,
            name: Value(name),
            minNumber: 1,
            maxNumber: 1,
            pages: 10,
            created: DateTime.utc(2026),
            lastModified: DateTime.utc(2026),
          ),
        );
  }

  Future<void> insertChapter(
    int server,
    int id, {
    int volumeId = 1,
    int seriesId = 1,
    String? title,
    Format format = Format.image,
  }) async {
    await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            serverInstanceId: server,
            id: id,
            volumeId: volumeId,
            seriesId: seriesId,
            title: Value(title),
            format: format,
            minNumber: 1,
            maxNumber: 1,
            sortOrder: 1,
            ageRating: AgeRating.unknown,
            publicationStatus: PublicationStatus.unknown,
            wordCount: 0,
            releaseDate: DateTime.utc(2026),
            created: DateTime.utc(2026),
            lastModified: DateTime.utc(2026),
            pages: 10,
          ),
        );
  }

  Future<void> addLibraryMembership(
    int server,
    int user,
    int libraryId,
  ) async {
    await db
        .into(db.userLibraries)
        .insert(
          UserLibrariesCompanion.insert(
            userId: user,
            serverInstanceId: server,
            libraryId: libraryId,
          ),
        );
  }

  Future<void> addSeriesMembership(
    int server,
    int user,
    int seriesId, {
    DateTime? lastSynced,
    DateTime? remoteLastRead,
  }) async {
    await db
        .into(db.userSeries)
        .insert(
          UserSeriesCompanion.insert(
            userId: user,
            serverInstanceId: server,
            seriesId: seriesId,
            lastSynced: Value(lastSynced),
            remoteLastRead: Value(remoteLastRead),
          ),
        );
  }

  Future<void> addChapterMembership(
    int server,
    int user,
    int chapterId, {
    int? remotePagesRead,
    DateTime? remoteLastRead,
  }) async {
    await db
        .into(db.userChapters)
        .insert(
          UserChaptersCompanion.insert(
            userId: user,
            serverInstanceId: server,
            chapterId: chapterId,
            remotePagesRead: Value(remotePagesRead),
            remoteLastRead: Value(remoteLastRead),
          ),
        );
  }

  Future<void> insertProgress({
    required int user,
    required int chapterId,
    int volumeId = 1,
    int seriesId = 1,
    int libraryId = 1,
    int pagesRead = 5,
    int server = server1,
  }) async {
    await db
        .into(db.readingProgress)
        .insert(
          ReadingProgressCompanion.insert(
            userId: user,
            serverInstanceId: server,
            chapterId: chapterId,
            volumeId: volumeId,
            seriesId: seriesId,
            libraryId: libraryId,
            pagesRead: Value(pagesRead),
          ),
        );
  }

  ChapterWithRelationsCompanion chapterEntry({
    required int id,
    int seriesId = 1,
    int volumeId = 1,
    int author = userA,
    int? remotePagesRead,
    DateTime? remoteLastRead,
  }) {
    return ChapterWithRelationsCompanion(
      chapter: ChaptersCompanion(
        serverInstanceId: const Value(server1),
        id: Value(id),
        volumeId: Value(volumeId),
        seriesId: Value(seriesId),
        format: const Value(Format.epub),
        minNumber: const Value(1),
        maxNumber: const Value(1),
        sortOrder: const Value(1),
        pages: const Value(10),
        wordCount: const Value(0),
        ageRating: const Value(AgeRating.unknown),
        releaseDate: Value(DateTime.utc(2026)),
        publicationStatus: const Value(PublicationStatus.unknown),
        created: Value(DateTime.utc(2026)),
        lastModified: Value(DateTime.utc(2026)),
      ),
      userChapter: UserChaptersCompanion.insert(
        userId: author,
        serverInstanceId: server1,
        chapterId: id,
        remotePagesRead: Value(remotePagesRead),
        remoteLastRead: Value(remoteLastRead),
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

  SeriesDetailCompanions seriesDetail({
    int seriesId = 1,
    Iterable<ChapterWithRelationsCompanion> chapters = const [],
  }) {
    return SeriesDetailCompanions(
      seriesId: seriesId,
      storyline: const [],
      specials: const [],
      chapters: chapters,
      volumes: const [],
    );
  }

  AnnotationsCompanion annotationCompanion({
    required int server,
    required int user,
    int remoteId = 7,
    int ownerUserId = 10,
    String selectedText = 'text',
    int chapterId = 1,
  }) {
    final now = DateTime.utc(2026);
    return AnnotationsCompanion.insert(
      serverInstanceId: server,
      userId: user,
      remoteId: Value(remoteId),
      seriesId: 1,
      volumeId: 1,
      chapterId: chapterId,
      libraryId: 1,
      pageNumber: 1,
      ownerUserId: ownerUserId,
      xPath: '/p[1]',
      endingXPath: '/p[1]',
      selectedText: selectedText,
      selectedSlotIndex: 0,
      created: now,
      lastModified: now,
    );
  }

  test(
    'keeps catalog rows with the same remote ids isolated by server',
    () async {
      for (final server in [server1, server2]) {
        await insertLibrary(server, 1, name: 'L$server');
        await insertSeries(server, 1, name: 'S$server');
        await insertVolume(server, 1);
        await insertChapter(server, 1, title: 'C$server');
      }
      await addLibraryMembership(server1, userA, 1);
      await addSeriesMembership(server1, userA, 1);
      await addChapterMembership(server1, userA, 1);
      await addLibraryMembership(server2, userC, 1);
      await addSeriesMembership(server2, userC, 1);
      await addChapterMembership(server2, userC, 1);

      expect(
        (await db.librariesDao
                .watchLibrary(1, serverInstanceId: server1, userId: userA)
                .first)
            .name,
        'L1',
      );
      expect(
        (await db.librariesDao
                .watchLibrary(1, serverInstanceId: server2, userId: userC)
                .first)
            .name,
        'L2',
      );
      expect(
        (await db.seriesDao.getSeries(
          1,
          serverInstanceId: server1,
          userId: userA,
        )).name,
        'S1',
      );
      expect(
        (await db.seriesDao.getSeries(
          1,
          serverInstanceId: server2,
          userId: userC,
        )).name,
        'S2',
      );
      expect(
        (await db.chaptersDao
                .chapter(1, serverInstanceId: server1, userId: userA)
                .getSingle())
            .title,
        'C1',
      );
      expect(
        (await db.chaptersDao
                .chapter(1, serverInstanceId: server2, userId: userC)
                .getSingle())
            .title,
        'C2',
      );
    },
  );

  test('separates reading progress and bookmarks per local account', () async {
    await insertLibrary(server1, 1);
    await insertSeries(server1, 1);
    await insertVolume(server1, 1);
    await insertChapter(server1, 1);
    await addLibraryMembership(server1, userA, 1);
    await addLibraryMembership(server1, userB, 1);
    await addSeriesMembership(server1, userA, 1);
    await addSeriesMembership(server1, userB, 1);
    await addChapterMembership(server1, userA, 1);
    await addChapterMembership(server1, userB, 1);

    await db.readerDao.upsertProgress(
      const ReadingProgressCompanion(
        serverInstanceId: Value(server1),
        userId: Value(userA),
        chapterId: Value(1),
        volumeId: Value(1),
        seriesId: Value(1),
        libraryId: Value(1),
        pagesRead: Value(4),
      ),
      serverInstanceId: server1,
      userId: userA,
    );
    await db.readerDao.upsertProgress(
      const ReadingProgressCompanion(
        serverInstanceId: Value(server1),
        userId: Value(userB),
        chapterId: Value(1),
        volumeId: Value(1),
        seriesId: Value(1),
        libraryId: Value(1),
        pagesRead: Value(7),
      ),
      serverInstanceId: server1,
      userId: userB,
    );
    await db.bookmarkDao.upsert(
      BookmarksCompanion.insert(
        serverInstanceId: server1,
        userId: userA,
        seriesId: 1,
        volumeId: 1,
        chapterId: 1,
        page: 1,
      ),
      serverInstanceId: server1,
      userId: userA,
    );
    await db.bookmarkDao.upsert(
      BookmarksCompanion.insert(
        serverInstanceId: server1,
        userId: userB,
        seriesId: 1,
        volumeId: 1,
        chapterId: 1,
        page: 2,
      ),
      serverInstanceId: server1,
      userId: userB,
    );

    expect(
      (await db.readerDao.getProgress(
        1,
        serverInstanceId: server1,
        userId: userA,
      ))!.pagesRead,
      4,
    );
    expect(
      (await db.readerDao.getProgress(
        1,
        serverInstanceId: server1,
        userId: userB,
      ))!.pagesRead,
      7,
    );
    expect(
      (await db.bookmarkDao
              .watchBookmarks(serverInstanceId: server1, userId: userA)
              .first)
          .map((bookmark) => bookmark.page),
      [1],
    );
    expect(
      (await db.bookmarkDao
              .watchBookmarks(serverInstanceId: server1, userId: userB)
              .first)
          .map((bookmark) => bookmark.page),
      [2],
    );
  });

  test('applies per-user catalog membership joins', () async {
    await insertLibrary(server1, 1, name: 'A Library');
    await insertLibrary(server1, 2, name: 'B Library');
    await insertSeries(server1, 1, libraryId: 1, name: 'A Series');
    await insertSeries(server1, 2, libraryId: 2, name: 'B Series');
    await insertVolume(server1, 1, seriesId: 1);
    await insertVolume(server1, 2, seriesId: 2);
    await insertChapter(server1, 1, volumeId: 1, seriesId: 1);
    await insertChapter(server1, 2, volumeId: 2, seriesId: 2);
    await addLibraryMembership(server1, userA, 1);
    await addLibraryMembership(server1, userB, 2);
    await addSeriesMembership(server1, userA, 1);
    await addSeriesMembership(server1, userB, 2);
    await addChapterMembership(server1, userA, 1);
    await addChapterMembership(server1, userB, 2);

    expect(
      (await db.librariesDao
              .watchLibraries(serverInstanceId: server1, userId: userA)
              .first)
          .map((library) => library.id),
      [1],
    );
    expect(
      (await db.librariesDao
              .watchLibraries(serverInstanceId: server1, userId: userB)
              .first)
          .map((library) => library.id),
      [2],
    );
    expect(
      (await db.seriesDao
              .allSeries(serverInstanceId: server1, userId: userA)
              .get())
          .map((series) => series.id),
      [1],
    );
    expect(
      (await db.seriesDao
              .allSeries(serverInstanceId: server1, userId: userB)
              .get())
          .map((series) => series.id),
      [2],
    );
    expect(
      (await db.chaptersDao
              .watchFilteredChapters(
                serverInstanceId: server1,
                userId: userA,
                seriesId: 1,
              )
              .get())
          .map((chapter) => chapter.id),
      [1],
    );
    expect(
      await db.chaptersDao
          .watchFilteredChapters(
            serverInstanceId: server1,
            userId: userA,
            seriesId: 2,
          )
          .get(),
      isEmpty,
    );
  });

  test(
    'keeps shared catalog rows referenced by another account on refresh',
    () async {
      await insertLibrary(server1, 1);
      await insertLibrary(server1, 2);
      await addLibraryMembership(server1, userA, 1);
      await addLibraryMembership(server1, userA, 2);
      await addLibraryMembership(server1, userB, 2);

      await db.librariesDao.upsertLibraries(
        [
          LibrariesCompanion.insert(
            serverInstanceId: server1,
            id: 1,
            name: 'Updated',
            type: LibraryType.manga,
          ),
        ],
        serverInstanceId: server1,
        userId: userA,
      );

      expect(
        (await db.librariesDao
                .watchLibraries(serverInstanceId: server1, userId: userA)
                .first)
            .map((library) => library.id),
        [1],
      );
      expect(
        (await db.librariesDao
                .watchLibraries(serverInstanceId: server1, userId: userB)
                .first)
            .map((library) => library.id),
        [2],
      );
      expect(
        await (db.select(db.libraries)..where(
              (library) =>
                  library.serverInstanceId.equals(server1) &
                  library.id.equals(2),
            ))
            .getSingleOrNull(),
        isNotNull,
      );
    },
  );

  test('uses per-user series sync metadata in outdated queries', () async {
    await insertLibrary(server1, 1);
    await addLibraryMembership(server1, userA, 1);
    await addLibraryMembership(server1, userB, 1);
    final synced = DateTime.utc(2026, 1, 1);
    await insertSeries(
      server1,
      1,
      lastChapterAdded: synced,
    );
    await addSeriesMembership(
      server1,
      userA,
      1,
      lastSynced: synced,
      remoteLastRead: synced.add(const Duration(hours: 1)),
    );
    await addSeriesMembership(
      server1,
      userB,
      1,
      lastSynced: synced.add(const Duration(hours: 2)),
      remoteLastRead: synced,
    );

    expect(
      await db.seriesDao.getOutdatedDetailsSeriesIds(
        serverInstanceId: server1,
        userId: userA,
      ),
      [1],
    );
    expect(
      await db.seriesDao.getOutdatedDetailsSeriesIds(
        serverInstanceId: server1,
        userId: userB,
      ),
      isEmpty,
    );
  });

  test('uses per-user chapter metadata in outdated progress queries', () async {
    await insertLibrary(server1, 1);
    await insertSeries(server1, 1);
    await insertVolume(server1, 1);
    await insertChapter(server1, 1);
    await addLibraryMembership(server1, userA, 1);
    await addLibraryMembership(server1, userB, 1);
    await addSeriesMembership(server1, userA, 1);
    await addSeriesMembership(server1, userB, 1);
    await addChapterMembership(
      server1,
      userA,
      1,
      remotePagesRead: 5,
      remoteLastRead: DateTime.utc(2026, 1, 2),
    );
    await addChapterMembership(
      server1,
      userB,
      1,
      remotePagesRead: 5,
      remoteLastRead: DateTime.utc(2026, 1, 2),
    );
    for (final user in [userA, userB]) {
      await db
          .into(db.readingProgress)
          .insert(
            ReadingProgressCompanion.insert(
              userId: user,
              serverInstanceId: server1,
              chapterId: 1,
              volumeId: 1,
              seriesId: 1,
              libraryId: 1,
              pagesRead: const Value(5),
              lastModified: Value(
                user == userA
                    ? DateTime.utc(2026, 1, 1)
                    : DateTime.utc(2026, 1, 2),
              ),
            ),
          );
    }

    expect(
      await db.readerDao.getOutdatedChapterIds(
        serverInstanceId: server1,
        userId: userA,
      ),
      [1],
    );
    expect(
      await db.readerDao.getOutdatedChapterIds(
        serverInstanceId: server1,
        userId: userB,
      ),
      isEmpty,
    );
  });

  test(
    'series detail sync stores user chapters and prefilled progress per user',
    () async {
      await insertLibrary(server1, 1);
      await insertSeries(server1, 1);
      await insertVolume(server1, 1);
      final remoteLastRead = DateTime.utc(2026, 1, 2);
      final detail = SeriesDetailCompanions(
        seriesId: 1,
        storyline: const [],
        specials: const [],
        chapters: [
          ChapterWithRelationsCompanion(
            chapter: ChaptersCompanion(
              serverInstanceId: const Value(server1),
              id: const Value(10),
              volumeId: const Value(1),
              seriesId: const Value(1),
              format: const Value(Format.epub),
              minNumber: const Value(1),
              maxNumber: const Value(1),
              sortOrder: const Value(1),
              pages: const Value(10),
              wordCount: const Value(0),
              ageRating: const Value(AgeRating.unknown),
              releaseDate: Value(DateTime.utc(2026)),
              publicationStatus: const Value(PublicationStatus.unknown),
              created: Value(DateTime.utc(2026)),
              lastModified: Value(DateTime.utc(2026)),
            ),
            userChapter: UserChaptersCompanion.insert(
              userId: userA,
              serverInstanceId: server1,
              chapterId: 10,
              remotePagesRead: const Value(4),
              remoteLastRead: Value(remoteLastRead),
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
          ),
        ],
        volumes: const [],
      );

      await db.seriesDao.upsertDetailsBatch(
        [detail],
        serverInstanceId: server1,
        userId: userA,
      );

      expect(
        await db.select(db.userChapters).get(),
        hasLength(1),
      );
      final syncedChapter = await db.select(db.userChapters).getSingle();
      expect(syncedChapter.userId, userA);
      expect(syncedChapter.remotePagesRead, 4);
      expect(syncedChapter.remoteLastRead?.toUtc(), remoteLastRead);
      final progress = await db.select(db.readingProgress).getSingle();
      expect(progress.userId, userA);
      expect(progress.pagesRead, 4);
      expect(progress.lastModified.toUtc(), remoteLastRead);
    },
  );

  test(
    'keeps annotations with the same remote id isolated by server and account',
    () async {
      for (final server in [server1, server2]) {
        await insertLibrary(server, 1);
        await insertSeries(server, 1);
        await insertVolume(server, 1);
        await insertChapter(server, 1);
      }

      final annotationA = await db.annotationDao.upsert(
        annotationCompanion(server: server1, user: userA, ownerUserId: 10),
        serverInstanceId: server1,
        userId: userA,
      );
      final annotationB = await db.annotationDao.upsert(
        annotationCompanion(
          server: server1,
          user: userB,
          ownerUserId: 20,
          selectedText: 'other account',
        ),
        serverInstanceId: server1,
        userId: userB,
      );
      final annotationC = await db.annotationDao.upsert(
        annotationCompanion(
          server: server2,
          user: userC,
          ownerUserId: 10,
          selectedText: 'other server',
        ),
        serverInstanceId: server2,
        userId: userC,
      );

      expect(
        {annotationA.id, annotationB.id, annotationC.id},
        hasLength(3),
      );

      await db.annotationDao.mergeRemoteBatch(
        [
          annotationCompanion(
            server: server1,
            user: userA,
            ownerUserId: 10,
            selectedText: 'updated A',
          ),
        ],
        serverInstanceId: server1,
        userId: userA,
      );
      final updatedA = await db.annotationDao.getAnnotation(
        annotationA.id,
        serverInstanceId: server1,
        userId: userA,
      );
      expect(updatedA!.selectedText, 'updated A');

      await db.annotationDao.deleteStaleAnnotations(
        const [],
        serverInstanceId: server1,
        userId: userA,
      );

      expect(
        await db.annotationDao.getAnnotation(
          annotationA.id,
          serverInstanceId: server1,
          userId: userA,
        ),
        isNull,
      );
      final storedB = await db.annotationDao.getAnnotation(
        annotationB.id,
        serverInstanceId: server1,
        userId: userB,
      );
      final storedC = await db.annotationDao.getAnnotation(
        annotationC.id,
        serverInstanceId: server2,
        userId: userC,
      );
      expect(storedB!.selectedText, 'other account');
      expect(storedC!.selectedText, 'other server');
      expect(await db.select(db.annotations).get(), hasLength(2));
    },
  );

  test(
    'populates and applies collection and reading list memberships per account',
    () async {
      await insertLibrary(server1, 1);
      await db.collectionsDao.upsertCollectionsBatch(
        [
          CollectionsCompanion.insert(
            serverInstanceId: server1,
            id: 1,
            title: 'A collection',
            owner: 'a',
            lastSynced: DateTime.utc(2026),
          ),
        ],
        serverInstanceId: server1,
        userId: userA,
      );
      await db.collectionsDao.upsertCollectionsBatch(
        [
          CollectionsCompanion.insert(
            serverInstanceId: server1,
            id: 2,
            title: 'B collection',
            owner: 'b',
            lastSynced: DateTime.utc(2026),
          ),
        ],
        serverInstanceId: server1,
        userId: userB,
      );
      await db.readingListsDao.upsertReadingListsBatch(
        [
          ReadingListsCompanion.insert(
            serverInstanceId: server1,
            id: 1,
            title: 'A list',
            owner: 'a',
          ),
        ],
        serverInstanceId: server1,
        userId: userA,
      );
      await db.readingListsDao.upsertReadingListsBatch(
        [
          ReadingListsCompanion.insert(
            serverInstanceId: server1,
            id: 2,
            title: 'B list',
            owner: 'b',
          ),
        ],
        serverInstanceId: server1,
        userId: userB,
      );

      expect(
        (await db.collectionsDao
                .allCollections(serverInstanceId: server1, userId: userA)
                .get())
            .map((collection) => collection.id),
        [1],
      );
      expect(
        (await db.collectionsDao
                .allCollections(serverInstanceId: server1, userId: userB)
                .get())
            .map((collection) => collection.id),
        [2],
      );
      expect(
        (await db.readingListsDao
                .allReadingLists(serverInstanceId: server1, userId: userA)
                .get())
            .map((readingList) => readingList.id),
        [1],
      );
      expect(
        (await db.readingListsDao
                .allReadingLists(serverInstanceId: server1, userId: userB)
                .get())
            .map((readingList) => readingList.id),
        [2],
      );
    },
  );

  test('keeps smart filters and links isolated per account', () async {
    await insertLibrary(server1, 1);
    await insertSeries(server1, 1);
    await insertSeries(server1, 2);
    await addLibraryMembership(server1, userA, 1);
    await addLibraryMembership(server1, userB, 1);
    await addSeriesMembership(server1, userA, 1);
    await addSeriesMembership(server1, userA, 2);
    await addSeriesMembership(server1, userB, 1);
    await addSeriesMembership(server1, userB, 2);

    final idsA = await db.smartFiltersDao.upsertSmartFilterBatch(
      [
        SmartFiltersCompanion.insert(
          serverInstanceId: server1,
          userId: userA,
          remoteId: 5,
          name: const Value('Filter'),
          filter: const Value('filter'),
          type: FilterType.series,
        ),
      ],
      serverInstanceId: server1,
      userId: userA,
    );
    final idsB = await db.smartFiltersDao.upsertSmartFilterBatch(
      [
        SmartFiltersCompanion.insert(
          serverInstanceId: server1,
          userId: userB,
          remoteId: 5,
          name: const Value('Filter'),
          filter: const Value('filter'),
          type: FilterType.series,
        ),
      ],
      serverInstanceId: server1,
      userId: userB,
    );

    final filterA = idsA[5]!;
    final filterB = idsB[5]!;
    expect(filterA, isNot(filterB));

    await db.smartFiltersDao.upsertSmartFilterSeriesBatch(
      [
        SmartFilterSeriesCompanion.insert(
          serverInstanceId: server1,
          userId: userA,
          smartFilterId: filterA,
          seriesId: 1,
        ),
      ],
      serverInstanceId: server1,
      userId: userA,
    );
    await db.smartFiltersDao.upsertSmartFilterSeriesBatch(
      [
        SmartFilterSeriesCompanion.insert(
          serverInstanceId: server1,
          userId: userB,
          smartFilterId: filterB,
          seriesId: 2,
        ),
      ],
      serverInstanceId: server1,
      userId: userB,
    );

    expect(
      (await db.smartFiltersDao
              .watchSeriesForSmartFilter(
                filterA,
                serverInstanceId: server1,
                userId: userA,
              )
              .first)
          .map((series) => series.id),
      [1],
    );
    expect(
      (await db.smartFiltersDao
              .watchSeriesForSmartFilter(
                filterB,
                serverInstanceId: server1,
                userId: userB,
              )
              .first)
          .map((series) => series.id),
      [2],
    );
  });

  test('keeps recently synced flags isolated per account', () async {
    await insertLibrary(server1, 1);
    await addLibraryMembership(server1, userA, 1);
    await addLibraryMembership(server1, userB, 1);
    await insertSeries(server1, 1);
    await insertSeries(server1, 2);
    await addSeriesMembership(server1, userA, 1);
    await addSeriesMembership(server1, userA, 2);
    await addSeriesMembership(server1, userB, 1);
    await addSeriesMembership(server1, userB, 2);

    await db.seriesDao.upsertRecentlyAdded(
      [seriesCompanion(1)],
      serverInstanceId: server1,
      userId: userB,
    );
    await db.seriesDao.upsertRecentlyAdded(
      [seriesCompanion(2)],
      serverInstanceId: server1,
      userId: userA,
    );
    await db.seriesDao.upsertRecentlyUpdated(
      [seriesCompanion(1)],
      serverInstanceId: server1,
      userId: userA,
    );

    expect(
      (await db.seriesDao
              .watchRecentlyAdded(
                serverInstanceId: server1,
                userId: userA,
              )
              .first)
          .map((series) => series.id),
      [2],
    );
    expect(
      (await db.seriesDao
              .watchRecentlyAdded(
                serverInstanceId: server1,
                userId: userB,
              )
              .first)
          .map((series) => series.id),
      [1],
    );
    expect(
      (await db.seriesDao
              .watchRecentlyUpdated(
                serverInstanceId: server1,
                userId: userA,
              )
              .first)
          .map((series) => series.id),
      [1],
    );
    expect(
      await db.seriesDao
          .watchRecentlyUpdated(
            serverInstanceId: server1,
            userId: userB,
          )
          .first,
      isEmpty,
    );
  });

  test('preserves stored remote last read when recent sync is null', () async {
    await insertLibrary(server1, 1);
    await addLibraryMembership(server1, userA, 1);
    await addLibraryMembership(server1, userB, 1);
    await insertSeries(server1, 1);
    final oldRead = DateTime.utc(2026, 1, 5);
    final otherRead = DateTime.utc(2026, 1, 3);
    final newRead = DateTime.utc(2026, 1, 9);
    await addSeriesMembership(server1, userA, 1, remoteLastRead: oldRead);
    await addSeriesMembership(server1, userB, 1, remoteLastRead: otherRead);

    await db.seriesDao.upsertRecentlyUpdated(
      [seriesCompanion(1)],
      serverInstanceId: server1,
      userId: userA,
      remoteLastReadBySeriesId: const {1: null},
    );
    expect(
      (await db.seriesDao
              .watchUserSeries(
                1,
                serverInstanceId: server1,
                userId: userA,
              )
              .first)!
          .remoteLastRead
          ?.toUtc(),
      oldRead,
    );
    expect(
      (await db.seriesDao
              .watchUserSeries(
                1,
                serverInstanceId: server1,
                userId: userB,
              )
              .first)!
          .remoteLastRead
          ?.toUtc(),
      otherRead,
    );

    await db.seriesDao.upsertRecentlyUpdated(
      [seriesCompanion(1)],
      serverInstanceId: server1,
      userId: userA,
      remoteLastReadBySeriesId: {1: newRead},
    );
    expect(
      (await db.seriesDao
              .watchUserSeries(
                1,
                serverInstanceId: server1,
                userId: userA,
              )
              .first)!
          .remoteLastRead
          ?.toUtc(),
      newRead,
    );
    expect(
      (await db.seriesDao
              .watchUserSeries(
                1,
                serverInstanceId: server1,
                userId: userB,
              )
              .first)!
          .remoteLastRead
          ?.toUtc(),
      otherRead,
    );
  });

  test(
    'series detail sync removes stale active-user chapter memberships',
    () async {
      await insertLibrary(server1, 1);
      await addLibraryMembership(server1, userA, 1);
      await addLibraryMembership(server1, userB, 1);
      await insertSeries(server1, 1);
      await insertVolume(server1, 1);
      await addSeriesMembership(server1, userA, 1);
      await addSeriesMembership(server1, userB, 1);

      await db.seriesDao.upsertDetailsBatch(
        [
          seriesDetail(
            chapters: [chapterEntry(id: 1), chapterEntry(id: 2)],
          ),
        ],
        serverInstanceId: server1,
        userId: userA,
      );
      await addChapterMembership(server1, userB, 2);
      await insertProgress(user: userB, chapterId: 2);

      await db.seriesDao.upsertDetailsBatch(
        [
          seriesDetail(chapters: [chapterEntry(id: 1)]),
        ],
        serverInstanceId: server1,
        userId: userA,
      );

      final activeChapters = await (db.select(
        db.userChapters,
      )..where((t) => t.userId.equals(userA))).get();
      expect(activeChapters.map((c) => c.chapterId), [1]);
      expect(
        await db.chaptersDao.getExistingChapterIds(
          serverInstanceId: server1,
          userId: userA,
        ),
        {1},
      );
      expect(
        await db.chaptersDao.getExistingChapterIds(
          serverInstanceId: server1,
          userId: userB,
        ),
        {2},
      );
      expect(
        await (db.selectOnly(db.chapters)..addColumns([db.chapters.id]))
            .map((row) => row.read(db.chapters.id))
            .get(),
        unorderedEquals([1, 2]),
      );
      expect(
        await db.readerDao.getProgress(
          2,
          serverInstanceId: server1,
          userId: userB,
        ),
        isNotNull,
      );
      expect(
        await (db.select(
          db.userChapters,
        )..where((t) => t.userId.equals(userB))).get(),
        hasLength(1),
      );
    },
  );

  test(
    'series detail sync deletes unreferenced stale chapters and volumes',
    () async {
      await insertLibrary(server1, 1);
      await addLibraryMembership(server1, userA, 1);
      await insertSeries(server1, 1);
      await insertVolume(server1, 1, seriesId: 1);
      await insertVolume(server1, 2, seriesId: 1);
      await insertChapter(server1, 1, volumeId: 1, seriesId: 1);
      await addSeriesMembership(server1, userA, 1);

      await db.seriesDao.upsertDetailsBatch(
        [
          seriesDetail(chapters: [chapterEntry(id: 2, volumeId: 2)]),
        ],
        serverInstanceId: server1,
        userId: userA,
      );

      expect(
        await (db.selectOnly(db.chapters)..addColumns([db.chapters.id]))
            .map((row) => row.read(db.chapters.id))
            .get(),
        [2],
      );
      expect(
        await (db.selectOnly(db.volumes)..addColumns([db.volumes.id]))
            .map((row) => row.read(db.volumes.id))
            .get(),
        [2],
      );
    },
  );

  test(
    'reconcileSeriesBatch removes active-user chapters for dropped series',
    () async {
      await insertLibrary(server1, 1);
      await addLibraryMembership(server1, userA, 1);
      await addLibraryMembership(server1, userB, 1);
      await insertSeries(server1, 1);
      await insertVolume(server1, 1);
      await insertChapter(server1, 1, volumeId: 1, seriesId: 1);
      await addSeriesMembership(server1, userA, 1);
      await addSeriesMembership(server1, userB, 1);
      await addChapterMembership(server1, userA, 1);
      await addChapterMembership(server1, userB, 1);

      await db.seriesDao.reconcileSeriesBatch(
        const [],
        serverInstanceId: server1,
        userId: userA,
      );

      expect(
        await (db.select(
          db.userChapters,
        )..where((t) => t.userId.equals(userA))).get(),
        isEmpty,
      );
      expect(
        await (db.select(
          db.userChapters,
        )..where((t) => t.userId.equals(userB))).get(),
        hasLength(1),
      );
      expect(
        await (db.select(
          db.series,
        )..where((t) => t.id.equals(1))).getSingleOrNull(),
        isNotNull,
      );
      expect(
        await db.chaptersDao
            .chapter(1, serverInstanceId: server1, userId: userB)
            .getSingleOrNull(),
        isNotNull,
      );
    },
  );

  test('hides chapters when series membership is lost', () async {
    await insertLibrary(server1, 1);
    await addLibraryMembership(server1, userA, 1);
    await addLibraryMembership(server1, userB, 1);
    await insertSeries(server1, 1);
    await insertVolume(server1, 1);
    await insertChapter(
      server1,
      1,
      volumeId: 1,
      seriesId: 1,
      title: 'Visible Chapter',
    );
    await addSeriesMembership(server1, userA, 1);
    await addSeriesMembership(server1, userB, 1);
    await addChapterMembership(server1, userA, 1);
    await addChapterMembership(server1, userB, 1);

    await (db.delete(db.userSeries)..where(
          (t) =>
              t.serverInstanceId.equals(server1) &
              t.userId.equals(userA) &
              t.seriesId.equals(1),
        ))
        .go();

    expect(
      await db.chaptersDao.searchChapters(
        'Visible',
        serverInstanceId: server1,
        userId: userA,
      ),
      isEmpty,
    );
    expect(
      await db.chaptersDao
          .watchFilteredChapters(
            serverInstanceId: server1,
            userId: userA,
            seriesId: 1,
          )
          .get(),
      isEmpty,
    );
    expect(
      (await db.chaptersDao.searchChapters(
        'Visible',
        serverInstanceId: server1,
        userId: userB,
      )).map((chapter) => chapter.id),
      [1],
    );
  });

  test(
    'collection results exclude series hidden from the active account',
    () async {
      await insertLibrary(server1, 1);
      await addLibraryMembership(server1, userA, 1);
      await addLibraryMembership(server1, userB, 1);
      await insertSeries(server1, 1, name: 'Visible');
      await insertSeries(server1, 2, name: 'Hidden');
      await addSeriesMembership(server1, userA, 1);
      await addSeriesMembership(server1, userB, 1);
      await addSeriesMembership(server1, userB, 2);
      for (final user in [userA, userB]) {
        await db.collectionsDao.upsertCollectionsBatch(
          [
            CollectionsCompanion.insert(
              serverInstanceId: server1,
              id: 1,
              title: 'Collection',
              owner: 'owner',
              lastSynced: DateTime.utc(2026),
            ),
          ],
          serverInstanceId: server1,
          userId: user,
        );
      }
      await db.collectionsDao.replaceCollectionSeries(
        1,
        [
          CollectionSeriesCompanion.insert(
            serverInstanceId: server1,
            collectionId: 1,
            seriesId: 1,
          ),
          CollectionSeriesCompanion.insert(
            serverInstanceId: server1,
            collectionId: 1,
            seriesId: 2,
          ),
        ],
        serverInstanceId: server1,
        userId: userA,
      );

      expect(
        (await db.seriesDao
                .allSeries(
                  serverInstanceId: server1,
                  userId: userA,
                  collectionId: 1,
                )
                .get())
            .map((series) => series.id),
        [1],
      );
    },
  );

  test(
    'replaceCollectionSeries cleans stale links without losing shared ones',
    () async {
      await insertLibrary(server1, 1);
      await addLibraryMembership(server1, userA, 1);
      await addLibraryMembership(server1, userB, 1);
      await insertSeries(server1, 1);
      await insertSeries(server1, 2);
      await insertSeries(server1, 3);
      await addSeriesMembership(server1, userA, 1);
      await addSeriesMembership(server1, userB, 1);
      await addSeriesMembership(server1, userB, 2);
      await db.collectionsDao.upsertCollectionsBatch(
        [
          CollectionsCompanion.insert(
            serverInstanceId: server1,
            id: 1,
            title: 'Collection',
            owner: 'owner',
            lastSynced: DateTime.utc(2026),
          ),
        ],
        serverInstanceId: server1,
        userId: userA,
      );
      await db.collectionsDao.replaceCollectionSeries(
        1,
        [
          for (final seriesId in [1, 2, 3])
            CollectionSeriesCompanion.insert(
              serverInstanceId: server1,
              collectionId: 1,
              seriesId: seriesId,
            ),
        ],
        serverInstanceId: server1,
        userId: userA,
      );

      await db.collectionsDao.replaceCollectionSeries(
        1,
        [
          CollectionSeriesCompanion.insert(
            serverInstanceId: server1,
            collectionId: 1,
            seriesId: 1,
          ),
        ],
        serverInstanceId: server1,
        userId: userA,
      );

      final links = await (db.select(
        db.collectionSeries,
      )..where((t) => t.collectionId.equals(1))).get();
      expect(links.map((link) => link.seriesId), unorderedEquals([1, 2]));
    },
  );

  test('reading list results exclude hidden chapters', () async {
    await insertLibrary(server1, 1);
    await addLibraryMembership(server1, userA, 1);
    await insertSeries(server1, 1);
    await insertVolume(server1, 1);
    await insertChapter(server1, 1, volumeId: 1, seriesId: 1);
    await insertChapter(server1, 2, volumeId: 1, seriesId: 1);
    await addSeriesMembership(server1, userA, 1);
    await addChapterMembership(server1, userA, 1);
    await insertProgress(user: userA, chapterId: 1, pagesRead: 5);
    await insertProgress(user: userA, chapterId: 2, pagesRead: 10);
    await db.readingListsDao.upsertReadingListsBatch(
      [
        ReadingListsCompanion.insert(
          serverInstanceId: server1,
          id: 1,
          title: 'List',
          owner: 'owner',
        ),
      ],
      serverInstanceId: server1,
      userId: userA,
    );
    await db.readingListsDao.replaceReadingListChapters(
      1,
      [
        ReadingListsChaptersCompanion.insert(
          serverInstanceId: server1,
          readingListId: 1,
          chapterId: 1,
          order: 0,
        ),
        ReadingListsChaptersCompanion.insert(
          serverInstanceId: server1,
          readingListId: 1,
          chapterId: 2,
          order: 1,
        ),
      ],
      serverInstanceId: server1,
      userId: userA,
    );

    expect(
      (await db.readingListsDao
              .readingListChapters(
                serverInstanceId: server1,
                userId: userA,
                readingListId: 1,
              )
              .get())
          .map((chapter) => chapter.id),
      [1],
    );
    expect(
      await db.readingListsDao
          .readingListProgress(
            serverInstanceId: server1,
            userId: userA,
            readingListId: 1,
          )
          .getSingle(),
      0.5,
    );
  });

  test('reading list continue point skips hidden chapters', () async {
    await insertLibrary(server1, 1);
    await addLibraryMembership(server1, userA, 1);
    await insertSeries(server1, 1);
    await insertVolume(server1, 1);
    await insertChapter(server1, 1, volumeId: 1, seriesId: 1);
    await insertChapter(server1, 2, volumeId: 1, seriesId: 1);
    await addSeriesMembership(server1, userA, 1);
    await addChapterMembership(server1, userA, 1);
    await insertProgress(user: userA, chapterId: 1, pagesRead: 10);
    await db.readingListsDao.upsertReadingListsBatch(
      [
        ReadingListsCompanion.insert(
          serverInstanceId: server1,
          id: 1,
          title: 'List',
          owner: 'owner',
        ),
      ],
      serverInstanceId: server1,
      userId: userA,
    );
    await db.readingListsDao.replaceReadingListChapters(
      1,
      [
        ReadingListsChaptersCompanion.insert(
          serverInstanceId: server1,
          readingListId: 1,
          chapterId: 1,
          order: 0,
        ),
        ReadingListsChaptersCompanion.insert(
          serverInstanceId: server1,
          readingListId: 1,
          chapterId: 2,
          order: 1,
        ),
      ],
      serverInstanceId: server1,
      userId: userA,
    );

    final chapter = await db.readerDao
        .watchReadingListContinuePoint(
          serverInstanceId: server1,
          userId: userA,
          readingListId: 1,
        )
        .first;
    expect(chapter.id, 1);
  });

  test(
    'replaceReadingListChapters cleans stale links without losing shared ones',
    () async {
      await insertLibrary(server1, 1);
      await addLibraryMembership(server1, userA, 1);
      await addLibraryMembership(server1, userB, 1);
      await insertSeries(server1, 1);
      await insertVolume(server1, 1);
      await insertChapter(server1, 1, volumeId: 1, seriesId: 1);
      await insertChapter(server1, 2, volumeId: 1, seriesId: 1);
      await insertChapter(server1, 3, volumeId: 1, seriesId: 1);
      await addSeriesMembership(server1, userA, 1);
      await addSeriesMembership(server1, userB, 1);
      await addChapterMembership(server1, userA, 1);
      await addChapterMembership(server1, userB, 1);
      await addChapterMembership(server1, userB, 2);
      await db.readingListsDao.upsertReadingListsBatch(
        [
          ReadingListsCompanion.insert(
            serverInstanceId: server1,
            id: 1,
            title: 'List',
            owner: 'owner',
          ),
        ],
        serverInstanceId: server1,
        userId: userA,
      );
      await db.readingListsDao.replaceReadingListChapters(
        1,
        [
          for (final chapterId in [1, 2, 3])
            ReadingListsChaptersCompanion.insert(
              serverInstanceId: server1,
              readingListId: 1,
              chapterId: chapterId,
              order: chapterId,
            ),
        ],
        serverInstanceId: server1,
        userId: userA,
      );

      await db.readingListsDao.replaceReadingListChapters(
        1,
        [
          ReadingListsChaptersCompanion.insert(
            serverInstanceId: server1,
            readingListId: 1,
            chapterId: 1,
            order: 0,
          ),
        ],
        serverInstanceId: server1,
        userId: userA,
      );

      final links = await (db.select(
        db.readingListsChapters,
      )..where((t) => t.readingListId.equals(1))).get();
      expect(
        links.map((link) => link.chapterId),
        unorderedEquals([1, 2]),
      );
    },
  );

  test('smart filter reading list progress excludes hidden chapters', () async {
    await insertLibrary(server1, 1);
    await addLibraryMembership(server1, userA, 1);
    await insertSeries(server1, 1);
    await insertVolume(server1, 1);
    await insertChapter(server1, 1, volumeId: 1, seriesId: 1);
    await insertChapter(server1, 2, volumeId: 1, seriesId: 1);
    await insertChapter(server1, 3, volumeId: 1, seriesId: 1);
    await addSeriesMembership(server1, userA, 1);
    await addChapterMembership(server1, userA, 1);
    await addChapterMembership(server1, userA, 3);
    await insertProgress(user: userA, chapterId: 2, pagesRead: 10);
    await insertProgress(user: userA, chapterId: 3, pagesRead: 3);
    await db.readingListsDao.upsertReadingListsBatch(
      [
        ReadingListsCompanion.insert(
          serverInstanceId: server1,
          id: 1,
          title: 'Alpha',
          owner: 'owner',
        ),
        ReadingListsCompanion.insert(
          serverInstanceId: server1,
          id: 2,
          title: 'Beta',
          owner: 'owner',
        ),
      ],
      serverInstanceId: server1,
      userId: userA,
    );
    await db.readingListsDao.replaceReadingListChapters(
      1,
      [
        ReadingListsChaptersCompanion.insert(
          serverInstanceId: server1,
          readingListId: 1,
          chapterId: 1,
          order: 0,
        ),
        ReadingListsChaptersCompanion.insert(
          serverInstanceId: server1,
          readingListId: 1,
          chapterId: 2,
          order: 1,
        ),
      ],
      serverInstanceId: server1,
      userId: userA,
    );
    await db.readingListsDao.replaceReadingListChapters(
      2,
      [
        ReadingListsChaptersCompanion.insert(
          serverInstanceId: server1,
          readingListId: 2,
          chapterId: 3,
          order: 0,
        ),
      ],
      serverInstanceId: server1,
      userId: userA,
    );
    final ids = await db.smartFiltersDao.upsertSmartFilterBatch(
      [
        SmartFiltersCompanion.insert(
          serverInstanceId: server1,
          userId: userA,
          remoteId: 5,
          name: const Value('Reading filter'),
          filter: const Value('filter'),
          type: FilterType.readingList,
        ),
      ],
      serverInstanceId: server1,
      userId: userA,
    );
    final filterId = ids[5]!;
    await db.smartFiltersDao.upsertSmartFilterReadingListBatch(
      [
        SmartFilterReadingListCompanion.insert(
          serverInstanceId: server1,
          userId: userA,
          smartFilterId: filterId,
          readingListId: 1,
          sortOrder: const Value(0),
        ),
        SmartFilterReadingListCompanion.insert(
          serverInstanceId: server1,
          userId: userA,
          smartFilterId: filterId,
          readingListId: 2,
          sortOrder: const Value(1),
        ),
      ],
      serverInstanceId: server1,
      userId: userA,
    );

    final lists = await db.smartFiltersDao
        .watchReadingListsForSmartFilter(
          filterId,
          serverInstanceId: server1,
          userId: userA,
          orderBy: OrderedSortOption.progress,
          direction: SortDirection.descending,
        )
        .first;
    expect(lists.map((list) => list.id), [2, 1]);
  });

  test('search respects library membership per account', () async {
    await insertLibrary(server1, 1, name: 'Library A');
    await insertLibrary(server1, 2, name: 'Library B');
    await insertSeries(server1, 1, libraryId: 1, name: 'Shared Series');
    await insertSeries(server1, 2, libraryId: 2, name: 'Shared Series 2');
    await insertVolume(server1, 1, seriesId: 1, name: 'Shared Volume');
    await insertVolume(server1, 2, seriesId: 2, name: 'Shared Volume 2');
    await insertChapter(
      server1,
      1,
      volumeId: 1,
      seriesId: 1,
      title: 'Shared Chapter',
    );
    await insertChapter(
      server1,
      2,
      volumeId: 2,
      seriesId: 2,
      title: 'Shared Chapter 2',
    );
    await addLibraryMembership(server1, userA, 1);
    await addLibraryMembership(server1, userB, 2);
    await addSeriesMembership(server1, userA, 1);
    await addSeriesMembership(server1, userB, 2);
    await addChapterMembership(server1, userA, 1);
    await addChapterMembership(server1, userB, 2);

    expect(
      (await db.seriesDao.searchSeries(
        'Shared Series',
        serverInstanceId: server1,
        userId: userA,
      )).map((series) => series.id),
      [1],
    );
    expect(
      (await db.seriesDao.searchSeries(
        'Shared Series',
        serverInstanceId: server1,
        userId: userB,
      )).map((series) => series.id),
      [2],
    );
    expect(
      (await db.chaptersDao.searchChapters(
        'Shared Chapter',
        serverInstanceId: server1,
        userId: userA,
      )).map((chapter) => chapter.id),
      [1],
    );
    expect(
      (await db.chaptersDao.searchChapters(
        'Shared Chapter',
        serverInstanceId: server1,
        userId: userB,
      )).map((chapter) => chapter.id),
      [2],
    );
    expect(
      (await db.volumesDao.searchVolumes(
        'Shared Volume',
        serverInstanceId: server1,
        userId: userA,
      )).map((volume) => volume.id),
      [1],
    );
    expect(
      (await db.volumesDao.searchVolumes(
        'Shared Volume',
        serverInstanceId: server1,
        userId: userB,
      )).map((volume) => volume.id),
      [2],
    );
  });

  test(
    'hides series from listings and detail without library membership',
    () async {
      await insertLibrary(server1, 1);
      await insertSeries(server1, 1, name: 'Series');
      await insertVolume(server1, 1, seriesId: 1);
      await insertChapter(server1, 1, volumeId: 1, seriesId: 1);
      await addSeriesMembership(server1, userA, 1);
      await addSeriesMembership(server1, userB, 1);
      await addLibraryMembership(server1, userB, 1);
      await addChapterMembership(server1, userA, 1);
      await addChapterMembership(server1, userB, 1);

      expect(
        await db.seriesDao
            .allSeries(serverInstanceId: server1, userId: userA)
            .get(),
        isEmpty,
      );
      expect(
        await db.seriesDao
            .watchSeries(
              1,
              serverInstanceId: server1,
              userId: userA,
            )
            .first,
        isNull,
      );
      final hiddenDetail = await db.seriesDao
          .watchSeriesDetail(
            1,
            serverInstanceId: server1,
            userId: userA,
          )
          .first;
      expect(hiddenDetail.volumes, isEmpty);
      expect(hiddenDetail.chapters, isEmpty);
      final visibleDetail = await db.seriesDao
          .watchSeriesDetail(
            1,
            serverInstanceId: server1,
            userId: userB,
          )
          .first;
      expect(
        visibleDetail.volumes.map((volume) => volume.volume.id),
        [1],
      );
    },
  );

  test('hides series from on deck without library membership', () async {
    await insertLibrary(server1, 1);
    await insertSeries(server1, 1, pages: 10);
    await insertVolume(server1, 1);
    await insertChapter(server1, 1, volumeId: 1, seriesId: 1);
    await addSeriesMembership(server1, userA, 1);
    await addSeriesMembership(server1, userB, 1);
    await addLibraryMembership(server1, userB, 1);
    await insertProgress(user: userA, chapterId: 1, pagesRead: 4);
    await insertProgress(user: userB, chapterId: 1, pagesRead: 4);

    expect(
      await db.seriesDao.getOnDeck(
        serverInstanceId: server1,
        userId: userA,
      ),
      isEmpty,
    );
    expect(
      (await db.seriesDao.getOnDeck(
        serverInstanceId: server1,
        userId: userB,
      )).map((series) => series.id),
      [1],
    );
  });

  test('hides series from recent lists without library membership', () async {
    await insertLibrary(server1, 1);
    await insertSeries(server1, 1);
    await addSeriesMembership(server1, userA, 1);
    await addSeriesMembership(server1, userB, 1);
    await addLibraryMembership(server1, userB, 1);
    for (final user in [userA, userB]) {
      await db.seriesDao.upsertRecentlyAdded(
        [seriesCompanion(1)],
        serverInstanceId: server1,
        userId: user,
      );
      await db.seriesDao.upsertRecentlyUpdated(
        [seriesCompanion(1)],
        serverInstanceId: server1,
        userId: user,
      );
    }

    expect(
      await db.seriesDao
          .watchRecentlyAdded(serverInstanceId: server1, userId: userA)
          .first,
      isEmpty,
    );
    expect(
      await db.seriesDao
          .watchRecentlyUpdated(serverInstanceId: server1, userId: userA)
          .first,
      isEmpty,
    );
    expect(
      (await db.seriesDao
              .watchRecentlyAdded(serverInstanceId: server1, userId: userB)
              .first)
          .map((series) => series.id),
      [1],
    );
    expect(
      (await db.seriesDao
              .watchRecentlyUpdated(serverInstanceId: server1, userId: userB)
              .first)
          .map((series) => series.id),
      [1],
    );
  });

  test(
    'hides series from want-to-read list without library membership',
    () async {
      await insertLibrary(server1, 1);
      await insertSeries(server1, 1);
      await addSeriesMembership(server1, userA, 1);
      await addSeriesMembership(server1, userB, 1);
      await addLibraryMembership(server1, userB, 1);
      await db.seriesDao.upsertWantToRead(
        WantToReadCompanion.insert(
          userId: userA,
          serverInstanceId: server1,
          seriesId: 1,
        ),
        serverInstanceId: server1,
        userId: userA,
      );
      await db.seriesDao.upsertWantToRead(
        WantToReadCompanion.insert(
          userId: userB,
          serverInstanceId: server1,
          seriesId: 1,
        ),
        serverInstanceId: server1,
        userId: userB,
      );

      expect(
        await db.seriesDao
            .watchWantToReadList(serverInstanceId: server1, userId: userA)
            .first,
        isEmpty,
      );
      expect(
        (await db.seriesDao
                .watchWantToReadList(serverInstanceId: server1, userId: userB)
                .first)
            .map((series) => series.id),
        [1],
      );
    },
  );

  test('scopes reading progress by server', () async {
    for (final server in [server1, server2]) {
      await insertLibrary(server, 1);
      await insertSeries(server, 1);
      await insertVolume(server, 1);
      await insertChapter(server, 1);
    }
    await db.readerDao.upsertProgress(
      const ReadingProgressCompanion(
        serverInstanceId: Value(server1),
        userId: Value(userA),
        chapterId: Value(1),
        volumeId: Value(1),
        seriesId: Value(1),
        libraryId: Value(1),
        pagesRead: Value(4),
      ),
      serverInstanceId: server1,
      userId: userA,
    );
    await db.readerDao.upsertProgress(
      const ReadingProgressCompanion(
        serverInstanceId: Value(server2),
        userId: Value(userC),
        chapterId: Value(1),
        volumeId: Value(1),
        seriesId: Value(1),
        libraryId: Value(1),
        pagesRead: Value(7),
      ),
      serverInstanceId: server2,
      userId: userC,
    );

    expect(
      (await db.readerDao.getProgress(
        1,
        serverInstanceId: server1,
        userId: userA,
      ))!.pagesRead,
      4,
    );
    expect(
      (await db.readerDao.getProgress(
        1,
        serverInstanceId: server2,
        userId: userC,
      ))!.pagesRead,
      7,
    );
    expect(
      await db.readerDao.getProgress(
        1,
        serverInstanceId: server1,
        userId: userC,
      ),
      isNull,
    );
  });

  test('scopes bookmarks by server', () async {
    for (final server in [server1, server2]) {
      await insertLibrary(server, 1);
      await insertSeries(server, 1);
      await insertVolume(server, 1);
      await insertChapter(server, 1);
    }
    await db.bookmarkDao.upsert(
      BookmarksCompanion.insert(
        serverInstanceId: server1,
        userId: userA,
        seriesId: 1,
        volumeId: 1,
        chapterId: 1,
        page: 1,
      ),
      serverInstanceId: server1,
      userId: userA,
    );
    await db.bookmarkDao.upsert(
      BookmarksCompanion.insert(
        serverInstanceId: server2,
        userId: userC,
        seriesId: 1,
        volumeId: 1,
        chapterId: 1,
        page: 2,
      ),
      serverInstanceId: server2,
      userId: userC,
    );

    expect(
      (await db.bookmarkDao
              .watchBookmarks(serverInstanceId: server1, userId: userA)
              .first)
          .map((bookmark) => bookmark.page),
      [1],
    );
    expect(
      (await db.bookmarkDao
              .watchBookmarks(serverInstanceId: server2, userId: userC)
              .first)
          .map((bookmark) => bookmark.page),
      [2],
    );
    expect(
      await db.bookmarkDao
          .watchBookmarks(serverInstanceId: server1, userId: userC)
          .first,
      isEmpty,
    );
  });

  test('scopes downloaded pages by server', () async {
    for (final server in [server1, server2]) {
      await insertLibrary(server, 1);
      await insertSeries(server, 1);
      await insertVolume(server, 1);
      await insertChapter(server, 1);
    }
    await db.downloadDao.insertPagesBatch(
      [
        DownloadedPagesCompanion.insert(
          serverInstanceId: server2,
          chapterId: 1,
          page: 0,
          path: 'p0-s1',
        ),
        DownloadedPagesCompanion.insert(
          serverInstanceId: server1,
          chapterId: 1,
          page: 1,
          path: 'p1-s1',
        ),
      ],
      serverInstanceId: server1,
    );
    await db.downloadDao.insertPage(
      DownloadedPagesCompanion.insert(
        serverInstanceId: server1,
        chapterId: 1,
        page: 0,
        path: 'p0-s2',
      ),
      serverInstanceId: server2,
    );

    expect(
      await db.downloadDao.downloadedPageNumbers(
        serverInstanceId: server1,
        chapterId: 1,
      ),
      {0, 1},
    );
    expect(
      await db.downloadDao.downloadedPageNumbers(
        serverInstanceId: server2,
        chapterId: 1,
      ),
      {0},
    );
    expect(
      (await db.downloadDao
              .getPage(serverInstanceId: server2, chapterId: 1, page: 0)
              .getSingle())
          .path,
      'p0-s2',
    );
    await db.downloadDao.deleteChapter(
      serverInstanceId: server1,
      chapterId: 1,
    );
    expect(
      await db.downloadDao.downloadedPageNumbers(
        serverInstanceId: server1,
        chapterId: 1,
      ),
      isEmpty,
    );
    expect(
      await db.downloadDao.downloadedPageNumbers(
        serverInstanceId: server2,
        chapterId: 1,
      ),
      {0},
    );
  });

  test('isolates series, volume and chapter covers by server', () async {
    for (final server in [server1, server2]) {
      await insertLibrary(server, 1);
      await insertSeries(server, 1);
      await insertVolume(server, 1);
      await insertChapter(server, 1);
    }
    for (final server in [server1, server2]) {
      final suffix = server == server1 ? '1' : '2';
      await db.seriesDao.upsertSeriesCover(
        SeriesCoversCompanion.insert(
          serverInstanceId: server1,
          seriesId: 1,
          path: 'series-$suffix',
          lastModified: DateTime.utc(2026),
        ),
        serverInstanceId: server,
      );
      await db.volumesDao.upsertVolumeCover(
        VolumeCoversCompanion.insert(
          serverInstanceId: server1,
          volumeId: 1,
          path: 'volume-$suffix',
          lastModified: DateTime.utc(2026),
        ),
        serverInstanceId: server,
      );
      await db.chaptersDao.upsertChapterCover(
        ChapterCoversCompanion.insert(
          serverInstanceId: server1,
          chapterId: 1,
          path: 'chapter-$suffix',
          lastModified: DateTime.utc(2026),
        ),
        serverInstanceId: server,
      );
    }

    expect(
      (await db.seriesDao
              .seriesCover(serverInstanceId: server1, seriesId: 1)
              .getSingle())
          .path,
      'series-1',
    );
    expect(
      (await db.seriesDao
              .seriesCover(serverInstanceId: server2, seriesId: 1)
              .getSingle())
          .path,
      'series-2',
    );
    expect(
      (await db.volumesDao
              .volumeCover(serverInstanceId: server1, volumeId: 1)
              .getSingle())
          .path,
      'volume-1',
    );
    expect(
      (await db.volumesDao
              .volumeCover(serverInstanceId: server2, volumeId: 1)
              .getSingle())
          .path,
      'volume-2',
    );
    expect(
      (await db.chaptersDao
              .chapterCover(serverInstanceId: server1, chapterId: 1)
              .getSingle())
          .path,
      'chapter-1',
    );
    expect(
      (await db.chaptersDao
              .chapterCover(serverInstanceId: server2, chapterId: 1)
              .getSingle())
          .path,
      'chapter-2',
    );
  });

  test('hides collection covers not visible to the active account', () async {
    for (final user in [userA, userB]) {
      final collectionId = user == userA ? 1 : 2;
      await db.collectionsDao.upsertCollectionsBatch(
        [
          CollectionsCompanion.insert(
            serverInstanceId: server1,
            id: collectionId,
            title: 'Collection $collectionId',
            owner: 'owner',
            lastSynced: DateTime.utc(2026),
          ),
        ],
        serverInstanceId: server1,
        userId: user,
      );
    }
    await db.collectionsDao.upsertCollectionCoversBatch(
      [
        CollectionCoversCompanion.insert(
          serverInstanceId: server1,
          collectionId: 1,
          path: 'cover-1',
          lastModified: DateTime.utc(2026),
        ),
        CollectionCoversCompanion.insert(
          serverInstanceId: server1,
          collectionId: 2,
          path: 'cover-2',
          lastModified: DateTime.utc(2026),
        ),
      ],
      serverInstanceId: server1,
    );

    expect(
      (await db.collectionsDao
              .collectionCover(
                serverInstanceId: server1,
                userId: userA,
                collectionId: 1,
              )
              .getSingle())
          .path,
      'cover-1',
    );
    expect(
      await db.collectionsDao
          .collectionCover(
            serverInstanceId: server1,
            userId: userA,
            collectionId: 2,
          )
          .getSingleOrNull(),
      isNull,
    );
    expect(
      (await db.collectionsDao
              .collectionCover(
                serverInstanceId: server1,
                userId: userB,
                collectionId: 2,
              )
              .getSingle())
          .path,
      'cover-2',
    );
  });

  test('hides reading list covers not visible to the active account', () async {
    for (final user in [userA, userB]) {
      final readingListId = user == userA ? 1 : 2;
      await db.readingListsDao.upsertReadingListsBatch(
        [
          ReadingListsCompanion.insert(
            serverInstanceId: server1,
            id: readingListId,
            title: 'List $readingListId',
            owner: 'owner',
          ),
        ],
        serverInstanceId: server1,
        userId: user,
      );
    }
    await db.readingListsDao.upsertReadingListCoversBatch(
      [
        ReadingListCoversCompanion.insert(
          serverInstanceId: server1,
          readingListId: 1,
          path: 'cover-1',
          lastModified: DateTime.utc(2026),
        ),
        ReadingListCoversCompanion.insert(
          serverInstanceId: server1,
          readingListId: 2,
          path: 'cover-2',
          lastModified: DateTime.utc(2026),
        ),
      ],
      serverInstanceId: server1,
    );

    expect(
      (await db.readingListsDao
              .readingListCover(
                serverInstanceId: server1,
                userId: userA,
                readingListId: 1,
              )
              .getSingle())
          .path,
      'cover-1',
    );
    expect(
      await db.readingListsDao
          .readingListCover(
            serverInstanceId: server1,
            userId: userA,
            readingListId: 2,
          )
          .getSingleOrNull(),
      isNull,
    );
    expect(
      (await db.readingListsDao
              .readingListCover(
                serverInstanceId: server1,
                userId: userB,
                readingListId: 2,
              )
              .getSingle())
          .path,
      'cover-2',
    );
  });

  test('isolates server fonts by server', () async {
    for (final server in [server1, server2]) {
      final suffix = server == server1 ? '1' : '2';
      await db.serverFontsDao.upsert(
        [
          ServerFontsCompanion.insert(
            serverInstanceId: server,
            id: 1,
            family: 'Family $suffix',
            provider: FontProvider.user,
            path: 'font-$suffix',
          ),
        ],
        serverInstanceId: server,
      );
    }

    expect(
      await db.serverFontsDao.watchAllFamilies(serverInstanceId: server1).first,
      ['Family 1'],
    );
    expect(
      await db.serverFontsDao.watchAllFamilies(serverInstanceId: server2).first,
      ['Family 2'],
    );
    await db.serverFontsDao.deleteByIds([1], serverInstanceId: server1);
    expect(
      await db.serverFontsDao.getAllIds(serverInstanceId: server1),
      isEmpty,
    );
    expect(
      await db.serverFontsDao.getAllIds(serverInstanceId: server2),
      [1],
    );
  });

  test('keeps server settings isolated per local account', () async {
    await db.userSettingsDao.upsertUserSettings(
      const UserSettingsCompanion(
        userId: Value(userA),
        installVersion: Value('1.0'),
      ),
    );
    await db.userSettingsDao.upsertUserSettings(
      const UserSettingsCompanion(
        userId: Value(userB),
        installVersion: Value('2.0'),
      ),
    );

    expect(
      await db.userSettingsDao.watchServerVersion(userId: userA).first,
      '1.0',
    );
    expect(
      await db.userSettingsDao.watchServerVersion(userId: userB).first,
      '2.0',
    );

    await db.userSettingsDao.upsertUserSettings(
      const UserSettingsCompanion(
        userId: Value(userA),
        installVersion: Value('1.5'),
      ),
    );
    expect(
      await db.userSettingsDao.watchServerVersion(userId: userA).first,
      '1.5',
    );
    expect(
      await db.userSettingsDao.watchServerVersion(userId: userB).first,
      '2.0',
    );
  });

  test('library reconcile removes active-user dependent memberships', () async {
    await insertLibrary(server1, 1, name: 'Library 1');
    await insertLibrary(server1, 2, name: 'Library 2');
    await insertSeries(server1, 1, libraryId: 1);
    await insertSeries(server1, 2, libraryId: 2);
    await insertVolume(server1, 1, seriesId: 1);
    await insertVolume(server1, 2, seriesId: 2);
    await insertChapter(server1, 1, volumeId: 1, seriesId: 1);
    await insertChapter(server1, 2, volumeId: 2, seriesId: 2);
    await addLibraryMembership(server1, userA, 1);
    await addLibraryMembership(server1, userA, 2);
    await addLibraryMembership(server1, userB, 2);
    await addSeriesMembership(server1, userA, 1);
    await addSeriesMembership(server1, userA, 2);
    await addSeriesMembership(server1, userB, 2);
    await addChapterMembership(server1, userA, 1);
    await addChapterMembership(server1, userA, 2);
    await addChapterMembership(server1, userB, 2);

    await db.librariesDao.upsertLibraries(
      [
        LibrariesCompanion.insert(
          serverInstanceId: server1,
          id: 1,
          name: 'Library 1',
          type: LibraryType.manga,
        ),
      ],
      serverInstanceId: server1,
      userId: userA,
    );

    expect(
      (await db.seriesDao
              .allSeries(serverInstanceId: server1, userId: userA)
              .get())
          .map((series) => series.id),
      [1],
    );
    expect(
      await db.chaptersDao
          .watchFilteredChapters(
            serverInstanceId: server1,
            userId: userA,
            seriesId: 2,
          )
          .get(),
      isEmpty,
    );
    expect(
      await db.chaptersDao.getExistingChapterIds(
        serverInstanceId: server1,
        userId: userA,
      ),
      {1},
    );
    expect(
      await db.chaptersDao.getExistingChapterIds(
        serverInstanceId: server1,
        userId: userB,
      ),
      {2},
    );
    expect(
      (await (db.select(
        db.userSeries,
      )..where((t) => t.userId.equals(userA))).get()).map(
        (membership) => membership.seriesId,
      ),
      [1],
    );
    expect(
      (await (db.select(
        db.userChapters,
      )..where((t) => t.userId.equals(userA))).get()).map(
        (membership) => membership.chapterId,
      ),
      [1],
    );
    expect(
      await (db.select(
        db.libraries,
      )..where((t) => t.id.equals(2))).getSingleOrNull(),
      isNotNull,
    );
    expect(
      (await db.librariesDao
              .watchLibraries(serverInstanceId: server1, userId: userB)
              .first)
          .map((library) => library.id),
      [2],
    );
  });

  test(
    'preserves legacy library and series data when another account syncs',
    () async {
      await insertLibrary(server1, 1);
      await insertSeries(server1, 1, libraryId: 1);
      await insertVolume(server1, 1, seriesId: 1);
      await insertChapter(server1, 1, volumeId: 1, seriesId: 1);

      await insertProgress(user: userA, chapterId: 1, pagesRead: 5);
      await db.seriesDao.upsertWantToRead(
        WantToReadCompanion.insert(
          userId: userA,
          serverInstanceId: server1,
          seriesId: 1,
        ),
        serverInstanceId: server1,
        userId: userA,
      );
      await db.bookmarkDao.upsert(
        BookmarksCompanion.insert(
          serverInstanceId: server1,
          userId: userA,
          seriesId: 1,
          volumeId: 1,
          chapterId: 1,
          page: 1,
        ),
        serverInstanceId: server1,
        userId: userA,
      );
      final annotation = await db.annotationDao.upsert(
        annotationCompanion(server: server1, user: userA),
        serverInstanceId: server1,
        userId: userA,
      );
      await db
          .into(db.onDeckRemoval)
          .insert(
            OnDeckRemovalCompanion.insert(
              userId: userA,
              serverInstanceId: server1,
              seriesId: 1,
            ),
          );
      await db.downloadDao.insertPage(
        DownloadedPagesCompanion.insert(
          serverInstanceId: server1,
          chapterId: 1,
          page: 0,
          path: 'legacy-page',
        ),
        serverInstanceId: server1,
      );

      await db.librariesDao.upsertLibraries(
        [
          LibrariesCompanion.insert(
            serverInstanceId: server1,
            id: 2,
            name: 'Synced library',
            type: LibraryType.manga,
          ),
        ],
        serverInstanceId: server1,
        userId: userB,
      );
      await db.seriesDao.reconcileSeriesBatch(
        [seriesCompanion(2, libraryId: 2)],
        serverInstanceId: server1,
        userId: userB,
      );

      expect(
        await (db.select(
          db.libraries,
        )..where((t) => t.id.equals(1))).getSingleOrNull(),
        isNotNull,
      );
      expect(
        await (db.select(
          db.series,
        )..where((t) => t.id.equals(1))).getSingleOrNull(),
        isNotNull,
      );
      expect(
        (await (db.select(
          db.volumes,
        )..where((t) => t.id.equals(1))).get()).map((volume) => volume.id),
        [1],
      );
      expect(
        (await (db.select(
          db.chapters,
        )..where((t) => t.id.equals(1))).get()).map((chapter) => chapter.id),
        [1],
      );
      expect(
        (await db.readerDao.getProgress(
          1,
          serverInstanceId: server1,
          userId: userA,
        ))!.pagesRead,
        5,
      );
      expect(
        await db.seriesDao.getWantToRead(
          1,
          serverInstanceId: server1,
          userId: userA,
        ),
        isNotNull,
      );
      expect(
        await (db.select(
          db.bookmarks,
        )..where((t) => t.userId.equals(userA))).get(),
        hasLength(1),
      );
      expect(
        await db.annotationDao.getAnnotation(
          annotation.id,
          serverInstanceId: server1,
          userId: userA,
        ),
        isNotNull,
      );
      expect(
        await (db.select(
          db.onDeckRemoval,
        )..where((t) => t.seriesId.equals(1))).getSingleOrNull(),
        isNotNull,
      );
      expect(
        await db.downloadDao.downloadedPageNumbers(
          serverInstanceId: server1,
          chapterId: 1,
        ),
        {0},
      );
      expect(
        await (db.select(
          db.series,
        )..where((t) => t.id.equals(2))).getSingleOrNull(),
        isNotNull,
      );
    },
  );

  test('deletes unreferenced libraries and series during sync', () async {
    await insertLibrary(server1, 1);
    await insertLibrary(server1, 4);
    await insertSeries(server1, 1, libraryId: 1);
    await insertSeries(server1, 3, libraryId: 1);
    await insertSeries(server1, 4, libraryId: 4);
    await insertVolume(server1, 1, seriesId: 1);
    await insertVolume(server1, 3, seriesId: 3);
    await insertVolume(server1, 4, seriesId: 4);
    await insertChapter(server1, 1, volumeId: 1, seriesId: 1);
    await insertChapter(server1, 3, volumeId: 3, seriesId: 3);
    await insertChapter(server1, 4, volumeId: 4, seriesId: 4);
    await db.seriesDao.upsertWantToRead(
      WantToReadCompanion.insert(
        userId: userA,
        serverInstanceId: server1,
        seriesId: 1,
      ),
      serverInstanceId: server1,
      userId: userA,
    );

    await db.librariesDao.upsertLibraries(
      [
        LibrariesCompanion.insert(
          serverInstanceId: server1,
          id: 2,
          name: 'Synced library',
          type: LibraryType.manga,
        ),
      ],
      serverInstanceId: server1,
      userId: userB,
    );
    await db.seriesDao.reconcileSeriesBatch(
      [seriesCompanion(2, libraryId: 2)],
      serverInstanceId: server1,
      userId: userB,
    );

    expect(
      (await db.select(db.libraries).get()).map((library) => library.id),
      unorderedEquals([1, 2]),
    );
    expect(
      (await db.select(db.series).get()).map((series) => series.id),
      unorderedEquals([1, 2]),
    );
    expect(
      (await db.select(db.volumes).get()).map((volume) => volume.id),
      [1],
    );
    expect(
      (await db.select(db.chapters).get()).map((chapter) => chapter.id),
      [1],
    );
  });

  test(
    'preserves linked collections and reading lists when another account syncs',
    () async {
      await insertLibrary(server1, 1);
      await insertSeries(server1, 1);
      await insertVolume(server1, 1);
      await insertChapter(server1, 1);
      await db
          .into(db.collections)
          .insert(
            CollectionsCompanion.insert(
              serverInstanceId: server1,
              id: 1,
              title: 'Linked collection',
              owner: 'legacy',
              lastSynced: DateTime.utc(2026),
            ),
          );
      await db
          .into(db.collections)
          .insert(
            CollectionsCompanion.insert(
              serverInstanceId: server1,
              id: 3,
              title: 'Unreferenced collection',
              owner: 'legacy',
              lastSynced: DateTime.utc(2026),
            ),
          );
      await db
          .into(db.collectionSeries)
          .insert(
            CollectionSeriesCompanion.insert(
              serverInstanceId: server1,
              collectionId: 1,
              seriesId: 1,
            ),
          );
      await db
          .into(db.readingLists)
          .insert(
            ReadingListsCompanion.insert(
              serverInstanceId: server1,
              id: 1,
              title: 'Linked list',
              owner: 'legacy',
            ),
          );
      await db
          .into(db.readingLists)
          .insert(
            ReadingListsCompanion.insert(
              serverInstanceId: server1,
              id: 3,
              title: 'Unreferenced list',
              owner: 'legacy',
            ),
          );
      await db
          .into(db.readingLists)
          .insert(
            ReadingListsCompanion.insert(
              serverInstanceId: server1,
              id: 4,
              title: 'Smart filter list',
              owner: 'legacy',
            ),
          );
      await db
          .into(db.readingListsChapters)
          .insert(
            ReadingListsChaptersCompanion.insert(
              serverInstanceId: server1,
              readingListId: 1,
              chapterId: 1,
              order: 0,
            ),
          );
      final filterIds = await db.smartFiltersDao.upsertSmartFilterBatch(
        [
          SmartFiltersCompanion.insert(
            serverInstanceId: server1,
            userId: userA,
            remoteId: 5,
            name: const Value('Legacy filter'),
            filter: const Value('filter'),
            type: FilterType.readingList,
          ),
        ],
        serverInstanceId: server1,
        userId: userA,
      );
      await db
          .into(db.smartFilterReadingList)
          .insert(
            SmartFilterReadingListCompanion.insert(
              userId: userA,
              serverInstanceId: server1,
              smartFilterId: filterIds[5]!,
              readingListId: 4,
            ),
          );
      await db.collectionsDao.upsertCollectionCoversBatch(
        [
          CollectionCoversCompanion.insert(
            serverInstanceId: server1,
            collectionId: 3,
            path: 'collection-cover-3',
            lastModified: DateTime.utc(2026),
          ),
        ],
        serverInstanceId: server1,
      );
      await db.readingListsDao.upsertReadingListCoversBatch(
        [
          ReadingListCoversCompanion.insert(
            serverInstanceId: server1,
            readingListId: 3,
            path: 'reading-list-cover-3',
            lastModified: DateTime.utc(2026),
          ),
        ],
        serverInstanceId: server1,
      );

      await db.collectionsDao.upsertCollectionsBatch(
        [
          CollectionsCompanion.insert(
            serverInstanceId: server1,
            id: 2,
            title: 'Synced collection',
            owner: 'synced',
            lastSynced: DateTime.utc(2026),
          ),
        ],
        serverInstanceId: server1,
        userId: userB,
      );
      await db.readingListsDao.upsertReadingListsBatch(
        [
          ReadingListsCompanion.insert(
            serverInstanceId: server1,
            id: 2,
            title: 'Synced list',
            owner: 'synced',
          ),
        ],
        serverInstanceId: server1,
        userId: userB,
      );

      expect(
        (await db.select(db.collections).get()).map(
          (collection) => collection.id,
        ),
        unorderedEquals([1, 2]),
      );
      expect(
        (await db.select(db.collectionSeries).get()).map(
          (link) => link.seriesId,
        ),
        [1],
      );
      expect(
        (await db.select(db.readingLists).get()).map((list) => list.id),
        unorderedEquals([1, 2, 4]),
      );
      expect(
        (await db.select(db.readingListsChapters).get()).map(
          (link) => link.chapterId,
        ),
        [1],
      );
      expect(
        await (db.select(
          db.smartFilterReadingList,
        )..where((link) => link.readingListId.equals(4))).getSingleOrNull(),
        isNotNull,
      );
    },
  );
}
