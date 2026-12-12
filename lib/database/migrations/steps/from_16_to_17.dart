import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/app_database.steps.dart';
import 'package:kover/utils/logging.dart';

const _downloadManagerKey = 'DownloadManager';
const _oneOffsKey = 'OneOffs';

Future<void> migrateFrom16To17(
  AppDatabase db,
  Migrator m,
  Schema17 schema,
) async {
  await db.transaction(() async {
    final hasDownloadedPages =
        (await db.customSelect('SELECT 1 FROM downloaded_pages LIMIT 1').get())
            .isNotEmpty;

    for (final table in [
      schema.downloadedPages,
      schema.seriesCovers,
      schema.volumeCovers,
      schema.chapterCovers,
      schema.collectionCovers,
      schema.readingListCovers,
      schema.serverFonts,
    ]) {
      await m.drop(table);
      await m.createTable(table);
    }

    await m.deleteTable('fonts');

    await db.customStatement(
      'DELETE FROM riverpod_storage WHERE key = ?',
      [_downloadManagerKey],
    );

    if (hasDownloadedPages) {
      await _markDownloadsClearedPopup(db);
    }
  });

  // VACUUM can fail on full disks; schema changes are already committed.
  try {
    await db.vacuum();
  } catch (e) {
    log.warning(
      'failed to vacuum database after v17 migration',
      attributes: {'error': e},
    );
  }
}

Future<void> _markDownloadsClearedPopup(AppDatabase db) async {
  final existing = await db
      .customSelect(
        'SELECT data FROM riverpod_storage WHERE key = ?',
        variables: [Variable.withString(_oneOffsKey)],
      )
      .getSingleOrNull();

  final rawData = existing?.readNullable<String>('data');
  Map<String, Object?> existingData = const {};
  if (rawData != null) {
    try {
      final decoded = jsonDecode(rawData);
      if (decoded is Map<String, Object?>) existingData = decoded;
    } on FormatException catch (e) {
      log.warning(
        'failed to decode existing one-offs state during v17 migration',
        attributes: {'error': e},
      );
    }
  }

  final merged = <String, Object?>{
    ...existingData,
    'downloadClearedPopupShown': false,
  };

  await db.customStatement(
    'INSERT INTO riverpod_storage (key, data, expire_at, destroy_key) '
    'VALUES (?, ?, NULL, NULL) '
    'ON CONFLICT(key) DO UPDATE SET '
    'data = excluded.data, '
    'expire_at = NULL, '
    'destroy_key = NULL',
    [_oneOffsKey, jsonEncode(merged)],
  );
}
