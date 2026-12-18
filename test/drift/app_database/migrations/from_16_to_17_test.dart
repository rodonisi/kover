import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/enums/library_type.dart';
import 'package:kover/models/enums/font_provider.dart';

import '../generated/schema.dart';

import '../generated/schema_v16.dart' as v16;
import '../generated/schema_v17.dart' as v17;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
  });

  group('from 16 to 17', () {
    final sampleBlob = Uint8List.fromList([1, 2, 3, 4]);

    Future<v17.DatabaseAtV17> migrateTo17(InitializedSchema schema) async {
      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(
        db,
        17,
        options: const ValidationOptions(validateDropped: true),
      );
      await db.close();
      return v17.DatabaseAtV17(schema.newConnection());
    }

    Future<v17.RiverpodStorageData?> readStorage(
      v17.DatabaseAtV17 db,
      String key,
    ) => (db.select(
      db.riverpodStorage,
    )..where((row) => row.key.equals(key))).getSingleOrNull();

    Map<String, Object?> parseOneOffs(v17.RiverpodStorageData row) =>
        jsonDecode(row.data) as Map<String, Object?>;

    Future<void> insertDownloadedPage(v16.DatabaseAtV16 oldDb) => oldDb
        .into(oldDb.downloadedPages)
        .insert(
          v16.DownloadedPagesCompanion.insert(
            chapterId: 1,
            page: 0,
            data: sampleBlob,
          ),
        );

    Future<void> seedBlobTables(v16.DatabaseAtV16 oldDb) async {
      await insertDownloadedPage(oldDb);
      await oldDb
          .into(oldDb.fonts)
          .insert(
            v16.FontsCompanion.insert(
              family: 'BookFont',
              url: 'fonts://book.ttf',
              data: sampleBlob,
            ),
          );
      await oldDb
          .into(oldDb.serverFonts)
          .insert(
            v16.ServerFontsCompanion.insert(
              id: const Value(1),
              family: 'ServerFont',
              provider: FontProvider.system.name,
              data: sampleBlob,
            ),
          );
      await oldDb
          .into(oldDb.seriesCovers)
          .insert(
            v16.SeriesCoversCompanion.insert(
              seriesId: const Value(1),
              image: sampleBlob,
            ),
          );
      await oldDb
          .into(oldDb.volumeCovers)
          .insert(
            v16.VolumeCoversCompanion.insert(
              volumeId: const Value(1),
              image: sampleBlob,
            ),
          );
      await oldDb
          .into(oldDb.chapterCovers)
          .insert(
            v16.ChapterCoversCompanion.insert(
              chapterId: const Value(1),
              image: sampleBlob,
            ),
          );
      await oldDb
          .into(oldDb.collectionCovers)
          .insert(
            v16.CollectionCoversCompanion.insert(
              collectionId: const Value(1),
              image: sampleBlob,
            ),
          );
      await oldDb
          .into(oldDb.readingListCovers)
          .insert(
            v16.ReadingListCoversCompanion.insert(
              readingListId: const Value(1),
              image: sampleBlob,
            ),
          );
    }

    Future<void> seedPreservedRows(v16.DatabaseAtV16 oldDb) async {
      await oldDb
          .into(oldDb.libraries)
          .insert(
            v16.LibrariesCompanion.insert(
              id: const Value(1),
              name: 'Test Library',
              type: LibraryType.book.name,
            ),
          );
      await oldDb
          .into(oldDb.riverpodStorage)
          .insert(
            v16.RiverpodStorageCompanion.insert(
              key: 'GeneralSettings',
              data: '{"theme":"dark"}',
            ),
          );
      await oldDb
          .into(oldDb.annotations)
          .insert(
            v16.AnnotationsCompanion.insert(
              seriesId: 1,
              volumeId: 1,
              chapterId: 1,
              libraryId: 1,
              pageNumber: 0,
              ownerUserId: 7,
              xPath: '//body/p[1]',
              endingXPath: '//body/p[1]',
              selectedText: 'Highlighted quote',
              selectedSlotIndex: 2,
              likes: const Value('[1,2]'),
              created: 1700000000,
              lastModified: 1700000000,
            ),
          );
      await oldDb
          .into(oldDb.highlightSlots)
          .insert(
            v16.HighlightSlotsCompanion.insert(
              slotNumber: const Value(2),
              red: const Value(255),
              green: const Value(200),
              blue: const Value(0),
              alpha: const Value(0.4),
            ),
          );
    }

    test('clears all blob tables and drops fonts', () async {
      final schema = await verifier.schemaAt(16);
      final oldDb = v16.DatabaseAtV16(schema.newConnection());
      await seedBlobTables(oldDb);
      await oldDb.close();

      final migratedDb = await migrateTo17(schema);

      for (final table in <TableInfo<Table, Object>>[
        migratedDb.downloadedPages,
        migratedDb.seriesCovers,
        migratedDb.volumeCovers,
        migratedDb.chapterCovers,
        migratedDb.collectionCovers,
        migratedDb.readingListCovers,
        migratedDb.serverFonts,
      ]) {
        expect(
          await migratedDb.select(table).get(),
          isEmpty,
          reason: table.actualTableName,
        );
      }

      await migratedDb.close();
    });

    test(
      'preserves annotations, highlight slots, and unrelated rows',
      () async {
        final schema = await verifier.schemaAt(16);
        final oldDb = v16.DatabaseAtV16(schema.newConnection());
        await seedPreservedRows(oldDb);
        await insertDownloadedPage(oldDb);
        await oldDb.close();

        final migratedDb = await migrateTo17(schema);
        final annotation = await migratedDb
            .select(migratedDb.annotations)
            .getSingle();
        final slot = await migratedDb
            .select(migratedDb.highlightSlots)
            .getSingle();

        expect(
          (await migratedDb.select(migratedDb.libraries).getSingle()).name,
          'Test Library',
        );
        expect(
          (await readStorage(migratedDb, 'GeneralSettings'))?.data,
          '{"theme":"dark"}',
        );
        expect(annotation.selectedText, 'Highlighted quote');
        expect(annotation.likes, '[1,2]');
        expect(slot.red, 255);

        await migratedDb.close();
      },
    );

    test('clears queue and sets popup flag when downloads exist', () async {
      final schema = await verifier.schemaAt(16);
      final oldDb = v16.DatabaseAtV16(schema.newConnection());
      await insertDownloadedPage(oldDb);
      await oldDb
          .into(oldDb.riverpodStorage)
          .insert(
            v16.RiverpodStorageCompanion.insert(
              key: 'DownloadManager',
              data: '{"downloadQueue":[1,2]}',
            ),
          );
      await oldDb.close();

      final migratedDb = await migrateTo17(schema);
      final oneOffs = await readStorage(migratedDb, 'OneOffs');

      expect(await readStorage(migratedDb, 'DownloadManager'), isNull);
      expect(oneOffs, isNotNull);
      expect(parseOneOffs(oneOffs!), {'downloadClearedPopupShown': false});
      expect(oneOffs.expireAt, isNull);
      expect(oneOffs.destroyKey, isNull);

      await migratedDb.close();
    });

    test('merges existing one-offs state and clears expiry', () async {
      final schema = await verifier.schemaAt(16);
      final oldDb = v16.DatabaseAtV16(schema.newConnection());
      await insertDownloadedPage(oldDb);
      await oldDb
          .into(oldDb.riverpodStorage)
          .insert(
            v16.RiverpodStorageCompanion.insert(
              key: 'OneOffs',
              data: jsonEncode({
                'monitoringOptOutPopupShown': true,
                'lastAppVersion': '0.9.0',
                'lastBuildNumber': '42',
              }),
              expireAt: const Value(1700000000),
            ),
          );
      await oldDb.close();

      final migratedDb = await migrateTo17(schema);
      final oneOffs = await readStorage(migratedDb, 'OneOffs');

      expect(oneOffs, isNotNull);
      expect(parseOneOffs(oneOffs!), {
        'monitoringOptOutPopupShown': true,
        'lastAppVersion': '0.9.0',
        'lastBuildNumber': '42',
        'downloadClearedPopupShown': false,
      });
      expect(oneOffs.expireAt, isNull);
      expect(oneOffs.destroyKey, isNull);

      await migratedDb.close();
    });

    test('skips popup flag and clears queue without downloads', () async {
      final schema = await verifier.schemaAt(16);
      final oldDb = v16.DatabaseAtV16(schema.newConnection());
      await oldDb
          .into(oldDb.seriesCovers)
          .insert(
            v16.SeriesCoversCompanion.insert(
              seriesId: const Value(1),
              image: sampleBlob,
            ),
          );
      await oldDb
          .into(oldDb.riverpodStorage)
          .insert(
            v16.RiverpodStorageCompanion.insert(
              key: 'DownloadManager',
              data: '{"downloadQueue":[42]}',
            ),
          );
      await oldDb
          .into(oldDb.riverpodStorage)
          .insert(
            v16.RiverpodStorageCompanion.insert(
              key: 'OneOffs',
              data: jsonEncode({
                'monitoringOptOutPopupShown': true,
                'lastAppVersion': '0.9.0',
              }),
            ),
          );
      await oldDb.close();

      final migratedDb = await migrateTo17(schema);
      final oneOffs = await readStorage(migratedDb, 'OneOffs');

      expect(await readStorage(migratedDb, 'DownloadManager'), isNull);
      expect(oneOffs, isNotNull);
      expect(parseOneOffs(oneOffs!), {
        'monitoringOptOutPopupShown': true,
        'lastAppVersion': '0.9.0',
      });

      await migratedDb.close();
    });

    test('does not create one-offs row without downloads', () async {
      final schema = await verifier.schemaAt(16);
      final oldDb = v16.DatabaseAtV16(schema.newConnection());
      await oldDb.close();

      final migratedDb = await migrateTo17(schema);

      expect(await readStorage(migratedDb, 'OneOffs'), isNull);

      await migratedDb.close();
    });
  });
}
