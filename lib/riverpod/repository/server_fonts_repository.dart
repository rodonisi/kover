import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/sync/font_sync_operations.dart';
import 'package:kover/utils/chunked_fetch.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'server_fonts_repository.g.dart';

@Riverpod(keepAlive: true)
ServerFontsRepository serverFontsRepository(Ref ref) {
  final db = ref.watch(databaseProvider);
  final storage = ref.watch(storageAdapterProvider);
  final restClient = ref.watch(restClientProvider);
  final serverInstanceId = ref.watch(activeServerInstanceIdProvider);
  if (serverInstanceId == null) throw NoCredentialsException();
  final client = FontSyncOperations(
    client: restClient,
    serverInstanceId: serverInstanceId,
  );

  return ServerFontsRepository(
    db: db,
    storage: storage,
    client: client,
    serverInstanceId: serverInstanceId,
  );
}

class const ServerFontsRepository({
  required final AppDatabase _db,
  required final StorageAdapter _storage,
  required final FontSyncOperations _client,
  required final int _serverInstanceId,
}) {
  /// Watch all synced server fonts.
  Stream<List<String>> watchServerFontFamilies() {
    return _db.serverFontsDao.watchAllFamilies(
      serverInstanceId: _serverInstanceId,
    );
  }

  /// Get all font faces with the given [family].
  Future<List<Uint8List>> getBytesByFamily(
    String family, {
    bool allowFetch = true,
  }) async {
    final rows = await _db.serverFontsDao.getByFamily(
      family,
      serverInstanceId: _serverInstanceId,
    );
    final result = <Uint8List>[];
    for (final row in rows) {
      final local = await _storage.readBytes(row.path);
      if (local != null && local.isNotEmpty) {
        result.add(local);
        continue;
      }
      if (!allowFetch) continue;

      final fetched = await _client.getServerFontBytes(row.id);
      if (fetched == null) {
        throw StateError('Missing server font bytes for id ${row.id}');
      }

      await _storage.writeBytes(row.path, fetched.bytes);
      result.add(fetched.bytes);
    }
    return result;
  }

  /// Fetch server fonts metadata and bytes from the server and store them in
  /// the database
  Future<void> refreshServerFonts() async {
    final fontCompanions = await _client.getServerFonts();
    final downloadedFontsIds = (await _db.serverFontsDao.getAllIds(
      serverInstanceId: _serverInstanceId,
    )).toSet();

    final delta = <ServerFontsCompanion>[
      for (final font in fontCompanions)
        if (!downloadedFontsIds.contains(font.id.value) ||
            !await _storage.exists(StorageAdapter.serverFontKey(font.id.value)))
          font,
    ];

    final removeDelta = downloadedFontsIds
        .where((id) => !fontCompanions.any((font) => font.id.value == id))
        .toList();

    await chunkedFetch(
      items: delta,
      fetchCallback: (item) async {
        final id = item.id.value;
        final res = await _client.getServerFontBytes(id);
        if (res == null) return null;

        final path = StorageAdapter.serverFontKey(id);
        await _storage.writeBytes(path, res.bytes);
        return item.copyWith(path: Value(path));
      },
      upsertCallback: (batch) async {
        final insert = batch.whereType<ServerFontsCompanion>();
        await _db.serverFontsDao.upsert(
          insert,
          serverInstanceId: _serverInstanceId,
        );
      },
    );

    await _db.serverFontsDao.deleteByIds(
      removeDelta,
      serverInstanceId: _serverInstanceId,
    );
    for (final id in removeDelta) {
      await _storage.delete(StorageAdapter.serverFontKey(id));
    }
  }
}
