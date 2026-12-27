import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/app_database.steps.dart';
import 'package:kover/utils/logging.dart';

Future<void> migrateFrom18To19(
  AppDatabase db,
  Migrator m,
  Schema19 schema,
) async {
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

  await db
      .update(db.series)
      .write(
        const SeriesCompanion(lastSynced: Value(null)),
      );
}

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
