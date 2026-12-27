import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/reader_dao.dart';
import 'package:kover/riverpod/repository/reader_repository.dart';
import 'package:kover/sync/reader_sync_operations.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

@GenerateNiceMocks([
  MockSpec<AppDatabase>(),
  MockSpec<ReaderDao>(),
  MockSpec<ReaderSyncOperations>(),
])
import 'reader_repository_test.mocks.dart';

void main() {
  const server = 1;
  const user = 1;
  late MockAppDatabase mockDb;
  late MockReaderDao mockReaderDao;
  late MockReaderSyncOperations mockReaderClient;

  setUp(() {
    mockDb = MockAppDatabase();
    mockReaderDao = MockReaderDao();
    mockReaderClient = MockReaderSyncOperations();

    when(mockDb.readerDao).thenReturn(mockReaderDao);
  });

  group('progress sync', () {
    test('fetches when newer progress', () async {
      final repo = ReaderRepository(
        db: mockDb,
        readerClient: mockReaderClient,
        serverInstanceId: server,
        userId: user,
      );

      final now = DateTime.now();
      final yesterday = now.subtract(const Duration(days: 1));

      final expected = ReadingProgressCompanion(
        chapterId: const Value(1),
        volumeId: const Value(1),
        seriesId: const Value(1),
        libraryId: const Value(1),
        pagesRead: const Value(10),
        bookScrollId: const Value('scrollId'),
        totalReads: const Value(1),
        created: Value(yesterday),
        lastModified: Value(now),
      );

      when(
        mockReaderDao.getOutdatedChapterIds(
          serverInstanceId: server,
          userId: user,
        ),
      ).thenAnswer((_) async => [1]);
      when(mockReaderClient.getProgress(1)).thenAnswer((_) async => expected);

      await repo.refreshOutdatedProgress();

      verify(
        mockReaderDao.mergeProgressBatch(
          [expected],
          serverInstanceId: server,
          userId: user,
        ),
      ).called(1);
    });

    test('ensureSeriesProgress only fetches never-fetched chapters', () async {
      final repo = ReaderRepository(
        db: mockDb,
        readerClient: mockReaderClient,
        serverInstanceId: server,
        userId: user,
      );

      final expected = const ReadingProgressCompanion(
        chapterId: Value(1),
        seriesId: Value(1),
        pagesRead: Value(10),
      );

      when(
        mockReaderDao.getOutdatedChapterIds(
          serverInstanceId: server,
          userId: user,
          seriesId: 1,
          onlyMissing: true,
        ),
      ).thenAnswer((_) async => [1]);
      when(mockReaderClient.getProgress(1)).thenAnswer((_) async => expected);

      await repo.ensureSeriesProgress(seriesId: 1);

      verify(
        mockReaderDao.getOutdatedChapterIds(
          serverInstanceId: server,
          userId: user,
          seriesId: 1,
          onlyMissing: true,
        ),
      ).called(1);
      verify(
        mockReaderDao.mergeProgressBatch(
          [expected],
          serverInstanceId: server,
          userId: user,
        ),
      ).called(1);
    });

    test('refreshChapterProgress merges the server progress', () async {
      final repo = ReaderRepository(
        db: mockDb,
        readerClient: mockReaderClient,
        serverInstanceId: server,
        userId: user,
      );

      final remote = ReadingProgressCompanion(
        chapterId: const Value(1),
        seriesId: const Value(1),
        pagesRead: const Value(10),
        bookScrollId: const Value('scrollId'),
        lastModified: Value(DateTime.now()),
      );

      when(mockReaderClient.getProgress(1)).thenAnswer((_) async => remote);

      await repo.refreshChapterProgress(chapterId: 1);

      verify(
        mockReaderDao.mergeProgressBatch(
          [remote],
          serverInstanceId: server,
          userId: user,
        ),
      ).called(1);
    });

    test('refreshChapterProgress also stores unread progress', () async {
      final repo = ReaderRepository(
        db: mockDb,
        readerClient: mockReaderClient,
        serverInstanceId: server,
        userId: user,
      );

      final remote = ReadingProgressCompanion(
        chapterId: const Value(1),
        pagesRead: const Value(0),
        lastModified: Value(DateTime.utc(1)),
      );

      when(mockReaderClient.getProgress(1)).thenAnswer((_) async => remote);

      await repo.refreshChapterProgress(chapterId: 1);

      verify(
        mockReaderDao.mergeProgressBatch(
          [remote],
          serverInstanceId: server,
          userId: user,
        ),
      ).called(1);
    });
  });
}

class ReaderProgressCompanion {}
