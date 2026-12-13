import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/series_dao.dart';
import 'package:kover/riverpod/repository/want_to_read_repository.dart';
import 'package:kover/sync/want_to_read_sync_operations.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

@GenerateNiceMocks([
  MockSpec<AppDatabase>(),
  MockSpec<SeriesDao>(),
  MockSpec<WantToReadSyncOperations>(),
])
import 'want_to_read_repository_test.mocks.dart';

void main() {
  late MockAppDatabase mockDb;
  late MockSeriesDao mockDao;
  late MockWantToReadSyncOperations mockClient;
  late WantToReadRepository repo;

  setUp(() {
    mockDb = MockAppDatabase();
    mockDao = MockSeriesDao();
    mockClient = MockWantToReadSyncOperations();
    when(mockDb.seriesDao).thenReturn(mockDao);
    repo = WantToReadRepository(mockDb, mockClient);
  });

  WantToReadData stored({
    int seriesId = 1,
    bool isWantToRead = true,
    bool dirty = false,
  }) {
    return WantToReadData(
      seriesId: seriesId,
      isWantToRead: isWantToRead,
      dirty: dirty,
    );
  }

  test('add pushes and clears dirty on success', () async {
    when(mockDao.upsertWantToRead(any)).thenAnswer((_) async {});
    when(mockClient.add(any)).thenAnswer((_) async {});

    await repo.add(1);

    verify(mockClient.add([1])).called(1);
    verify(mockDao.clearDirtyWantToRead([1])).called(1);
  });

  test('add leaves dirty on failure', () async {
    when(mockDao.upsertWantToRead(any)).thenAnswer((_) async {});
    when(mockClient.add(any)).thenThrow(Exception('boom'));

    await repo.add(1);

    verifyNever(mockDao.clearDirtyWantToRead(any));
  });

  test('remove does nothing when the series is not want-to-read', () async {
    when(mockDao.getWantToRead(1)).thenAnswer((_) async => null);

    await repo.remove(1);

    verifyNever(mockDao.removeWantToRead(seriesId: anyNamed('seriesId')));
    verifyNever(mockClient.remove(any));
  });

  test('remove pushes and deletes the row on success', () async {
    when(mockDao.getWantToRead(1)).thenAnswer((_) async => stored());
    when(mockDao.removeWantToRead(seriesId: 1)).thenAnswer((_) async {});
    when(mockClient.remove(any)).thenAnswer((_) async {});

    await repo.remove(1);

    verify(mockClient.remove([1])).called(1);
    verify(mockDao.deleteWantToRead([1])).called(1);
  });

  test('remove keeps dirty row on failure', () async {
    when(mockDao.getWantToRead(1)).thenAnswer((_) async => stored());
    when(mockDao.removeWantToRead(seriesId: 1)).thenAnswer((_) async {});
    when(mockClient.remove(any)).thenThrow(Exception('boom'));

    await repo.remove(1);

    verifyNever(mockDao.deleteWantToRead(any));
  });

  test(
    'merge pushes rows sequentially and continues after a failure',
    () async {
      when(mockDao.getDirtyWantToRead()).thenAnswer(
        (_) async => [
          stored(seriesId: 1),
          stored(seriesId: 2, isWantToRead: false),
          stored(seriesId: 3),
        ],
      );
      when(mockClient.add([1])).thenAnswer((_) async {});
      when(mockClient.remove([2])).thenAnswer((_) async {});
      when(mockClient.add([3])).thenThrow(Exception('boom'));
      when(mockDao.clearDirtyWantToRead(any)).thenAnswer((_) async {});
      when(mockDao.deleteWantToRead(any)).thenAnswer((_) async {});

      await repo.mergeWantToRead();

      verifyInOrder([
        mockClient.add([1]),
        mockDao.clearDirtyWantToRead([1]),
        mockClient.remove([2]),
        mockDao.deleteWantToRead([2]),
        mockClient.add([3]),
      ]);
      verifyNever(mockDao.clearDirtyWantToRead([3]));
    },
  );

  test('merge does nothing when there are no dirty rows', () async {
    when(mockDao.getDirtyWantToRead()).thenAnswer((_) async => []);

    await repo.mergeWantToRead();

    verifyNever(mockClient.add(any));
    verifyNever(mockClient.remove(any));
  });

  test('refresh reconciles the server list locally', () async {
    final remote = [const SeriesCompanion(id: Value(1))];
    when(mockClient.getWantToReadList()).thenAnswer((_) async => remote);
    when(
      mockDao.reconcileWantToReadFromSeriesBatch(any),
    ).thenAnswer((_) async {});

    await repo.refreshWantToRead();

    verify(mockDao.reconcileWantToReadFromSeriesBatch(remote)).called(1);
  });
}
