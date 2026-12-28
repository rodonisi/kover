import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/riverpod/repository/reading_lists_repository.dart';
import 'package:kover/sync/reading_list_sync_operations.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import '../../utils/storage/memory_storage_adapter.dart';
@GenerateNiceMocks([MockSpec<ReadingListSyncOperations>()])
import 'reading_lists_repository_test.mocks.dart';

void main() {
  test('fetchMissingCovers fetches only uncached reading lists', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final storage = MemoryStorageAdapter();
    final client = MockReadingListSyncOperations();
    final now = DateTime.utc(2026);
    final bytes = Uint8List.fromList([1, 2, 3]);

    await db.collections.insertOne(
      CollectionsCompanion.insert(title: 'col', owner: 'o', lastSynced: now),
    );
    await db.readingListsDao.upsertReadingListsBatch([
      ReadingListsCompanion.insert(id: const Value(2), title: 'a', owner: 'o'),
      ReadingListsCompanion.insert(id: const Value(3), title: 'b', owner: 'o'),
    ]);
    await db.readingListCovers.insertOne(
      ReadingListCover(readingListId: 3, path: 'existing', lastModified: now),
    );
    when(client.getReadingListCover(any)).thenAnswer((_) async => bytes);

    await ReadingListsRepository(
      db: db,
      storage: storage,
      client: client,
    ).fetchMissingCovers();

    verify(client.getReadingListCover(2)).called(1);
    verifyNoMoreInteractions(client);
    final key = StorageAdapter.coverKey(.readingLists, 2);
    final covers = await db.select(db.readingListCovers).get();
    expect(covers.map((c) => c.path), unorderedEquals([key, 'existing']));
    expect(await storage.readBytes(key), bytes);
  });
}
