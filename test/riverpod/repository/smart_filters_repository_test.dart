import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/enums/filter_type.dart';
import 'package:kover/models/enums/format.dart';
import 'package:kover/models/enums/library_type.dart';
import 'package:kover/riverpod/repository/smart_filters_repository.dart';
import 'package:kover/sync/smart_filters_sync_operations.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

@GenerateNiceMocks([MockSpec<SmartFiltersSyncOperations>()])
import 'smart_filters_repository_test.mocks.dart';

void main() {
  late AppDatabase database;
  late MockSmartFiltersSyncOperations client;
  late SmartFiltersRepository repository;

  setUp(() async {
    database = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    client = MockSmartFiltersSyncOperations();
    repository = SmartFiltersRepository(db: database, client: client);
  });

  tearDown(() async {
    await database.close();
  });

  SmartFiltersCompanion filter({
    int id = 1,
    FilterType type = .series,
  }) {
    return SmartFiltersCompanion.insert(
      id: Value(id),
      name: const Value('filter'),
      filter: const Value('encoded'),
      type: type,
    );
  }

  Future<void> insertSeries(int id) async {
    await database
        .into(database.libraries)
        .insert(
          LibrariesCompanion.insert(
            id: const Value(1),
            name: 'library',
            type: LibraryType.manga,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await database
        .into(database.series)
        .insert(
          SeriesCompanion.insert(
            id: Value(id),
            libraryId: 1,
            name: 'series$id',
            format: Format.epub,
            created: DateTime.utc(2026),
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  Future<void> insertReadingList(int id) async {
    await database
        .into(database.readingLists)
        .insert(
          ReadingListsCompanion.insert(
            id: Value(id),
            title: 'reading list$id',
            owner: 'owner',
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  Future<void> insertPerson(int id) async {
    await database
        .into(database.people)
        .insert(
          PeopleCompanion.insert(id: Value(id), name: 'person$id'),
          mode: InsertMode.insertOrIgnore,
        );
  }

  test('syncSmartFilters links locally stored series targets', () async {
    await insertSeries(1);
    final smartFilter = filter(type: .series);
    when(client.getSmartFilters()).thenAnswer((_) async => [smartFilter]);
    when(client.getEntityIds(any)).thenAnswer((_) async => [99, 1]);

    await repository.syncSmartFilters();

    final links = await database.select(database.smartFilterSeries).get();
    expect(links, hasLength(1));
    expect(links.single.seriesId, 1);
    expect(links.single.sortOrder, 1);
  });

  test('syncSmartFilters links locally stored reading list targets', () async {
    await insertReadingList(1);
    final smartFilter = filter(type: .readingList);
    when(client.getSmartFilters()).thenAnswer((_) async => [smartFilter]);
    when(client.getEntityIds(any)).thenAnswer((_) async => [99, 1]);

    await repository.syncSmartFilters();

    final links = await database.select(database.smartFilterReadingList).get();
    expect(links, hasLength(1));
    expect(links.single.readingListId, 1);
    expect(links.single.sortOrder, 1);
  });

  test('syncSmartFilters links locally stored person targets', () async {
    await insertPerson(1);
    final smartFilter = filter(type: .person);
    when(client.getSmartFilters()).thenAnswer((_) async => [smartFilter]);
    when(client.getEntityIds(any)).thenAnswer((_) async => [99, 1]);

    await repository.syncSmartFilters();

    final links = await database.select(database.smartFilterPerson).get();
    expect(links, hasLength(1));
    expect(links.single.personId, 1);
    expect(links.single.sortOrder, 1);
  });

  test(
    'syncSmartFilters clears links when no targets exist locally',
    () async {
      await insertSeries(1);
      final smartFilter = filter(type: .series);
      await database.into(database.smartFilters).insert(smartFilter);
      await database
          .into(database.smartFilterSeries)
          .insert(
            SmartFilterSeriesCompanion.insert(
              smartFilterId: 1,
              seriesId: 1,
            ),
          );
      when(client.getSmartFilters()).thenAnswer((_) async => [smartFilter]);
      when(client.getEntityIds(any)).thenAnswer((_) async => [99]);

      await repository.syncSmartFilters();

      expect(await database.select(database.smartFilterSeries).get(), isEmpty);
    },
  );
}
