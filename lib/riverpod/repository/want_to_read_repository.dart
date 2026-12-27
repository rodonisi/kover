import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/enums/order_by_option.dart';
import 'package:kover/models/enums/sort_direction.dart';
import 'package:kover/models/series_model.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/sync/want_to_read_sync_operations.dart';
import 'package:kover/utils/logging.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'want_to_read_repository.g.dart';

@Riverpod(keepAlive: true)
WantToReadRepository wantToReadRepository(Ref ref) {
  final db = ref.watch(databaseProvider);
  final restClient = ref.watch(restClientProvider);
  final serverInstanceId = ref.watch(activeServerInstanceIdProvider);
  final userId = ref.watch(activeLocalUserIdProvider);
  if (serverInstanceId == null || userId == null) {
    throw NoCredentialsException();
  }
  final client = WantToReadSyncOperations(
    client: restClient,
    serverInstanceId: serverInstanceId,
  );
  return WantToReadRepository(
    db,
    client,
    serverInstanceId: serverInstanceId,
    userId: userId,
  );
}

class WantToReadRepository(
  final AppDatabase _db,
  final WantToReadSyncOperations _client, {
  required final int _serverInstanceId,
  required final int _userId,
}) {
  /// Watch whether [seriesId] is in want-to-read
  Stream<bool> watchWantToRead(int seriesId) {
    return _db.seriesDao.watchWantToRead(
      seriesId,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );
  }

  /// Watch all series in want-to-read, optionally filtered by [query], ordered
  /// by [orderBy] in [direction], and excluding fully read series when
  /// [hideRead] is true.
  Stream<List<SeriesModel>> watchWantToReadList({
    String query = '',
    UnorderedSortOption orderBy = .name,
    SortDirection direction = .ascending,
    bool hideRead = false,
    bool downloadedOnly = false,
  }) {
    return _db.seriesDao
        .watchWantToReadList(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          query: query,
          orderBy: orderBy,
          direction: direction,
          hideRead: hideRead,
          downloadedOnly: downloadedOnly,
        )
        .map((list) => list.map(SeriesModel.fromDatabaseModel).toList());
  }

  /// Add [seriesId] to want-to-read. The row is marked dirty and a request is
  /// sent to the server. If the request fails, the row stays dirty.
  Future<void> add(int seriesId) async {
    await _db.seriesDao.upsertWantToRead(
      WantToReadCompanion(
        serverInstanceId: Value(_serverInstanceId),
        userId: Value(_userId),
        seriesId: Value(seriesId),
        isWantToRead: const Value(true),
        dirty: const Value(true),
      ),
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );

    try {
      await _client.add([seriesId]);
      await _db.seriesDao.clearDirtyWantToRead(
        [seriesId],
        serverInstanceId: _serverInstanceId,
        userId: _userId,
      );
    } catch (e) {
      log.info(
        'could not add want-to-read',
        attributes: {'series_id': seriesId, 'error': e},
      );
    }
  }

  /// Remove [seriesId] from want-to-read. The row is marked dirty and a request
  /// is sent to the server. If the request fails, the row stays dirty.
  Future<void> remove(int seriesId) async {
    final existing = await _db.seriesDao.getWantToRead(
      seriesId,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );
    if (existing == null || !existing.isWantToRead) return;

    await _db.seriesDao.removeWantToRead(
      seriesId: seriesId,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );

    try {
      await _client.remove([seriesId]);
      await _db.seriesDao.deleteWantToRead(
        [seriesId],
        serverInstanceId: _serverInstanceId,
        userId: _userId,
      );
    } catch (e) {
      log.info(
        'could not remove want-to-read',
        attributes: {'series_id': seriesId, 'error': e},
      );
    }
  }

  /// Push dirty want-to-read changes to the server. Successful rows are
  /// cleared or deleted; failures stay dirty.
  Future<void> mergeWantToRead() async {
    final dirty = await _db.seriesDao.getDirtyWantToRead(
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );

    for (final entry in dirty) {
      try {
        if (entry.isWantToRead) {
          await _client.add([entry.seriesId]);
          await _db.seriesDao.clearDirtyWantToRead(
            [entry.seriesId],
            serverInstanceId: _serverInstanceId,
            userId: _userId,
          );
        } else {
          await _client.remove([entry.seriesId]);
          await _db.seriesDao.deleteWantToRead(
            [entry.seriesId],
            serverInstanceId: _serverInstanceId,
            userId: _userId,
          );
        }
      } catch (e, stacktrace) {
        log.error(
          'could not merge want-to-read',
          error: e,
          stacktrace: stacktrace,
        );
      }
    }
  }

  /// Fetch the server want-to-read list and reconcile it locally without
  /// overwriting dirty rows.
  Future<void> refreshWantToRead() async {
    final series = await _client.getWantToReadList();
    await _db.seriesDao.reconcileWantToReadFromSeriesBatch(
      series,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );
  }
}
