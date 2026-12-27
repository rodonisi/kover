import 'package:kover/database/app_database.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/encoded_bytes.dart';
import 'package:kover/models/enums/order_by_option.dart';
import 'package:kover/models/enums/sort_direction.dart';
import 'package:kover/models/image_model.dart';
import 'package:kover/models/volume_model.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/sync/volume_sync_operations.dart';
import 'package:kover/utils/chunked_fetch.dart';
import 'package:kover/utils/logging.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:rxdart/rxdart.dart';

part 'volumes_repository.g.dart';

@Riverpod(keepAlive: true)
VolumesRepository volumesRepository(Ref ref) {
  final db = ref.watch(databaseProvider);
  final storage = ref.watch(storageAdapterProvider);
  final restClient = ref.watch(restClientProvider);
  final serverInstanceId = ref.watch(activeServerInstanceIdProvider);
  final userId = ref.watch(activeLocalUserIdProvider);
  if (serverInstanceId == null || userId == null) {
    throw NoCredentialsException();
  }
  final client = VolumeSyncOperations(client: restClient);
  return VolumesRepository(
    db: db,
    storage: storage,
    client: client,
    serverInstanceId: serverInstanceId,
    userId: userId,
  );
}

class const VolumesRepository({
  required final AppDatabase _db,
  required final StorageAdapter _storage,
  required final VolumeSyncOperations _client,
  required final int _serverInstanceId,
  required final int _userId,
}) {
  /// Watch volume [volumeId]
  Stream<VolumeDetailsModel> watchVolume(int volumeId) {
    return _db.volumesDao
        .volume(
          volumeId,
          serverInstanceId: _serverInstanceId,
          userId: _userId,
        )
        .watchSingleOrNull()
        .whereNotNull()
        .map(VolumeDetailsModel.fromDatabaseModel);
  }

  /// Search volumes by [query]. Optionally filter by [seriesId]
  Future<List<VolumeModel>> searchVolumes(
    String query, {
    int? seriesId,
  }) async {
    if (query.isEmpty) return [];

    final results = await _db.volumesDao.searchVolumes(
      query,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
      seriesId: seriesId,
    );

    return results.map(VolumeModel.fromDatabaseModel).toList();
  }

  /// Watch total number of pages read for volume [volumeId]
  Stream<int> watchPagesRead({required int volumeId}) {
    return _db.volumesDao
        .watchPagesRead(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          volumeId: volumeId,
        )
        .map((n) => n ?? 0);
  }

  /// Watch volumes for series [seriesId], optionally filtering by [query]
  /// and excluding fully read volumes when [hideRead] is true.
  ///
  /// Returned models carry an empty chapter list — list views never need
  /// chapters, and cards re-fetch their own data.
  Stream<List<VolumeModel>> watchVolumes({
    required int seriesId,
    bool hideRead = false,
    bool downloadedOnly = false,
    String query = '',
    OrderedSortOption orderBy = .sortOrder,
    SortDirection direction = .ascending,
  }) {
    return _db.volumesDao
        .watchVolumes(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          seriesId: seriesId,
          hideRead: hideRead,
          downloadedOnly: downloadedOnly,
          query: query,
          orderBy: orderBy,
          direction: direction,
        )
        .watch()
        .map(
          (volumes) => volumes.map(VolumeModel.fromDatabaseModel).toList(),
        );
  }

  /// Watch cover for volume [volumeId]
  Stream<ImageModel?> watchVolumeCover(int volumeId) {
    return _db.volumesDao
        .volumeCover(
          serverInstanceId: _serverInstanceId,
          volumeId: volumeId,
        )
        .watchSingleOrNull()
        .distinct()
        .asyncMap((
          cover,
        ) async {
          if (cover != null) {
            final bytes = await _storage.readBytes(cover.path);
            if (bytes != null && bytes.isNotEmpty) {
              return ImageModel(data: EncodedBytes(bytes));
            }
          }
          try {
            final remoteCover = await _client.getVolumeCover(volumeId);
            if (remoteCover != null) {
              return ImageModel(data: EncodedBytes(remoteCover));
            }
          } catch (e, stacktrace) {
            log.error(
              'failed to fetch cover for volume',
              error: e,
              stacktrace: stacktrace,
              attributes: {'volume_id': volumeId},
            );
          }

          return null;
        });
  }

  Future<List<int>> getChapterIds({required int volumeId}) async {
    final volume = await _db.volumesDao
        .volume(
          volumeId,
          serverInstanceId: _serverInstanceId,
          userId: _userId,
        )
        .getSingleOrNull();

    return volume?.chapters.map((c) => c.id).toList() ?? [];
  }

  /// Watch the ids of all chapters belonging to volume [volumeId].
  Stream<List<int>> watchChapterIds({required int volumeId}) {
    return _db.volumesDao
        .volume(
          volumeId,
          serverInstanceId: _serverInstanceId,
          userId: _userId,
        )
        .watchSingleOrNull()
        .map((volume) => volume?.chapters.map((c) => c.id).toList() ?? []);
  }

  /// Fetch the ids of all chapters belonging to volume [volumeId] from the
  /// server, without relying on locally synced metadata.
  Future<List<int>> fetchChapterIds({required int volumeId}) async {
    final volume = await _client.getVolume(volumeId);

    return volume?.chapters?.map((c) => c.id).whereType<int>().toList() ?? [];
  }

  /// Fetch missing covers for all volumes
  Future<void> fetchMissingCovers() async {
    final missing = await _db.volumesDao.getMissingCovers(
      serverInstanceId: _serverInstanceId,
    );
    await chunkedFetch(
      items: missing,
      fetchCallback: (id) async {
        final bytes = await _client.getVolumeCover(id);
        if (bytes == null) return null;
        final path = StorageAdapter.coverKey(.volumes, id);
        await _storage.writeBytes(path, bytes);
        return VolumeCoversCompanion.insert(
          serverInstanceId: _serverInstanceId,
          volumeId: id,
          path: path,
          lastModified: DateTime.timestamp(),
        );
      },
      upsertCallback: (batch) => _db.volumesDao.upsertVolumeCoversBatch(
        batch.whereType(),
        serverInstanceId: _serverInstanceId,
      ),
    );
  }
}
