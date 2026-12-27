import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/series_dao.dart';
import 'package:kover/models/encoded_bytes.dart';
import 'package:kover/models/enums/format.dart';
import 'package:kover/models/enums/library_type.dart';
import 'package:kover/models/image_model.dart';
import 'package:kover/riverpod/repository/series_repository.dart';
import 'package:kover/sync/chapter_sync_operations.dart';
import 'package:kover/sync/series_sync_operations.dart';
import 'package:kover/sync/volume_sync_operations.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import '../../helpers/database_scope.dart';
import '../../utils/storage/memory_storage_adapter.dart';
import 'series_repository_test.mocks.dart';

@GenerateNiceMocks([
  MockSpec<AppDatabase>(),
  MockSpec<SeriesDao>(),
  MockSpec<MultiSelectable<SeriesData>>(),
  MockSpec<SeriesSyncOperations>(),
  MockSpec<ChapterSyncOperations>(),
  MockSpec<VolumeSyncOperations>(),
])
void main() {
  const server = 1;
  const user = 1;
  late MockAppDatabase mockAppDatabase;
  late MockSeriesDao mockSeriesDao;
  late MockSeriesSyncOperations mockSeriesSyncOperations;
  late MockVolumeSyncOperations mockVolumeSyncOperations;
  late MockChapterSyncOperations mockChapterSyncOperations;
  late MockMultiSelectable selectable;

  setUp(() {
    mockAppDatabase = MockAppDatabase();
    mockSeriesDao = MockSeriesDao();
    selectable = MockMultiSelectable();
    mockSeriesSyncOperations = MockSeriesSyncOperations();
    mockVolumeSyncOperations = MockVolumeSyncOperations();
    mockChapterSyncOperations = MockChapterSyncOperations();

    when(mockAppDatabase.seriesDao).thenReturn(mockSeriesDao);
    when(
      mockSeriesDao.allSeries(serverInstanceId: server, userId: user),
    ).thenReturn(selectable);
    when(mockSeriesSyncOperations.getSeriesDetail(any)).thenAnswer(
      (inv) async => SeriesDetailCompanions(
        seriesId: inv.positionalArguments.first as int,
        storyline: const [],
        specials: const [],
        chapters: const [],
        volumes: const [],
      ),
    );
  });

  SeriesRepository buildMockRepo() {
    return SeriesRepository(
      db: mockAppDatabase,
      storage: MemoryStorageAdapter(),
      client: mockSeriesSyncOperations,
      volumeClient: mockVolumeSyncOperations,
      chapterClient: mockChapterSyncOperations,
      serverInstanceId: server,
      userId: user,
    );
  }

  group('series sync', () {
    test('upserts fetched series and removes series not on server', () async {
      final repo = buildMockRepo();
      final now = DateTime.now();

      final entries = [
        SyncedSeries(
          series: SeriesCompanion(
            serverInstanceId: const Value(server),
            id: const Value(1),
            libraryId: const Value(1),
            name: const Value('name'),
            format: const Value(.epub),
            created: Value(now),
          ),
        ),
      ];

      final existingRows = [
        SeriesData(
          serverInstanceId: server,
          id: 1,
          libraryId: 1,
          name: 'name',
          format: .epub,
          pages: 0,
          wordCount: 0,
          isBlacklisted: false,
          created: now,
          lastChapterAdded: now,
        ),
        SeriesData(
          serverInstanceId: server,
          id: 2,
          libraryId: 1,
          name: 'name2',
          format: .epub,
          pages: 0,
          wordCount: 0,
          isBlacklisted: false,
          created: now,
          lastChapterAdded: now,
        ),
      ];

      when(mockSeriesSyncOperations.getAllSeries()).thenAnswer(
        (_) async => entries,
      );
      when(selectable.get()).thenAnswer((_) async => existingRows);

      await repo.refreshAllSeries();

      verify(
        mockSeriesDao.reconcileSeriesBatch(
          any,
          serverInstanceId: server,
          userId: user,
          remoteLastReadBySeriesId: anyNamed('remoteLastReadBySeriesId'),
        ),
      ).called(1);
      verifyNever(mockSeriesSyncOperations.getSeriesDetail(any));
    });

    test(
      'omits null remote last read values when refreshing recently updated',
      () async {
        final repo = buildMockRepo();
        final now = DateTime.utc(2026, 1, 2);

        when(mockSeriesSyncOperations.getRecentlyUpdated()).thenAnswer(
          (_) async => [
            SyncedSeries(
              series: SeriesCompanion(
                serverInstanceId: const Value(server),
                id: const Value(1),
                libraryId: const Value(1),
                name: const Value('name'),
                format: const Value(.epub),
                created: Value(now),
              ),
              remoteLastRead: now,
              isRecentlyUpdated: true,
            ),
            SyncedSeries(
              series: SeriesCompanion(
                serverInstanceId: const Value(server),
                id: const Value(2),
                libraryId: const Value(1),
                name: const Value('name'),
                format: const Value(.epub),
                created: Value(now),
              ),
              isRecentlyUpdated: true,
            ),
          ],
        );
        when(
          mockSeriesDao.upsertRecentlyUpdated(
            any,
            serverInstanceId: server,
            userId: user,
            remoteLastReadBySeriesId: anyNamed('remoteLastReadBySeriesId'),
          ),
        ).thenAnswer((_) async {});

        await repo.refreshRecentlyUpdated();

        final captured = verify(
          mockSeriesDao.upsertRecentlyUpdated(
            captureAny,
            serverInstanceId: server,
            userId: user,
            remoteLastReadBySeriesId: captureAnyNamed(
              'remoteLastReadBySeriesId',
            ),
          ),
        ).captured;
        expect(
          (captured[0] as Iterable<SeriesCompanion>).map(
            (entry) => entry.id.value,
          ),
          [1, 2],
        );
        expect(captured[1], {1: now});
      },
    );

    test('fetches details for ids returned by the outdated query', () async {
      final repo = buildMockRepo();

      when(
        mockSeriesDao.getOutdatedDetailsSeriesIds(
          serverInstanceId: server,
          userId: user,
        ),
      ).thenAnswer(
        (_) async => [1, 2],
      );

      await repo.refreshOutdatedDetails();

      verify(mockSeriesSyncOperations.getSeriesDetail(1)).called(1);
      verify(mockSeriesSyncOperations.getSeriesDetail(2)).called(1);
      verify(
        mockSeriesDao.upsertDetailsBatch(
          any,
          serverInstanceId: server,
          userId: user,
        ),
      ).called(1);
    });

    test('does not fetch details when no outdated ids', () async {
      final repo = buildMockRepo();

      when(
        mockSeriesDao.getOutdatedDetailsSeriesIds(
          serverInstanceId: server,
          userId: user,
        ),
      ).thenAnswer(
        (_) async => [],
      );

      await repo.refreshOutdatedDetails();

      verifyNever(mockSeriesSyncOperations.getSeriesDetail(any));
      verifyNever(
        mockSeriesDao.upsertDetailsBatch(
          any,
          serverInstanceId: server,
          userId: user,
        ),
      );
    });
  });

  group('on deck sync', () {
    SeriesData onDeckSeries(DateTime now) {
      return SeriesData(
        serverInstanceId: server,
        id: 1,
        libraryId: 1,
        name: 'name',
        format: .epub,
        pages: 0,
        wordCount: 0,
        isBlacklisted: false,
        created: now,
        lastChapterAdded: now,
      );
    }

    test(
      'when remote not on deck and no dirty progress, removal is added',
      () async {
        final repo = buildMockRepo();
        final now = DateTime.now();

        when(mockSeriesSyncOperations.getOnDeck()).thenAnswer((_) async => []);
        when(
          mockSeriesDao.getOnDeck(
            serverInstanceId: server,
            userId: user,
          ),
        ).thenAnswer((_) async => [onDeckSeries(now)]);
        when(
          mockSeriesDao.getDirtyOnDeckRemovalSeriesIds(
            serverInstanceId: server,
            userId: user,
          ),
        ).thenAnswer((_) async => []);

        await repo.syncOnDeck();

        final captured = verify(
          mockSeriesDao.upsertOnDeckRemovalBatch(
            captureAny,
            serverInstanceId: server,
            userId: user,
          ),
        ).captured;

        final removals = captured.single;
        expect(removals, hasLength(1));
        final removal = removals.single as OnDeckRemovalCompanion;
        expect(removal.seriesId.value, equals(1));
        expect(removal.dirty.present, isFalse);
      },
    );

    test(
      'when remote on deck and dirty removal is outdated, removal is cleared',
      () async {
        final repo = buildMockRepo();
        final now = DateTime.now();
        final yesterday = now.subtract(const Duration(days: 1));

        when(mockSeriesSyncOperations.getOnDeck()).thenAnswer(
          (_) async => [
            SyncedSeries(
              series: SeriesCompanion(
                serverInstanceId: const Value(server),
                id: const Value(1),
                libraryId: const Value(1),
                name: const Value('name'),
                format: const Value(.epub),
                created: Value(now),
                lastChapterAdded: Value(now),
              ),
              remoteLastRead: now,
            ),
          ],
        );
        when(
          mockSeriesDao.getOnDeck(
            serverInstanceId: server,
            userId: user,
          ),
        ).thenAnswer((_) async => [onDeckSeries(now)]);
        when(
          mockSeriesDao.getDirtyOnDeckRemovalSeriesIds(
            serverInstanceId: server,
            userId: user,
          ),
        ).thenAnswer(
          (_) async => [
            OnDeckRemovalData(
              userId: user,
              serverInstanceId: server,
              seriesId: 1,
              dirty: true,
              created: yesterday,
            ),
          ],
        );

        await repo.syncOnDeck();

        verify(
          mockSeriesDao.clearOnDeckRemovalForSeriesBatch(
            {1},
            serverInstanceId: server,
            userId: user,
            cleanOnly: anyNamed('cleanOnly'),
          ),
        ).called(1);
        verifyNever(
          mockSeriesSyncOperations.removeFromOnDeck(
            seriesId: anyNamed('seriesId'),
          ),
        );
      },
    );

    test('when dirty removal is not outdated, removal is pushed', () async {
      final repo = buildMockRepo();
      final now = DateTime.now();
      final yesterday = now.subtract(const Duration(days: 1));

      when(mockSeriesSyncOperations.getOnDeck()).thenAnswer((_) async => []);
      when(
        mockSeriesDao.getOnDeck(
          serverInstanceId: server,
          userId: user,
        ),
      ).thenAnswer((_) async => [onDeckSeries(now)]);
      when(
        mockSeriesDao.getDirtyOnDeckRemovalSeriesIds(
          serverInstanceId: server,
          userId: user,
        ),
      ).thenAnswer(
        (_) async => [
          OnDeckRemovalData(
            userId: user,
            serverInstanceId: server,
            seriesId: 1,
            dirty: true,
            created: yesterday,
          ),
        ],
      );
      when(
        mockSeriesSyncOperations.removeFromOnDeck(seriesId: 1),
      ).thenAnswer((_) async => true);

      await repo.syncOnDeck();

      verify(mockSeriesSyncOperations.removeFromOnDeck(seriesId: 1)).called(1);
      verify(
        mockSeriesDao.clearDirtyOnDeckRemovalForSeries(
          {1},
          serverInstanceId: server,
          userId: user,
        ),
      ).called(1);
      verifyNever(
        mockSeriesDao.clearOnDeckRemovalForSeriesBatch(
          any,
          serverInstanceId: server,
          userId: user,
          cleanOnly: anyNamed('cleanOnly'),
        ),
      );
    });

    test('when push fails, dirty removal is not cleared', () async {
      final repo = buildMockRepo();
      final now = DateTime.now();
      final yesterday = now.subtract(const Duration(days: 1));

      when(mockSeriesSyncOperations.getOnDeck()).thenAnswer((_) async => []);
      when(
        mockSeriesDao.getOnDeck(
          serverInstanceId: server,
          userId: user,
        ),
      ).thenAnswer((_) async => [onDeckSeries(now)]);
      when(
        mockSeriesDao.getDirtyOnDeckRemovalSeriesIds(
          serverInstanceId: server,
          userId: user,
        ),
      ).thenAnswer(
        (_) async => [
          OnDeckRemovalData(
            userId: user,
            serverInstanceId: server,
            seriesId: 1,
            dirty: true,
            created: yesterday,
          ),
        ],
      );
      when(
        mockSeriesSyncOperations.removeFromOnDeck(seriesId: 1),
      ).thenAnswer((_) async => false);

      await repo.syncOnDeck();

      verify(mockSeriesSyncOperations.removeFromOnDeck(seriesId: 1)).called(1);
      verifyNever(
        mockSeriesDao.clearDirtyOnDeckRemovalForSeries(
          any,
          serverInstanceId: server,
          userId: user,
        ),
      );
    });
  });

  group('series covers', () {
    late AppDatabase db;
    late MemoryStorageAdapter storage;
    late SeriesRepository repo;

    setUp(() async {
      db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      await seedScope(db);
      storage = MemoryStorageAdapter();
      repo = SeriesRepository(
        db: db,
        storage: storage,
        client: mockSeriesSyncOperations,
        volumeClient: mockVolumeSyncOperations,
        chapterClient: mockChapterSyncOperations,
        serverInstanceId: server,
        userId: user,
      );
    });

    tearDown(() => db.close());

    test('falls back online when cover file is missing', () async {
      await db
          .into(db.libraries)
          .insert(
            LibrariesCompanion.insert(
              serverInstanceId: server,
              id: 1,
              name: 'Lib',
              type: LibraryType.manga,
            ),
            mode: InsertMode.insertOrIgnore,
          );
      await db
          .into(db.series)
          .insert(
            SeriesCompanion.insert(
              serverInstanceId: server,
              id: 5,
              libraryId: 1,
              name: 'S5',
              format: Format.archive,
              created: DateTime.utc(2026),
            ),
          );
      final path = StorageAdapter.coverKey(.series, 5);
      await db.seriesDao.upsertSeriesCover(
        serverInstanceId: server,
        SeriesCoversCompanion.insert(
          serverInstanceId: server,
          seriesId: 5,

          path: path,
          lastModified: DateTime.utc(2026),
        ),
      );
      when(mockSeriesSyncOperations.getSeriesCover(5)).thenAnswer(
        (_) async => Uint8List.fromList([7, 8, 9]),
      );

      final fallback = await repo.watchSeriesCover(5).first;

      expect(
        fallback,
        ImageModel(data: EncodedBytes(Uint8List.fromList([7, 8, 9]))),
      );
      expect(
        await db.seriesDao
            .seriesCover(serverInstanceId: server, seriesId: 5)
            .getSingleOrNull(),
        isNotNull,
      );
    });

    test('skips empty covers and stores fetched ones', () async {
      await db
          .into(db.libraries)
          .insert(
            LibrariesCompanion.insert(
              serverInstanceId: server,
              id: 1,
              name: 'Lib',
              type: LibraryType.manga,
            ),
          );
      for (final id in [1, 2]) {
        await db
            .into(db.series)
            .insert(
              SeriesCompanion.insert(
                serverInstanceId: server,
                id: id,
                libraryId: 1,
                name: 'S$id',
                format: Format.archive,
                created: DateTime.utc(2026),
              ),
            );
      }

      when(
        mockSeriesSyncOperations.getSeriesCover(1),
      ).thenAnswer((_) async => null);
      when(mockSeriesSyncOperations.getSeriesCover(2)).thenAnswer(
        (_) async => Uint8List.fromList([4, 5]),
      );

      await repo.fetchMissingCovers();

      expect(
        await db.seriesDao
            .seriesCover(serverInstanceId: server, seriesId: 1)
            .getSingleOrNull(),
        isNull,
      );
      final stored = await db.seriesDao
          .seriesCover(serverInstanceId: server, seriesId: 2)
          .getSingleOrNull();
      expect(stored?.path, StorageAdapter.coverKey(.series, 2));
      expect(stored?.lastModified.millisecondsSinceEpoch, greaterThan(0));
      expect(
        await storage.readBytes(StorageAdapter.coverKey(.series, 2)),
        Uint8List.fromList([4, 5]),
      );
    });

    test('emits updated cover only when timestamp changes', () async {
      await db
          .into(db.libraries)
          .insert(
            LibrariesCompanion.insert(
              serverInstanceId: server,
              id: 1,
              name: 'Lib',
              type: LibraryType.manga,
            ),
            mode: InsertMode.insertOrIgnore,
          );
      await db
          .into(db.series)
          .insert(
            SeriesCompanion.insert(
              serverInstanceId: server,
              id: 7,
              libraryId: 1,
              name: 'S7',
              format: Format.archive,
              created: DateTime.utc(2026),
            ),
          );
      final initialTime = DateTime.utc(2026, 1, 1, 0, 0, 0);
      final updatedTime = initialTime.add(const Duration(seconds: 1));
      final path = StorageAdapter.coverKey(.series, 7);
      await storage.writeBytes(path, Uint8List.fromList([1, 2, 3]));
      await db.seriesDao.upsertSeriesCover(
        serverInstanceId: server,
        SeriesCoversCompanion.insert(
          serverInstanceId: server,
          seriesId: 7,
          path: path,
          lastModified: initialTime,
        ),
      );

      final emissions = <ImageModel?>[];
      final sub = repo.watchSeriesCover(7).listen(emissions.add);
      addTearDown(sub.cancel);
      await pumpEventQueue();
      expect(emissions, [
        ImageModel(data: EncodedBytes(Uint8List.fromList([1, 2, 3]))),
      ]);

      await storage.writeBytes(path, Uint8List.fromList([4, 5, 6]));
      await db.seriesDao.upsertSeriesCover(
        serverInstanceId: server,
        SeriesCoversCompanion.insert(
          serverInstanceId: server,
          seriesId: 7,
          path: path,
          lastModified: initialTime,
        ),
      );
      await pumpEventQueue();
      expect(emissions, hasLength(1));

      await db.seriesDao.upsertSeriesCover(
        serverInstanceId: server,
        SeriesCoversCompanion.insert(
          serverInstanceId: server,
          seriesId: 7,
          path: path,
          lastModified: updatedTime,
        ),
      );
      await pumpEventQueue();
      expect(emissions, [
        ImageModel(data: EncodedBytes(Uint8List.fromList([1, 2, 3]))),
        ImageModel(data: EncodedBytes(Uint8List.fromList([4, 5, 6]))),
      ]);
    });
  });
}
