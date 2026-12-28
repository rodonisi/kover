import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/app_database.steps.dart';
import 'package:kover/utils/constants/data_constants.dart';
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

  await _backfillMissingVolumes(db);
  await _deleteForeignKeyViolations(db);

  await db
      .update(db.series)
      .write(
        const SeriesCompanion(lastSynced: Value(null)),
      );
}

Future<void> _backfillMissingVolumes(AppDatabase db) async {
  final rows = await (db.select(db.chapters).join([
    innerJoin(db.series, db.series.id.equalsExp(db.chapters.seriesId)),
    leftOuterJoin(db.volumes, db.volumes.id.equalsExp(db.chapters.volumeId)),
  ])..where(db.volumes.id.isNull())).get();

  final chaptersByVolume = <int, List<Chapter>>{};
  for (final row in rows) {
    final chapter = row.readTable(db.chapters);
    chaptersByVolume.putIfAbsent(chapter.volumeId, () => []).add(chapter);
  }

  final placeholders = chaptersByVolume.entries.map((entry) {
    final chapters = entry.value;
    final isSpecial = chapters.any((c) => c.isSpecial);
    final isSingleVolumeBook = chapters.every(
      (c) => c.minNumber <= DataConstants.singleVolumeChapterMinNumber,
    );
    final number = switch ((isSpecial, isSingleVolumeBook)) {
      (true, _) => DataConstants.specialVolumeNumber,
      (false, true) => 0.0,
      _ => DataConstants.singleVolumeChapterMinNumber,
    };

    return VolumesCompanion.insert(
      id: Value(entry.key),
      seriesId: chapters.first.seriesId,
      minNumber: number,
      maxNumber: number,
      pages: chapters.fold(0, (sum, c) => sum + c.pages),
      wordCount: Value(chapters.fold(0, (sum, c) => sum + c.wordCount)),
      created: chapters
          .map((c) => c.created)
          .reduce((a, b) => a.isBefore(b) ? a : b),
      lastModified: chapters
          .map((c) => c.lastModified)
          .reduce((a, b) => a.isAfter(b) ? a : b),
    );
  }).toList();

  if (placeholders.isEmpty) return;

  await db.batch((batch) {
    batch.insertAll(db.volumes, placeholders);
  });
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
