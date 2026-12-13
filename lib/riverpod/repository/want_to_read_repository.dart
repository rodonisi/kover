import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/enums/order_by_option.dart';
import 'package:kover/models/enums/sort_direction.dart';
import 'package:kover/models/series_model.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/sync/want_to_read_sync_operations.dart';
import 'package:kover/utils/logging.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'want_to_read_repository.g.dart';

@Riverpod(keepAlive: true)
WantToReadRepository wantToReadRepository(Ref ref) {
  final db = ref.watch(databaseProvider);
  final restClient = ref.watch(restClientProvider);
  final client = WantToReadSyncOperations(client: restClient);
  return WantToReadRepository(db, client);
}

class WantToReadRepository {
  final AppDatabase _db;
  final WantToReadSyncOperations _client;

  WantToReadRepository(this._db, this._client);

  /// Watch whether [seriesId] is in want-to-read
  Stream<bool> watchWantToRead(int seriesId) {
    return _db.seriesDao.watchWantToRead(seriesId);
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
        seriesId: Value(seriesId),
        isWantToRead: const Value(true),
        dirty: const Value(true),
      ),
    );

    try {
      await _client.add([seriesId]);
      await _db.seriesDao.clearDirtyWantToRead([seriesId]);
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
    final existing = await _db.seriesDao.getWantToRead(seriesId);
    if (existing == null || !existing.isWantToRead) return;

    await _db.seriesDao.removeWantToRead(seriesId: seriesId);

    try {
      await _client.remove([seriesId]);
      await _db.seriesDao.deleteWantToRead([seriesId]);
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
    final dirty = await _db.seriesDao.getDirtyWantToRead();

    for (final entry in dirty) {
      try {
        if (entry.isWantToRead) {
          await _client.add([entry.seriesId]);
          await _db.seriesDao.clearDirtyWantToRead([entry.seriesId]);
        } else {
          await _client.remove([entry.seriesId]);
          await _db.seriesDao.deleteWantToRead([entry.seriesId]);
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
    await _db.seriesDao.reconcileWantToReadFromSeriesBatch(series);
  }
}
