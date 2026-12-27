import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';

/// Whether any account's user-owned or shared relation data references
/// [seriesId] on [serverInstanceId].
Expression<bool> isSeriesReferenced(
  AppDatabase db,
  Expression<int> seriesId, {
  required int serverInstanceId,
}) {
  final userChapterSeries = db.selectOnly(db.userChapters)
    ..addColumns([db.chapters.seriesId])
    ..join([
      innerJoin(
        db.chapters,
        db.chapters.serverInstanceId.equalsExp(
              db.userChapters.serverInstanceId,
            ) &
            db.chapters.id.equalsExp(db.userChapters.chapterId),
      ),
    ])
    ..where(
      db.userChapters.serverInstanceId.equals(serverInstanceId) &
          db.chapters.serverInstanceId.equals(serverInstanceId),
    );

  final readingListChapterSeries = db.selectOnly(db.readingListsChapters)
    ..addColumns([db.chapters.seriesId])
    ..join([
      innerJoin(
        db.chapters,
        db.chapters.serverInstanceId.equalsExp(
              db.readingListsChapters.serverInstanceId,
            ) &
            db.chapters.id.equalsExp(db.readingListsChapters.chapterId),
      ),
    ])
    ..where(
      db.readingListsChapters.serverInstanceId.equals(serverInstanceId) &
          db.chapters.serverInstanceId.equals(serverInstanceId),
    );

  final downloadChapterSeries = db.selectOnly(db.downloadedPages)
    ..addColumns([db.chapters.seriesId])
    ..join([
      innerJoin(
        db.chapters,
        db.chapters.serverInstanceId.equalsExp(
              db.downloadedPages.serverInstanceId,
            ) &
            db.chapters.id.equalsExp(db.downloadedPages.chapterId),
      ),
    ])
    ..where(
      db.downloadedPages.serverInstanceId.equals(serverInstanceId) &
          db.chapters.serverInstanceId.equals(serverInstanceId),
    );

  final references = <Expression<bool>>[
    seriesId.isInQuery(
      db.selectOnly(db.userSeries)
        ..addColumns([db.userSeries.seriesId])
        ..where(db.userSeries.serverInstanceId.equals(serverInstanceId)),
    ),
    seriesId.isInQuery(userChapterSeries),
    seriesId.isInQuery(
      db.selectOnly(db.readingProgress)
        ..addColumns([db.readingProgress.seriesId])
        ..where(db.readingProgress.serverInstanceId.equals(serverInstanceId)),
    ),
    seriesId.isInQuery(
      db.selectOnly(db.bookmarks)
        ..addColumns([db.bookmarks.seriesId])
        ..where(db.bookmarks.serverInstanceId.equals(serverInstanceId)),
    ),
    seriesId.isInQuery(
      db.selectOnly(db.annotations)
        ..addColumns([db.annotations.seriesId])
        ..where(db.annotations.serverInstanceId.equals(serverInstanceId)),
    ),
    seriesId.isInQuery(
      db.selectOnly(db.wantToRead)
        ..addColumns([db.wantToRead.seriesId])
        ..where(db.wantToRead.serverInstanceId.equals(serverInstanceId)),
    ),
    seriesId.isInQuery(
      db.selectOnly(db.onDeckRemoval)
        ..addColumns([db.onDeckRemoval.seriesId])
        ..where(db.onDeckRemoval.serverInstanceId.equals(serverInstanceId)),
    ),
    seriesId.isInQuery(
      db.selectOnly(db.collectionSeries)
        ..addColumns([db.collectionSeries.seriesId])
        ..where(db.collectionSeries.serverInstanceId.equals(serverInstanceId)),
    ),
    seriesId.isInQuery(
      db.selectOnly(db.smartFilterSeries)
        ..addColumns([db.smartFilterSeries.seriesId])
        ..where(db.smartFilterSeries.serverInstanceId.equals(serverInstanceId)),
    ),
    seriesId.isInQuery(readingListChapterSeries),
    seriesId.isInQuery(downloadChapterSeries),
  ];

  return references.reduce((combined, next) => combined | next);
}

/// Whether any account's user-owned or shared relation data references
/// [libraryId] on [serverInstanceId].
Expression<bool> isLibraryReferenced(
  AppDatabase db,
  Expression<int> libraryId, {
  required int serverInstanceId,
}) {
  final referencedSeriesLibraries = db.selectOnly(db.series)
    ..addColumns([db.series.libraryId])
    ..where(
      db.series.serverInstanceId.equals(serverInstanceId) &
          isSeriesReferenced(
            db,
            db.series.id,
            serverInstanceId: serverInstanceId,
          ),
    );

  final references = <Expression<bool>>[
    libraryId.isInQuery(
      db.selectOnly(db.userLibraries)
        ..addColumns([db.userLibraries.libraryId])
        ..where(db.userLibraries.serverInstanceId.equals(serverInstanceId)),
    ),
    libraryId.isInQuery(
      db.selectOnly(db.readingProgress)
        ..addColumns([db.readingProgress.libraryId])
        ..where(db.readingProgress.serverInstanceId.equals(serverInstanceId)),
    ),
    libraryId.isInQuery(
      db.selectOnly(db.annotations)
        ..addColumns([db.annotations.libraryId])
        ..where(db.annotations.serverInstanceId.equals(serverInstanceId)),
    ),
    libraryId.isInQuery(
      db.selectOnly(db.sidenav)
        ..addColumns([db.sidenav.libraryId])
        ..where(
          db.sidenav.serverInstanceId.equals(serverInstanceId) &
              db.sidenav.libraryId.isNotNull(),
        ),
    ),
    libraryId.isInQuery(referencedSeriesLibraries),
  ];

  return references.reduce((combined, next) => combined | next);
}

/// Whether any account's user-owned or shared relation data references
/// [collectionId] on [serverInstanceId].
Expression<bool> isCollectionReferenced(
  AppDatabase db,
  Expression<int> collectionId, {
  required int serverInstanceId,
}) {
  final references = <Expression<bool>>[
    collectionId.isInQuery(
      db.selectOnly(db.userCollections)
        ..addColumns([db.userCollections.collectionId])
        ..where(db.userCollections.serverInstanceId.equals(serverInstanceId)),
    ),
    collectionId.isInQuery(
      db.selectOnly(db.collectionSeries)
        ..addColumns([db.collectionSeries.collectionId])
        ..where(db.collectionSeries.serverInstanceId.equals(serverInstanceId)),
    ),
  ];

  return references.reduce((combined, next) => combined | next);
}

/// Whether any account's user-owned or shared relation data references
/// [readingListId] on [serverInstanceId].
Expression<bool> isReadingListReferenced(
  AppDatabase db,
  Expression<int> readingListId, {
  required int serverInstanceId,
}) {
  final references = <Expression<bool>>[
    readingListId.isInQuery(
      db.selectOnly(db.userReadingLists)
        ..addColumns([db.userReadingLists.readingListId])
        ..where(db.userReadingLists.serverInstanceId.equals(serverInstanceId)),
    ),
    readingListId.isInQuery(
      db.selectOnly(db.readingListsChapters)
        ..addColumns([db.readingListsChapters.readingListId])
        ..where(
          db.readingListsChapters.serverInstanceId.equals(serverInstanceId),
        ),
    ),
    readingListId.isInQuery(
      db.selectOnly(db.smartFilterReadingList)
        ..addColumns([db.smartFilterReadingList.readingListId])
        ..where(
          db.smartFilterReadingList.serverInstanceId.equals(serverInstanceId),
        ),
    ),
  ];

  return references.reduce((combined, next) => combined | next);
}
