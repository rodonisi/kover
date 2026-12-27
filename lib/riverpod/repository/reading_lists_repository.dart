import 'package:kover/database/app_database.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/chapter_model.dart';
import 'package:kover/models/encoded_bytes.dart';
import 'package:kover/models/enums/order_by_option.dart';
import 'package:kover/models/enums/sort_direction.dart';
import 'package:kover/models/image_model.dart';
import 'package:kover/models/reading_list_model.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/sync/reading_list_sync_operations.dart';
import 'package:kover/utils/chunked_fetch.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'reading_lists_repository.g.dart';

@Riverpod(keepAlive: true)
ReadingListsRepository readingListsRepository(Ref ref) {
  final db = ref.watch(databaseProvider);
  final storage = ref.watch(storageAdapterProvider);
  final restClient = ref.watch(restClientProvider);
  final serverInstanceId = ref.watch(activeServerInstanceIdProvider);
  final userId = ref.watch(activeLocalUserIdProvider);
  if (serverInstanceId == null || userId == null) {
    throw NoCredentialsException();
  }
  final client = ReadingListSyncOperations(
    client: restClient,
    serverInstanceId: serverInstanceId,
  );

  return ReadingListsRepository(
    db: db,
    storage: storage,
    client: client,
    serverInstanceId: serverInstanceId,
    userId: userId,
  );
}

class const ReadingListsRepository({
  required final AppDatabase _db,
  required final StorageAdapter _storage,
  required final ReadingListSyncOperations _client,
  required final int _serverInstanceId,
  required final int _userId,
}) {
  /// Watch all reading lists, optionally filtered by [query] and ordered by
  /// [orderBy] in [direction].
  Stream<List<ReadingListModel>> watchReadingLists({
    String query = '',
    UnorderedSortOption orderBy = .name,
    SortDirection direction = .ascending,
  }) {
    return _db.readingListsDao
        .allReadingLists(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          query: query,
          orderBy: orderBy,
          direction: direction,
        )
        .watch()
        .map(
          (lists) => lists
              .map((list) => ReadingListModel.fromDatabaseModel(list))
              .toList(),
        );
  }

  /// Watch a single reading list by [readingListId].
  Stream<ReadingListModel> watchReadingList({required int readingListId}) {
    return _db.readingListsDao
        .watchReadingList(
          readingListId,
          serverInstanceId: _serverInstanceId,
          userId: _userId,
        )
        .map(
          (entry) => ReadingListModel.fromDatabaseModel(entry),
        );
  }

  /// Watch chapters in a reading list by [readingListId].
  Stream<List<ChapterModel>> watchReadingListChapters({
    required int readingListId,
  }) {
    return _db.readingListsDao
        .readingListChapters(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          readingListId: readingListId,
        )
        .watch()
        .map(
          (chapters) => chapters.map(ChapterModel.fromDatabaseModel).toList(),
        );
  }

  /// Watch reading progress percent for a reading list by [readingListId].
  Stream<double> watchReadingListProgress({required int readingListId}) {
    return _db.readingListsDao
        .readingListProgress(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          readingListId: readingListId,
        )
        .watchSingle();
  }

  /// Watch cover for a reading list by [readingListId].
  Stream<ImageModel?> watchReadingListCover({required int readingListId}) {
    return _db.readingListsDao
        .readingListCover(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          readingListId: readingListId,
        )
        .watchSingleOrNull()
        .distinct()
        .asyncMap((cover) async {
          if (cover != null) {
            final bytes = await _storage.readBytes(cover.path);
            if (bytes != null && bytes.isNotEmpty) {
              return ImageModel(data: EncodedBytes(bytes));
            }
          }

          try {
            final remoteCover = await _client.getReadingListCover(
              readingListId,
            );
            if (remoteCover != null) {
              return ImageModel(data: EncodedBytes(remoteCover));
            }
          } catch (_) {
            return null;
          }

          return null;
        });
  }

  /// Refresh all reading lists.
  Future<void> refreshReadingLists() async {
    final readingLists = await _client.getReadingLists();

    await _db.readingListsDao.upsertReadingListsBatch(
      readingLists,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );

    await chunkedFetch<
      ReadingListsCompanion,
      ({int readingListId, Iterable<ReadingListsChaptersCompanion> chapters})
    >(
      items: readingLists,
      fetchCallback: (list) async => (
        readingListId: list.id.value,
        chapters: await _client.getReadingListChapters(list.id.value),
      ),
      upsertCallback: (batch) async {
        for (final entry in batch) {
          await _db.readingListsDao.replaceReadingListChapters(
            entry.readingListId,
            entry.chapters,
            serverInstanceId: _serverInstanceId,
            userId: _userId,
          );
        }
      },
    );
  }

  /// Fetch all covers for reading lists missing them.
  Future<void> fetchMissingCovers() async {
    final missingIds = await _db.readingListsDao.getMissingCovers(
      serverInstanceId: _serverInstanceId,
    );

    await chunkedFetch(
      items: missingIds,
      fetchCallback: (id) async {
        final bytes = await _client.getReadingListCover(id);
        if (bytes == null) return null;
        final path = StorageAdapter.coverKey(.readingLists, id);
        await _storage.writeBytes(path, bytes);
        return ReadingListCoversCompanion.insert(
          serverInstanceId: _serverInstanceId,
          readingListId: id,
          path: path,
          lastModified: DateTime.timestamp(),
        );
      },
      upsertCallback: (batch) =>
          _db.readingListsDao.upsertReadingListCoversBatch(
            batch.whereType(),
            serverInstanceId: _serverInstanceId,
          ),
    );
  }
}
