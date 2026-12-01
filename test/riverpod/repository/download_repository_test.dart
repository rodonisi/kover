import 'dart:async';
import 'dart:typed_data';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/riverpod/repository/download_repository.dart';
import 'package:kover/riverpod/repository/font_repository.dart';
import 'package:kover/sync/book_sync_operations.dart';
import 'package:kover/sync/chapter_sync_operations.dart';
import 'package:kover/sync/series_sync_operations.dart';
import 'package:kover/sync/volume_sync_operations.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import 'download_repository_test.mocks.dart';

@GenerateNiceMocks([
  MockSpec<BookSyncOperations>(),
  MockSpec<ChapterSyncOperations>(),
  MockSpec<VolumeSyncOperations>(),
  MockSpec<SeriesSyncOperations>(),
  MockSpec<FontRepository>(),
])
void main() {
  late AppDatabase database;
  late MockBookSyncOperations bookClient;
  late MockChapterSyncOperations chapterClient;
  late MockVolumeSyncOperations volumeClient;
  late MockSeriesSyncOperations seriesClient;
  late MockFontRepository fontsRepository;
  late DownloadRepository repository;

  setUp(() {
    database = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    bookClient = MockBookSyncOperations();
    chapterClient = MockChapterSyncOperations();
    volumeClient = MockVolumeSyncOperations();
    seriesClient = MockSeriesSyncOperations();
    fontsRepository = MockFontRepository();
    repository = DownloadRepository(
      db: database,
      fontsRepository: fontsRepository,
      bookClient: bookClient,
      chapterClient: chapterClient,
      volumeClient: volumeClient,
      seriesClient: seriesClient,
    );
  });

  tearDown(() async {
    await database.close();
  });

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
        bookClient.getImagePage(chapterId: 1, page: 0),
      ).thenAnswer((_) => Completer<Uint8List>().future);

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
        fontsRepository.saveFonts(any),
      );
      verifyNever(volumeClient.getVolume(any));
    });
  });
}
