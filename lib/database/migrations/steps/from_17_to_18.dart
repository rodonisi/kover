import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/app_database.steps.dart';

Future<void> migrateFrom17To18(
  AppDatabase db,
  Migrator m,
  Schema18 schema,
) async {
  await db.transaction(() async {
    for (final table in [
      schema.chapters,
      schema.volumes,
      schema.series,
      schema.readingLists,
      schema.collections,
      schema.people,
    ]) {
      await m.alterTable(
        TableMigration(
          table,
        ),
      );
    }
  });
}
