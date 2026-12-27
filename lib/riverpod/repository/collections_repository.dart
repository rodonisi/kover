import 'package:kover/database/app_database.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/collection_model.dart';
import 'package:kover/models/encoded_bytes.dart';
import 'package:kover/models/enums/order_by_option.dart';
import 'package:kover/models/enums/sort_direction.dart';
import 'package:kover/models/image_model.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/sync/collection_sync_operations.dart';
import 'package:kover/utils/chunked_fetch.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'collections_repository.g.dart';

@Riverpod(keepAlive: true)
CollectionsRepository collectionsRepository(Ref ref) {
  final db = ref.watch(databaseProvider);
  final storage = ref.watch(storageAdapterProvider);
  final restClient = ref.watch(restClientProvider);
  final serverInstanceId = ref.watch(activeServerInstanceIdProvider);
  final userId = ref.watch(activeLocalUserIdProvider);
  if (serverInstanceId == null || userId == null) {
    throw NoCredentialsException();
  }
  final client = CollectionSyncOperations(
    client: restClient,
    serverInstanceId: serverInstanceId,
  );

  return CollectionsRepository(
    db: db,
    storage: storage,
    client: client,
    serverInstanceId: serverInstanceId,
    userId: userId,
  );
}

class const CollectionsRepository({
  required final AppDatabase _db,
  required final StorageAdapter _storage,
  required final CollectionSyncOperations _client,
  required final int _serverInstanceId,
  required final int _userId,
}) {
  /// Watch all collections, optionally filtered by [query] and ordered by
  /// [orderBy] in [direction].
  Stream<List<CollectionModel>> watchCollections({
    String query = '',
    UnorderedSortOption orderBy = .name,
    SortDirection direction = .ascending,
  }) {
    return _db.collectionsDao
        .allCollections(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          query: query,
          orderBy: orderBy,
          direction: direction,
        )
        .watch()
        .map(
          (collections) =>
              collections.map(CollectionModel.fromDatabaseModel).toList(),
        );
  }

  /// Watch collection by [collectionId].
  Stream<CollectionModel> watchCollection(int collectionId) {
    return _db.collectionsDao
        .collection(
          collectionId,
          serverInstanceId: _serverInstanceId,
          userId: _userId,
        )
        .watchSingle()
        .map(CollectionModel.fromDatabaseModel);
  }

  /// Watch collection cover by [collectionId]. Falls back to remote if not in database.
  Stream<ImageModel?> watchCollectionCover(int collectionId) {
    return _db.collectionsDao
        .collectionCover(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          collectionId: collectionId,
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
            final remoteCover = await _client.getCollectionCover(collectionId);
            if (remoteCover != null) {
              return ImageModel(data: EncodedBytes(remoteCover));
            }
          } catch (_) {
            return null;
          }

          return null;
        });
  }

  /// Refresh all collections.
  Future<void> refreshCollections() async {
    final collections = await _client.getCollections();

    await _db.collectionsDao.upsertCollectionsBatch(
      collections,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );

    await chunkedFetch<
      CollectionsCompanion,
      ({int collectionId, Iterable<CollectionSeriesCompanion> series})
    >(
      items: collections,
      fetchCallback: (collection) async => (
        collectionId: collection.id.value,
        series: await _client.getCollectionSeries(collection.id.value),
      ),
      upsertCallback: (batch) async {
        for (final entry in batch) {
          await _db.collectionsDao.replaceCollectionSeries(
            entry.collectionId,
            entry.series,
            serverInstanceId: _serverInstanceId,
            userId: _userId,
          );
        }
      },
    );
  }

  /// Fetch all covers for collections missing them.
  Future<void> fetchMissingCovers() async {
    final missingIds = await _db.collectionsDao.getMissingCovers(
      serverInstanceId: _serverInstanceId,
    );

    await chunkedFetch(
      items: missingIds,
      fetchCallback: (id) async {
        final bytes = await _client.getCollectionCover(id);
        if (bytes == null) return null;
        final path = StorageAdapter.coverKey(.collections, id);
        await _storage.writeBytes(path, bytes);
        return CollectionCoversCompanion.insert(
          serverInstanceId: _serverInstanceId,
          collectionId: id,
          path: path,
          lastModified: DateTime.timestamp(),
        );
      },
      upsertCallback: (batch) => _db.collectionsDao.upsertCollectionCoversBatch(
        batch.whereType(),
        serverInstanceId: _serverInstanceId,
      ),
    );
  }
}
