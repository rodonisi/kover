import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/app_database.steps.dart';
import 'package:kover/utils/logging.dart';

/// Adds `ON DELETE CASCADE` to the remaining foreign keys (chapter/volume,
/// progress, bookmark and metadata link rows) and removes rows that already
/// violate a foreign key.
///
/// The local database is a cache of the server state, so dangling rows can be
/// dropped safely: the next sync recreates them from the server.
Future<void> migrateFrom17To18(
  AppDatabase db,
  Migrator m,
  Schema18 schema,
) async {
  // `alterTable` runs the sqlite table rebuild and toggles foreign keys itself,
  // so these calls must not be wrapped in an enclosing transaction.
  await m.alterTable(TableMigration(schema.chapters));
  await m.alterTable(TableMigration(schema.readingProgress));
  await m.alterTable(TableMigration(schema.bookmarks));
  await m.alterTable(TableMigration(schema.seriesPeopleRoles));
  await m.alterTable(TableMigration(schema.seriesGenres));
  await m.alterTable(TableMigration(schema.seriesTags));
  await m.alterTable(TableMigration(schema.chapterPeopleRoles));
  await m.alterTable(TableMigration(schema.chapterGenres));
  await m.alterTable(TableMigration(schema.chapterTags));

  await _deleteForeignKeyViolations(db);
}

/// Deletes all rows reported by `PRAGMA foreign_key_check`.
///
/// Runs in passes because deleting a row can orphan rows that referenced it.
Future<void> _deleteForeignKeyViolations(AppDatabase db) async {
  const maxPasses = 5;
  const chunkSize = 500;

  for (var pass = 0; pass < maxPasses; pass++) {
    final violations = await db.customSelect('PRAGMA foreign_key_check').get();
    if (violations.isEmpty) return;

    final rowIdsByTable = <String, Set<int>>{};
    for (final row in violations) {
      rowIdsByTable
          .putIfAbsent(row.read<String>('table'), () => <int>{})
          .add(row.read<int>('rowid'));
    }

    log.warning(
      'deleting foreign key violations',
      attributes: {
        'pass': pass,
        'rows': {
          for (final entry in rowIdsByTable.entries)
            entry.key: entry.value.length,
        },
      },
    );

    await db.transaction(() async {
      for (final entry in rowIdsByTable.entries) {
        final rowIds = entry.value.toList();
        for (var i = 0; i < rowIds.length; i += chunkSize) {
          final chunk = rowIds.sublist(
            i,
            i + chunkSize > rowIds.length ? rowIds.length : i + chunkSize,
          );
          final placeholders = List.filled(chunk.length, '?').join(',');
          await db.customStatement(
            'DELETE FROM "${entry.key}" WHERE rowid IN ($placeholders)',
            chunk,
          );
        }
      }
    });
  }

  final remaining = await db.customSelect('PRAGMA foreign_key_check').get();
  if (remaining.isNotEmpty) {
    log.warning(
      'foreign key violations remain after cleanup',
      attributes: {'count': remaining.length},
    );
  }
}
