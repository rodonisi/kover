import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show DatabaseConnection, InsertMode;
import 'package:drift/native.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart';
import 'package:kover/api/openapi.swagger.dart' hide LibraryType;
import 'package:kover/database/app_database.dart';
import 'package:kover/models/encoded_bytes.dart';
import 'package:kover/models/enums/format.dart';
import 'package:kover/models/enums/library_type.dart';
import 'package:kover/models/font_face.dart';
import 'package:kover/models/page_content.dart';
import 'package:kover/riverpod/repository/download_repository.dart';
import 'package:kover/riverpod/repository/font_repository.dart';
import 'package:kover/sync/book_sync_operations.dart';
import 'package:kover/sync/chapter_sync_operations.dart';
import 'package:kover/sync/series_sync_operations.dart';
import 'package:kover/sync/volume_sync_operations.dart';
import 'package:kover/utils/cancellation_token.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import '../../helpers/database_scope.dart';
import '../../utils/storage/memory_storage_adapter.dart';
import 'download_repository_test.mocks.dart';

@GenerateNiceMocks([
  MockSpec<BookSyncOperations>(),
  MockSpec<ChapterSyncOperations>(),
  MockSpec<VolumeSyncOperations>(),
  MockSpec<SeriesSyncOperations>(),
  MockSpec<FontRepository>(),
])
void main() {
  const server = 1;
  provideDummy<PageContent>(
    PageContent(root: DocumentFragment(), fonts: const []),
  );

  late AppDatabase database;
  late MemoryStorageAdapter storage;
  late MockBookSyncOperations bookClient;
  late MockChapterSyncOperations chapterClient;
  late MockVolumeSyncOperations volumeClient;
  late MockSeriesSyncOperations seriesClient;
  late MockFontRepository fontsRepository;
  late DownloadRepository repository;

  setUp(() async {
    database = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    storage = MemoryStorageAdapter();
    bookClient = MockBookSyncOperations();
    chapterClient = MockChapterSyncOperations();
    volumeClient = MockVolumeSyncOperations();
    seriesClient = MockSeriesSyncOperations();
    fontsRepository = MockFontRepository();
    repository = DownloadRepository(
      db: database,
      storage: storage,
      fontsRepository: fontsRepository,
      bookClient: bookClient,
      chapterClient: chapterClient,
      volumeClient: volumeClient,
      seriesClient: seriesClient,
      serverInstanceId: server,
    );
  });

  tearDown(() async {
    repository.dispose();
    await database.close();
  });

  ChapterDto chapterDto({
    int id = 1,
    int volumeId = 2,
    int pages = 2,
    MangaFormat format = MangaFormat.image,
  }) {
    return ChapterDto(
      id: id,
      volumeId: volumeId,
      pages: pages,
      format: format,
    );
  }

  Future<void> seedChapterRow({
    required int id,
    required int volumeId,
    required int seriesId,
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
            id: seriesId,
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
            format: .image,
            minNumber: 1,
            maxNumber: 1,
            sortOrder: 1,
            ageRating: .unknown,
            publicationStatus: .unknown,
            wordCount: 0,
            releaseDate: now,
            created: now,
            lastModified: now,
            pages: 1,
          ),
        );
  }

  test('stalled page request times out instead of hanging', () {
    fakeAsync((async) {
      when(chapterClient.getChapter(1)).thenAnswer(
        (_) async => const ChapterDto(
          id: 1,
          volumeId: 2,
          pages: 1,
          format: MangaFormat.image,
        ),
      );
      when(
        bookClient.streamImagePage(
          chapterId: 1,
          page: 0,
          cancellationToken: anyNamed('cancellationToken'),
        ),
      ).thenAnswer((_) => Completer<List<int>>().future.asStream());

      Object? error;
      unawaited(
        repository.downloadChapter(chapterId: 1).catchError((Object e) {
          error = e;
        }),
      );

      async.flushMicrotasks();
      async.elapse(const Duration(minutes: 1));
      async.flushMicrotasks();

      expect(error, isA<TimeoutException>());
      verifyNever(
        fontsRepository.saveFonts(
          chapterId: anyNamed('chapterId'),
          fonts: anyNamed('fonts'),
          cancellationToken: anyNamed('cancellationToken'),
        ),
      );
      verifyNever(volumeClient.getVolume(any));
    });
  });

  test('closes sink and cancels mid-stream stall without partial writes', () {
    fakeAsync((async) {
      final probeStorage = _SinkClosingProbeAdapter();
      final probedRepo = DownloadRepository(
        db: database,
        storage: probeStorage,
        fontsRepository: fontsRepository,
        bookClient: bookClient,
        chapterClient: chapterClient,
        volumeClient: volumeClient,
        seriesClient: seriesClient,
        serverInstanceId: server,
      );
      addTearDown(probedRepo.dispose);
      var sourceCancelled = false;
      final stalled = StreamController<List<int>>(
        onCancel: () => sourceCancelled = true,
      );
      when(chapterClient.getChapter(1)).thenAnswer(
        (_) async => chapterDto(pages: 1),
      );
      when(
        bookClient.streamImagePage(
          chapterId: 1,
          page: 0,
          cancellationToken: anyNamed('cancellationToken'),
        ),
      ).thenAnswer((_) {
        stalled.add(const [1, 2, 3]);
        return stalled.stream;
      });

      Object? error;
      unawaited(
        probedRepo.downloadChapter(chapterId: 1).catchError((Object e) {
          error = e;
        }),
      );

      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 59));
      expect(error, isNull);

      async.elapse(const Duration(seconds: 1));
      async.flushMicrotasks();

      expect(error, isA<TimeoutException>());
      expect(probeStorage.sawDoneAfterError, isTrue);
      expect(sourceCancelled, isTrue);
      unawaited(stalled.close());
    });
  });

  test('throws exception for missing or invalid chapters', () async {
    when(chapterClient.getChapter(10)).thenAnswer((_) async => null);
    when(chapterClient.getChapter(11)).thenAnswer(
      (_) async => chapterDto(id: 11, format: .unknown),
    );
    when(chapterClient.getChapter(12)).thenAnswer(
      (_) async => chapterDto(id: 12, pages: 0),
    );

    for (final id in [10, 11, 12]) {
      await expectLater(
        repository.downloadChapter(chapterId: id),
        throwsException,
      );
    }
  });

  test('streams missing image pages and re-downloads missing files', () async {
    when(chapterClient.getChapter(1)).thenAnswer((_) async => chapterDto());
    when(
      volumeClient.getVolume(2),
    ).thenAnswer((_) async => const VolumeDto(id: 2, seriesId: 3));
    when(
      bookClient.streamImagePage(
        chapterId: 1,
        page: anyNamed('page'),
        cancellationToken: anyNamed('cancellationToken'),
      ),
    ).thenAnswer((inv) {
      final page = inv.namedArguments[#page] as int;
      return Stream.value([10 + page]);
    });

    await seedChapterRow(id: 1, volumeId: 2, seriesId: 3);
    await database.downloadDao.insertPagesBatch(
      [
        DownloadedPagesCompanion.insert(
          serverInstanceId: server,
          chapterId: 1,
          page: 0,
          path: StorageAdapter.chapterPageKey(1, 0),
        ),
        DownloadedPagesCompanion.insert(
          serverInstanceId: server,
          chapterId: 1,
          page: 1,
          path: StorageAdapter.chapterPageKey(1, 1),
        ),
      ],
      serverInstanceId: server,
    );
    await storage.writeBytes(
      StorageAdapter.chapterPageKey(1, 0),
      Uint8List.fromList([99]),
    );

    await repository.downloadChapter(chapterId: 1);

    verifyNever(
      bookClient.streamImagePage(
        chapterId: 1,
        page: 0,
        cancellationToken: anyNamed('cancellationToken'),
      ),
    );
    expect(await storage.readBytes(StorageAdapter.chapterPageKey(1, 0)), [99]);
    expect(await storage.readBytes(StorageAdapter.chapterPageKey(1, 1)), [11]);
  });

  test('keeps completed page indexed when sibling page fails', () async {
    when(chapterClient.getChapter(1)).thenAnswer((_) async => chapterDto());
    when(
      volumeClient.getVolume(2),
    ).thenAnswer((_) async => const VolumeDto(id: 2, seriesId: 3));
    when(
      bookClient.streamImagePage(
        chapterId: 1,
        page: 0,
        cancellationToken: anyNamed('cancellationToken'),
      ),
    ).thenAnswer((_) => Stream.value(const [10]));
    when(
      bookClient.streamImagePage(
        chapterId: 1,
        page: 1,
        cancellationToken: anyNamed('cancellationToken'),
      ),
    ).thenAnswer((_) => Stream.error(Exception('offline')));

    await seedChapterRow(id: 1, volumeId: 2, seriesId: 3);
    await expectLater(
      repository.downloadChapter(chapterId: 1),
      throwsException,
    );

    expect(
      await database.downloadDao.downloadedPageNumbers(
        serverInstanceId: server,
        chapterId: 1,
      ),
      {0},
    );

    when(
      bookClient.streamImagePage(
        chapterId: 1,
        page: 1,
        cancellationToken: anyNamed('cancellationToken'),
      ),
    ).thenAnswer((_) => Stream.value(const [11]));

    await repository.downloadChapter(chapterId: 1);

    verify(
      bookClient.streamImagePage(
        chapterId: 1,
        page: 0,
        cancellationToken: anyNamed('cancellationToken'),
      ),
    ).called(1);
    expect(
      await database.downloadDao.downloadedPageNumbers(
        serverInstanceId: server,
        chapterId: 1,
      ),
      {0, 1},
    );
  });

  test('downloads epub html, resources, fonts, and missing covers', () async {
    const face = FontFace(family: 'Book', url: 'fonts/b.ttf');
    when(chapterClient.getChapter(5)).thenAnswer(
      (_) async => chapterDto(id: 5, volumeId: 6, pages: 1, format: .epub),
    );
    when(
      volumeClient.getVolume(6),
    ).thenAnswer((_) async => const VolumeDto(id: 6, seriesId: 7));
    when(
      bookClient.getPageContent(
        chapterId: 5,
        page: 0,
        cancellationToken: anyNamed('cancellationToken'),
        failOnResourceError: true,
      ),
    ).thenAnswer(
      (_) async => PageContent(
        root: DocumentFragment.html('<p><img src="img/p.png"/></p>'),
        fonts: const [face],
        resources: {
          'img/p.png': EncodedBytes(Uint8List.fromList([1, 2])),
        },
      ),
    );
    when(
      chapterClient.getChapterCover(5),
    ).thenAnswer((_) async => Uint8List.fromList([5]));
    when(
      volumeClient.getVolumeCover(6),
    ).thenAnswer((_) async => Uint8List.fromList([6]));
    when(
      seriesClient.getSeriesCover(7),
    ).thenAnswer((_) async => Uint8List.fromList([7]));

    await seedChapterRow(id: 5, volumeId: 6, seriesId: 7);
    await repository.downloadChapter(chapterId: 5);

    expect(
      utf8.decode(
        (await storage.readBytes(StorageAdapter.chapterPageKey(5, 0)))!,
      ),
      '<p><img src="img/p.png"></p>',
    );
    expect(
      await storage.readBytes(
        StorageAdapter.chapterResourceKey(
          5,
          sha256.convert(utf8.encode('img/p.png')).toString(),
        ),
      ),
      [1, 2],
    );
    verify(
      fontsRepository.saveFonts(
        chapterId: 5,
        fonts: const [face],
        cancellationToken: anyNamed('cancellationToken'),
      ),
    ).called(1);
    expect(await storage.readBytes(StorageAdapter.coverKey(.chapters, 5)), [5]);
    expect(await storage.readBytes(StorageAdapter.coverKey(.volumes, 6)), [6]);
    expect(await storage.readBytes(StorageAdapter.coverKey(.series, 7)), [7]);
  });

  test('cancels in-flight download without persisting partial rows', () async {
    final token = CancellationToken();
    when(
      chapterClient.getChapter(4),
    ).thenAnswer((_) async => chapterDto(id: 4, pages: 1, format: .pdf));
    when(
      bookClient.streamPdf(chapterId: 4, cancellationToken: token),
    ).thenAnswer((_) async* {
      yield const [1, 2];
      token.cancel();
    });

    await expectLater(
      repository.downloadChapter(chapterId: 4, cancellationToken: token),
      throwsA(isA<CancellationException>()),
    );
    expect(
      await database.downloadDao.downloadedPageNumbers(
        serverInstanceId: server,
        chapterId: 4,
      ),
      isEmpty,
    );
  });

  test('deletes chapter, volume, and series files from storage', () async {
    for (final (id, volId, serId) in [(10, 1, 1), (11, 2, 1), (20, 3, 2)]) {
      await seedChapterRow(id: id, volumeId: volId, seriesId: serId);
      final key = StorageAdapter.chapterPageKey(id, 0);
      await storage.writeBytes(key, Uint8List.fromList([id]));
      await database.downloadDao.insertPage(
        DownloadedPagesCompanion.insert(
          serverInstanceId: server,
          chapterId: id,
          page: 0,
          path: key,
        ),
        serverInstanceId: server,
      );
    }

    await repository.deleteChapter(chapterId: 20);
    expect(await storage.exists(StorageAdapter.chapterPageKey(20, 0)), isFalse);

    await repository.deleteVolume(1);
    expect(await storage.exists(StorageAdapter.chapterPageKey(10, 0)), isFalse);
    expect(await storage.exists(StorageAdapter.chapterPageKey(11, 0)), isTrue);

    await repository.deleteSeries(seriesId: 1);
    expect(await storage.exists(StorageAdapter.chapterPageKey(11, 0)), isFalse);
  });

  test('aborts stalled pdf stream without storing partial file', () async {
    when(
      chapterClient.getChapter(1),
    ).thenAnswer((_) async => chapterDto(pages: 1, format: .pdf));
    when(bookClient.streamPdf(chapterId: 1)).thenAnswer((_) async* {
      yield const [1, 2, 3];
      throw TimeoutException('stalled', const Duration(seconds: 30));
    });

    final run = repository.downloadChapter(chapterId: 1);
    await expectLater(run, throwsA(isA<TimeoutException>()));
    expect(await storage.exists(StorageAdapter.chapterPageKey(1, 0)), isFalse);
    expect(
      await database.downloadDao.downloadedPageNumbers(
        serverInstanceId: server,
        chapterId: 1,
      ),
      isEmpty,
    );
  });

  test('cancellation aborts pending chapter metadata request', () async {
    final metadata = Completer<ChapterDto?>();
    when(chapterClient.getChapter(1)).thenAnswer((_) => metadata.future);
    final token = CancellationToken();

    final run = repository.downloadChapter(
      chapterId: 1,
      cancellationToken: token,
    );
    await pumpEventQueue();
    token.cancel();

    await expectLater(run, throwsA(isA<CancellationException>()));
    metadata.complete(chapterDto());
  });
}

class _SinkClosingProbeAdapter extends MemoryStorageAdapter {
  var sawDoneAfterError = false;

  @override
  Future<void> writeStream(String key, Stream<List<int>> chunks) {
    final done = Completer<void>();
    Object? firstError;
    chunks.listen(
      (_) {},
      onError: (Object e) => firstError ??= e,
      onDone: () {
        if (firstError != null) sawDoneAfterError = true;
        done.complete();
      },
      cancelOnError: false,
    );
    return done.future.then((_) {
      if (firstError case final error?) throw error;
    });
  }
}
