import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/encoded_bytes.dart';
import 'package:kover/models/enums/age_rating.dart';
import 'package:kover/models/enums/format.dart';
import 'package:kover/models/enums/library_type.dart';
import 'package:kover/models/enums/publication_status.dart';
import 'package:kover/models/image_model.dart';
import 'package:kover/models/page_content.dart';
import 'package:kover/models/pdf_model.dart';
import 'package:kover/riverpod/repository/book_repository.dart';
import 'package:kover/sync/book_sync_operations.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import '../../helpers/database_scope.dart';
import '../../utils/storage/memory_storage_adapter.dart';
import 'book_repository_test.mocks.dart';

@GenerateNiceMocks([
  MockSpec<BookSyncOperations>(),
  MockSpec<StorageAdapter>(),
])
void main() {
  const server = 1;
  provideDummy<PageContent>(
    PageContent(root: DocumentFragment(), fonts: const []),
  );

  late AppDatabase database;
  late MockBookSyncOperations client;

  setUp(() async {
    database = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    client = MockBookSyncOperations();
  });

  tearDown(() async {
    await database.close();
  });

  Future<void> seedDownloadedChapter({
    required int chapterId,
    required Format format,
    int pages = 1,
  }) async {
    final now = DateTime.utc(2026);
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
        .into(database.series)
        .insert(
          SeriesCompanion.insert(
            serverInstanceId: server,
            id: 1,
            libraryId: 1,
            name: 'S',
            format: Format.epub,
            created: now,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await database
        .into(database.volumes)
        .insert(
          VolumesCompanion.insert(
            serverInstanceId: server,
            id: 1,
            seriesId: 1,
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
            id: chapterId,
            volumeId: 1,
            seriesId: 1,
            format: format,
            minNumber: 1,
            maxNumber: 1,
            sortOrder: 1,
            ageRating: AgeRating.unknown,
            publicationStatus: PublicationStatus.unknown,
            wordCount: 0,
            releaseDate: now,
            created: now,
            lastModified: now,
            pages: pages,
          ),
        );
    await database.downloadDao.insertPagesBatch(
      [
        for (var page = 0; page < pages; page++)
          DownloadedPagesCompanion.insert(
            serverInstanceId: server,
            chapterId: chapterId,
            page: page,
            path: StorageAdapter.chapterPageKey(chapterId, page),
          ),
      ],
      serverInstanceId: server,
    );
  }

  test('returns file models for local image and pdf chapters', () async {
    final storage = MockStorageAdapter();
    final repo = BookRepository(
      db: database,
      storage: storage,
      client: client,
      serverInstanceId: server,
    );
    await seedDownloadedChapter(chapterId: 10, format: .image);
    await seedDownloadedChapter(chapterId: 20, format: .pdf);
    when(
      storage.resolveFilePath(StorageAdapter.chapterPageKey(10, 0)),
    ).thenAnswer((_) async => '/storage/chapters/10/0');
    when(
      storage.resolveFilePath(StorageAdapter.chapterPageKey(20, 0)),
    ).thenAnswer((_) async => '/storage/chapters/20/0');

    expect(
      await repo.getImagePage(chapterId: 10, page: 0),
      const ImageModel.file(path: '/storage/chapters/10/0'),
    );
    expect(
      await repo.getPdf(chapterId: 20),
      const PdfModel.file(path: '/storage/chapters/20/0'),
    );
    verifyNever(storage.readBytes(any));
    verifyZeroInteractions(client);
  });

  test('falls back to byte models when storage has no file path', () async {
    final storage = MemoryStorageAdapter();
    final repo = BookRepository(
      db: database,
      storage: storage,
      client: client,
      serverInstanceId: server,
    );
    await seedDownloadedChapter(chapterId: 10, format: .image);
    await seedDownloadedChapter(chapterId: 20, format: .pdf);
    await storage.writeBytes(
      StorageAdapter.chapterPageKey(10, 0),
      Uint8List.fromList([1, 2]),
    );
    await storage.writeBytes(
      StorageAdapter.chapterPageKey(20, 0),
      Uint8List.fromList([3, 4]),
    );

    expect(
      await repo.getImagePage(chapterId: 10, page: 0),
      ImageModel(data: EncodedBytes(Uint8List.fromList([1, 2]))),
    );
    expect(
      await repo.getPdf(chapterId: 20),
      PdfModel(data: EncodedBytes(Uint8List.fromList([3, 4]))),
    );
    verifyZeroInteractions(client);
  });

  test('loads downloaded epub resources and skips missing ones', () async {
    final storage = MemoryStorageAdapter();
    final repo = BookRepository(
      db: database,
      storage: storage,
      client: client,
      serverInstanceId: server,
    );
    await seedDownloadedChapter(chapterId: 30, format: .epub);
    const html =
        '<style>@font-face { font-family: "F"; src: url("fonts/f.ttf"); }</style>'
        '<p><img src="images/present.png"/><img src="images/missing.png"/></p>';
    await storage.writeBytes(
      StorageAdapter.chapterPageKey(30, 0),
      utf8.encode(html),
    );
    await storage.writeBytes(
      StorageAdapter.chapterResourceKey(
        30,
        sha256.convert(utf8.encode('images/present.png')).toString(),
      ),
      Uint8List.fromList([7, 8]),
    );

    final content = await repo.getEpubPage(
      chapterId: 30,
      page: 0,
      allowFetch: false,
    );

    expect(content.fonts.map((f) => f.url).toList(), ['fonts/f.ttf']);
    expect(content.resources.keys.toList(), ['images/present.png']);
    expect(content.resources['images/present.png']?.bytes, [7, 8]);
    expect(
      () => content.resources['other'] = EncodedBytes(Uint8List(0)),
      throwsUnsupportedError,
    );
    verifyZeroInteractions(client);
  });

  test('does not fetch missing epub pages offline', () async {
    final storage = MemoryStorageAdapter();
    final repo = BookRepository(
      db: database,
      storage: storage,
      client: client,
      serverInstanceId: server,
    );
    await seedDownloadedChapter(chapterId: 31, format: .epub);
    await storage.writeBytes(
      StorageAdapter.chapterPageKey(31, 0),
      Uint8List(0),
    );
    await seedDownloadedChapter(chapterId: 32, format: .epub);
    await storage.writeBytes(
      StorageAdapter.chapterPageKey(32, 0),
      Uint8List.fromList([0xFF, 0xFE]),
    );

    for (final chapterId in [30, 31, 32]) {
      await expectLater(
        repo.getEpubPage(
          chapterId: chapterId,
          page: 0,
          allowFetch: false,
        ),
        throwsException,
      );
    }
    verifyZeroInteractions(client);
  });

  test('rethrows offline without deleting missing page rows', () async {
    final storage = MemoryStorageAdapter();
    final repo = BookRepository(
      db: database,
      storage: storage,
      client: client,
      serverInstanceId: server,
    );
    when(
      client.getImagePage(chapterId: 10, page: 0),
    ).thenThrow(Exception('offline'));
    when(client.getPdf(chapterId: 20)).thenThrow(Exception('offline'));
    when(
      client.getPageContent(chapterId: 30, page: 0),
    ).thenThrow(Exception('offline'));

    await seedDownloadedChapter(chapterId: 10, format: .image, pages: 2);
    await storage.writeBytes(
      StorageAdapter.chapterPageKey(10, 1),
      Uint8List.fromList([5, 6]),
    );
    await seedDownloadedChapter(chapterId: 20, format: .pdf);
    await storage.writeBytes(
      StorageAdapter.chapterPageKey(20, 0),
      Uint8List(0),
    );
    await seedDownloadedChapter(chapterId: 30, format: .epub);

    await expectLater(
      repo.getImagePage(chapterId: 10, page: 0),
      throwsException,
    );
    await expectLater(repo.getPdf(chapterId: 20), throwsException);
    await expectLater(
      repo.getEpubPage(chapterId: 30, page: 0),
      throwsException,
    );
    expect(
      await database.downloadDao.downloadedPageNumbers(
        serverInstanceId: server,
        chapterId: 10,
      ),
      {0, 1},
    );
    expect(
      await database.downloadDao.downloadedPageNumbers(
        serverInstanceId: server,
        chapterId: 20,
      ),
      {
        0,
      },
    );
    expect(
      await database.downloadDao.downloadedPageNumbers(
        serverInstanceId: server,
        chapterId: 30,
      ),
      {
        0,
      },
    );
  });

  test('falls back online when local files are missing', () async {
    final storage = MemoryStorageAdapter();
    final repo = BookRepository(
      db: database,
      storage: storage,
      client: client,
      serverInstanceId: server,
    );
    when(
      client.getImagePage(chapterId: 10, page: 0),
    ).thenAnswer((_) async => Uint8List.fromList([1, 2, 3]));
    when(
      client.getPdf(chapterId: 20),
    ).thenAnswer((_) async => Uint8List.fromList([4, 5, 6]));
    when(client.getPageContent(chapterId: 30, page: 0)).thenAnswer(
      (_) async => PageContent(
        root: DocumentFragment.html('<p>remote</p>'),
        fonts: const [],
      ),
    );

    await seedDownloadedChapter(chapterId: 10, format: .image, pages: 2);
    await storage.writeBytes(
      StorageAdapter.chapterPageKey(10, 0),
      Uint8List(0),
    );
    await storage.writeBytes(
      StorageAdapter.chapterPageKey(10, 1),
      Uint8List.fromList([9]),
    );
    await seedDownloadedChapter(chapterId: 20, format: .pdf);
    await seedDownloadedChapter(chapterId: 30, format: .epub);
    await storage.writeBytes(
      StorageAdapter.chapterPageKey(30, 0),
      Uint8List.fromList([0xFF, 0xFE]),
    );

    final image = await repo.getImagePage(chapterId: 10, page: 0);
    final pdf = await repo.getPdf(chapterId: 20);
    final epub = await repo.getEpubPage(chapterId: 30, page: 0);

    expect(
      image,
      ImageModel(data: EncodedBytes(Uint8List.fromList([1, 2, 3]))),
    );
    expect(
      pdf,
      PdfModel(data: EncodedBytes(Uint8List.fromList([4, 5, 6]))),
    );
    expect(epub.root.outerHtml, contains('remote'));
    expect(
      await database.downloadDao.downloadedPageNumbers(
        serverInstanceId: server,
        chapterId: 10,
      ),
      {
        0,
        1,
      },
    );
    expect(
      await database.downloadDao.downloadedPageNumbers(
        serverInstanceId: server,
        chapterId: 20,
      ),
      {
        0,
      },
    );
    expect(
      await database.downloadDao.downloadedPageNumbers(
        serverInstanceId: server,
        chapterId: 30,
      ),
      {
        0,
      },
    );
  });
}
