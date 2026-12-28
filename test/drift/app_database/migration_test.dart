// dart format width=80
// ignore_for_file: unused_local_variable, unused_import
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:kover/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/database/tables/series_metadata.dart';
import 'package:kover/models/enums/font_provider.dart';
import 'package:kover/models/enums/format.dart';
import 'package:kover/models/enums/library_type.dart';
import 'package:kover/models/enums/publication_status.dart';
import 'package:kover/utils/constants/data_constants.dart';

import 'generated/schema.dart';

import 'generated/schema_v1.dart' as v1;
import 'generated/schema_v2.dart' as v2;
import 'generated/schema_v3.dart' as v3;
import 'generated/schema_v4.dart' as v4;
import 'generated/schema_v5.dart' as v5;
import 'generated/schema_v6.dart' as v6;
import 'generated/schema_v7.dart' as v7;
import 'generated/schema_v8.dart' as v8;
import 'generated/schema_v9.dart' as v9;
import 'generated/schema_v10.dart' as v10;
import 'generated/schema_v11.dart' as v11;
import 'generated/schema_v12.dart' as v12;
import 'generated/schema_v13.dart' as v13;
import 'generated/schema_v14.dart' as v14;
import 'generated/schema_v15.dart' as v15;
import 'generated/schema_v16.dart' as v16;
import 'generated/schema_v17.dart' as v17;
import 'generated/schema_v18.dart' as v18;
import 'generated/schema_v19.dart' as v19;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
  });

  group('simple database migrations', () {
    // These simple tests verify all possible schema updates with a simple (no
    // data) migration. This is a quick way to ensure that written database
    // migrations properly alter the schema.
    const versions = GeneratedHelper.versions;
    for (final (i, fromVersion) in versions.indexed) {
      group('from $fromVersion', () {
        for (final toVersion in versions.skip(i + 1)) {
          test('to $toVersion', () async {
            final schema = await verifier.schemaAt(fromVersion);
            final db = AppDatabase(schema.newConnection());
            await verifier.migrateAndValidate(db, toVersion);
            await db.close();
          });
        }
      });
    }
  });

  group('from 3 to 4 ', () {
    test('does not corrupt existing data', () async {
      final schema = await verifier.schemaAt(3);
      final oldDb = v3.DatabaseAtV3(schema.newConnection());
      await oldDb
          .into(oldDb.libraries)
          .insert(
            v3.LibrariesCompanion.insert(
              id: const Value(1),
              name: 'Test Library',
              type: 'book',
            ),
          );
      await oldDb.close();

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 4);
      await db.close();

      final migratedDb = v4.DatabaseAtV4(schema.newConnection());
      final libraries = await migratedDb
          .select(migratedDb.libraries)
          .getSingle();
      expect(libraries.id, 1);
      expect(libraries.name, 'Test Library');
      expect(libraries.type, LibraryType.book.name);
      expect(libraries.includeInDashboard, 1);
      expect(libraries.includeInRecommended, 1);
      expect(libraries.includeInSearch, 1);
      expect(libraries.defaultLanguage, null);
      expect(libraries.lastScanned, null);

      await migratedDb.close();
    });
  });

  group('from 6 to 7', () {
    test('does not corrupt existing chapters', () async {
      final schema = await verifier.schemaAt(6);
      final oldDb = v6.DatabaseAtV6(schema.newConnection());
      await oldDb
          .into(oldDb.chapters)
          .insert(
            v6.ChaptersCompanion.insert(
              id: const Value(1),
              volumeId: 1,
              seriesId: 1,
              title: const Value('Test Chapter'),
              minNumber: 1.0,
              maxNumber: 1.0,
              pages: 42,
              wordCount: 42,
              sortOrder: 1.0,
              format: 'epub',
              releaseDate: DateTime.now().millisecondsSinceEpoch,
              created: DateTime.now().millisecondsSinceEpoch,
              lastModified: DateTime.now().millisecondsSinceEpoch,
            ),
          );
      await oldDb.close();

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 7);
      await db.close();

      final migratedDb = v7.DatabaseAtV7(schema.newConnection());
      final chapters = await migratedDb.select(migratedDb.chapters).get();
      expect(chapters, hasLength(1));
      expect(chapters.first.id, 1);
      expect(chapters.first.volumeId, 1);
      expect(chapters.first.seriesId, 1);
      expect(chapters.first.title, 'Test Chapter');
      expect(chapters.first.minNumber, 1.0);
      expect(chapters.first.maxNumber, 1.0);
      expect(chapters.first.pages, 42);
      expect(chapters.first.wordCount, 42);
      expect(chapters.first.sortOrder, 1.0);
      expect(chapters.first.format, Format.epub.name);
      expect(chapters.first.remoteLastRead, null);

      await migratedDb.close();
    });

    test('does not corrupt existing series', () async {
      final schema = await verifier.schemaAt(6);
      final oldDb = v6.DatabaseAtV6(schema.newConnection());
      await oldDb
          .into(oldDb.series)
          .insert(
            v6.SeriesCompanion.insert(
              id: const Value(1),
              libraryId: 1,
              name: 'Test Series',
              format: 'epub',
              created: DateTime.now().millisecondsSinceEpoch,
            ),
          );
      await oldDb.close();

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 7);
      await db.close();

      final migratedDb = v7.DatabaseAtV7(schema.newConnection());
      final series = await migratedDb.select(migratedDb.series).get();
      expect(series, hasLength(1));
      expect(series.first.id, 1);
      expect(series.first.libraryId, 1);
      expect(series.first.name, 'Test Series');
      expect(series.first.format, Format.epub.name);
      expect(series.first.remoteLastRead, null);

      await migratedDb.close();
    });
  });

  group('from 8 to 9', () {
    test('does not corrupt existing series metadata', () async {
      final schema = await verifier.schemaAt(8);
      final oldDb = v8.DatabaseAtV8(schema.newConnection());
      await oldDb
          .into(oldDb.seriesMetadata)
          .insert(
            v8.SeriesMetadataCompanion.insert(
              seriesId: 1,
              releaseYear: 2020,
              language: 'en',
              ageRating: const Value(5),
            ),
          );
      await oldDb.close();

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 9);
      await db.close();

      final migratedDb = v9.DatabaseAtV9(schema.newConnection());
      final seriesMetadata = await migratedDb
          .select(migratedDb.seriesMetadata)
          .get();
      expect(seriesMetadata, hasLength(1));
      expect(seriesMetadata.first.seriesId, 1);
      expect(seriesMetadata.first.releaseYear, 2020);
      expect(seriesMetadata.first.language, 'en');
      expect(seriesMetadata.first.maxCount, 0);
      expect(seriesMetadata.first.totalCount, 0);
      expect(
        seriesMetadata.first.publicationStatus,
        PublicationStatus.unknown.name,
      );
      expect(seriesMetadata.first.webLinks, null);
      expect(seriesMetadata.first.ageRating, 5);

      await migratedDb.close();
    });

    test('does not corrupt existing people', () async {
      final schema = await verifier.schemaAt(8);
      final oldDb = v8.DatabaseAtV8(schema.newConnection());
      await oldDb
          .into(oldDb.people)
          .insert(
            v8.PeopleCompanion.insert(
              id: const Value(1),
              name: 'Test Person',
            ),
          );
      await oldDb.close();

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 9);
      await db.close();

      final migratedDb = v9.DatabaseAtV9(schema.newConnection());
      final people = await migratedDb.select(migratedDb.people).get();
      expect(people, hasLength(1));
      expect(people.first.id, 1);
      expect(people.first.name, 'Test Person');
      expect(people.first.primaryColor, null);
      expect(people.first.secondaryColor, null);
      expect(people.first.description, null);
      expect(people.first.aliases, null);

      await migratedDb.close();
    });

    test('does not corrupt existing chapters', () async {
      final schema = await verifier.schemaAt(8);
      final oldDb = v8.DatabaseAtV8(schema.newConnection());
      await oldDb
          .into(oldDb.chapters)
          .insert(
            v8.ChaptersCompanion.insert(
              id: const Value(1),
              volumeId: 1,
              seriesId: 1,
              title: const Value('Test Chapter'),
              minNumber: 1.0,
              maxNumber: 1.0,
              pages: 42,
              wordCount: 42,
              sortOrder: 1.0,
              format: 'epub',
              releaseDate: DateTime.now().millisecondsSinceEpoch,
              created: DateTime.now().millisecondsSinceEpoch,
              lastModified: DateTime.now().millisecondsSinceEpoch,
            ),
          );
      await oldDb
          .into(oldDb.chapters)
          .insert(
            v8.ChaptersCompanion.insert(
              id: const Value(2),
              volumeId: 1,
              seriesId: 1,
              title: const Value('Test Chapter 2'),
              minNumber: 2.0,
              maxNumber: 2.0,
              pages: 42,
              wordCount: 42,
              sortOrder: 2.0,
              format: 'epub',
              ageRating: const Value(8),
              releaseDate: DateTime.now().millisecondsSinceEpoch,
              created: DateTime.now().millisecondsSinceEpoch,
              lastModified: DateTime.now().millisecondsSinceEpoch,
            ),
          );
      await oldDb.close();

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 9);
      await db.close();

      final migratedDb = v9.DatabaseAtV9(schema.newConnection());
      final chapters = await migratedDb.select(migratedDb.chapters).get();
      expect(chapters, hasLength(2));
      expect(chapters.first.id, 1);
      expect(chapters.first.volumeId, 1);
      expect(chapters.first.seriesId, 1);
      expect(chapters.first.title, 'Test Chapter');
      expect(chapters.first.minNumber, 1.0);
      expect(chapters.first.maxNumber, 1.0);
      expect(chapters.first.pages, 42);
      expect(chapters.first.wordCount, 42);
      expect(chapters.first.sortOrder, 1.0);
      expect(chapters.first.format, Format.epub.name);
      expect(chapters.first.ageRating, 0);
      expect(
        chapters.first.publicationStatus,
        PublicationStatus.unknown.name,
      );
      expect(chapters.first.webLinks, null);
      expect(chapters.last.id, 2);
      expect(chapters.last.ageRating, 8);

      await migratedDb.close();
    });

    test('resets series last synced', () async {
      final schema = await verifier.schemaAt(8);
      final oldDb = v8.DatabaseAtV8(schema.newConnection());
      await oldDb
          .into(oldDb.series)
          .insert(
            v8.SeriesCompanion.insert(
              id: const Value(1),
              libraryId: 1,
              name: 'Test Series',
              format: 'epub',
              created: DateTime.now().millisecondsSinceEpoch,
              lastSynced: Value(DateTime.now().millisecondsSinceEpoch),
            ),
          );
      await oldDb.close();

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 9);
      await db.close();

      final migratedDb = v9.DatabaseAtV9(schema.newConnection());
      final series = await migratedDb.select(migratedDb.series).get();
      expect(series, hasLength(1));
      expect(series.first.id, 1);
      expect(series.first.lastSynced, null);

      await migratedDb.close();
    });

    test('clears series people roles', () async {
      final schema = await verifier.schemaAt(8);
      final oldDb = v8.DatabaseAtV8(schema.newConnection());
      await oldDb
          .into(oldDb.seriesPeopleRoles)
          .insert(
            v8.SeriesPeopleRolesCompanion.insert(
              seriesMetadataId: 1,
              personId: 1,
              role: 'writer',
            ),
          );
      await oldDb.close();

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 9);
      await db.close();

      final migratedDb = v9.DatabaseAtV9(schema.newConnection());
      final roles = await migratedDb.select(migratedDb.seriesPeopleRoles).get();
      expect(roles, hasLength(0));

      await migratedDb.close();
    });
  });

  group('from 12 to 13', () {
    test('does not corrupt existing chapters', () async {
      final schema = await verifier.schemaAt(12);
      final oldDb = v12.DatabaseAtV12(schema.newConnection());
      await oldDb
          .into(oldDb.chapters)
          .insert(
            v12.ChaptersCompanion.insert(
              id: const Value(1),
              volumeId: 1,
              seriesId: 1,
              format: Format.epub.name,
              minNumber: 0,
              maxNumber: 0,
              sortOrder: 0,
              pages: 0,
              wordCount: 0,
              ageRating: 0,
              releaseDate: DateTime.now().millisecondsSinceEpoch,
              publicationStatus: PublicationStatus.unknown.name,
              created: DateTime.now().millisecondsSinceEpoch,
              lastModified: DateTime.now().millisecondsSinceEpoch,
            ),
          );
      await oldDb.close();

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 13);
      await db.close();

      final migratedDb = v13.DatabaseAtV13(schema.newConnection());
      final chapters = await migratedDb.select(migratedDb.chapters).get();

      expect(chapters, hasLength(1));
      expect(chapters.first.id, 1);
      expect(chapters.first.volumeId, 1);
      expect(chapters.first.seriesId, 1);
      expect(chapters.first.format, Format.epub.name);
      expect(chapters.first.minNumber, 0);
      expect(chapters.first.maxNumber, 0);
      expect(chapters.first.sortOrder, 0);
      expect(chapters.first.pages, 0);
      expect(chapters.first.wordCount, 0);
      expect(chapters.first.ageRating, 0);
      expect(chapters.first.publicationStatus, PublicationStatus.unknown.name);

      expect(chapters.first.totalReads, 0);
      expect(chapters.first.remoteLastRead, null);

      await migratedDb.close();
    });
  });

  group('from 14 to 15', () {
    test('does not corrupt existing smart filter links', () async {
      final schema = await verifier.schemaAt(14);
      final oldDb = v14.DatabaseAtV14(schema.newConnection());
      await oldDb
          .into(oldDb.smartFilterSeries)
          .insert(
            v14.SmartFilterSeriesCompanion.insert(
              smartFilterId: 1,
              seriesId: 10,
            ),
          );
      await oldDb
          .into(oldDb.smartFilterReadingList)
          .insert(
            v14.SmartFilterReadingListCompanion.insert(
              smartFilterId: 2,
              readingListId: 20,
            ),
          );
      await oldDb
          .into(oldDb.smartFilterPerson)
          .insert(
            v14.SmartFilterPersonCompanion.insert(
              smartFilterId: 3,
              personId: 30,
            ),
          );
      await oldDb.close();

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 15);
      await db.close();

      final migratedDb = v15.DatabaseAtV15(schema.newConnection());
      final seriesLinks = await migratedDb
          .select(migratedDb.smartFilterSeries)
          .get();
      final readingListLinks = await migratedDb
          .select(migratedDb.smartFilterReadingList)
          .get();
      final personLinks = await migratedDb
          .select(migratedDb.smartFilterPerson)
          .get();

      expect(seriesLinks, hasLength(1));
      expect(seriesLinks.first.smartFilterId, 1);
      expect(seriesLinks.first.seriesId, 10);
      expect(seriesLinks.first.sortOrder, 0);

      expect(readingListLinks, hasLength(1));
      expect(readingListLinks.first.smartFilterId, 2);
      expect(readingListLinks.first.readingListId, 20);
      expect(readingListLinks.first.sortOrder, 0);

      expect(personLinks, hasLength(1));
      expect(personLinks.first.smartFilterId, 3);
      expect(personLinks.first.personId, 30);
      expect(personLinks.first.sortOrder, 0);

      await migratedDb.close();
    });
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

  group('from 18 to 19', () {
    Future<v19.DatabaseAtV19> migrateTo19(InitializedSchema schema) async {
      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 19);
      await db.close();
      return v19.DatabaseAtV19(schema.newConnection());
    }

    v18.ChaptersCompanion chapter(
      int id,
      int volumeId, {
      int seriesId = 1,
      double minNumber = 0,
      double maxNumber = 0,
      int pages = 10,
      int wordCount = 100,
      int created = 100,
      int lastModified = 200,
      bool isSpecial = false,
    }) => v18.ChaptersCompanion.insert(
      id: Value(id),
      volumeId: volumeId,
      seriesId: seriesId,
      format: 'epub',
      minNumber: minNumber,
      maxNumber: maxNumber,
      sortOrder: 1,
      pages: pages,
      wordCount: wordCount,
      ageRating: 0,
      isSpecial: Value(isSpecial ? 1 : 0),
      releaseDate: 0,
      publicationStatus: 'ongoing',
      created: created,
      lastModified: lastModified,
    );

    test('deletes foreign key violations and keeps valid rows', () async {
      final schema = await verifier.schemaAt(18);
      final oldDb = v18.DatabaseAtV18(schema.newConnection());

      await oldDb
          .into(oldDb.libraries)
          .insert(
            v18.LibrariesCompanion.insert(
              id: const Value(1),
              name: 'lib',
              type: 'manga',
            ),
          );
      await oldDb
          .into(oldDb.series)
          .insert(
            v18.SeriesCompanion.insert(
              id: const Value(1),
              libraryId: 1,
              name: 'series',
              format: 'epub',
              created: 0,
            ),
          );

      // Valid graph: library -> series -> volume -> chapter -> progress.
      await oldDb.batch((batch) {
        batch.insertAll(oldDb.volumes, [
          v18.VolumesCompanion.insert(
            id: const Value(1),
            seriesId: 1,
            minNumber: 1,
            maxNumber: 1,
            pages: 10,
            created: 0,
            lastModified: 0,
          ),
        ]);
        batch.insertAll(oldDb.chapters, [
          chapter(1, 1, minNumber: 1, maxNumber: 1),
        ]);
        batch.insertAll(oldDb.people, [
          v18.PeopleCompanion.insert(id: const Value(1), name: 'person'),
        ]);
        batch.insertAll(oldDb.seriesMetadata, [
          v18.SeriesMetadataCompanion.insert(
            id: const Value(1),
            seriesId: 1,
            ageRating: 0,
            maxCount: 1,
            totalCount: 1,
            publicationStatus: 'ongoing',
          ),
        ]);
        batch.insertAll(oldDb.seriesPeopleRoles, [
          v18.SeriesPeopleRolesCompanion.insert(
            seriesMetadataId: 1,
            personId: 1,
            role: 'writer',
          ),
        ]);
        batch.insertAll(oldDb.readingProgress, [
          v18.ReadingProgressCompanion.insert(
            chapterId: const Value(1),
            volumeId: 1,
            seriesId: 1,
            libraryId: 1,
          ),
        ]);
        batch.insertAll(oldDb.bookmarks, [
          v18.BookmarksCompanion.insert(
            seriesId: 1,
            volumeId: 1,
            chapterId: 1,
            page: 0,
          ),
        ]);
      });

      // Orphans: children whose parents do not exist.
      await oldDb.batch((batch) {
        batch.insertAll(oldDb.readingProgress, [
          v18.ReadingProgressCompanion.insert(
            chapterId: const Value(999),
            volumeId: 999,
            seriesId: 999,
            libraryId: 999,
          ),
        ]);
        batch.insertAll(oldDb.bookmarks, [
          v18.BookmarksCompanion.insert(
            seriesId: 999,
            volumeId: 999,
            chapterId: 999,
            page: 0,
          ),
        ]);
        batch.insertAll(oldDb.seriesPeopleRoles, [
          v18.SeriesPeopleRolesCompanion.insert(
            seriesMetadataId: 999,
            personId: 999,
            role: 'writer',
          ),
        ]);
      });
      await oldDb.close();

      final migratedDb = await migrateTo19(schema);

      expect(
        (await migratedDb.select(migratedDb.chapters).get()).single.id,
        1,
      );
      expect(
        (await migratedDb
                .select(
                  migratedDb.readingProgress,
                )
                .get())
            .single
            .chapterId,
        1,
      );
      expect(
        (await migratedDb
                .select(
                  migratedDb.bookmarks,
                )
                .get())
            .single
            .chapterId,
        1,
      );
      expect(
        (await migratedDb
                .select(
                  migratedDb.seriesPeopleRoles,
                )
                .get())
            .single
            .personId,
        1,
      );

      await migratedDb.close();
    });

    test('creates placeholder volumes matching chapter kind', () async {
      final schema = await verifier.schemaAt(18);
      final oldDb = v18.DatabaseAtV18(schema.newConnection());

      await oldDb
          .into(oldDb.libraries)
          .insert(
            v18.LibrariesCompanion.insert(
              id: const Value(1),
              name: 'lib',
              type: 'manga',
            ),
          );
      await oldDb
          .into(oldDb.series)
          .insert(
            v18.SeriesCompanion.insert(
              id: const Value(1),
              libraryId: 1,
              name: 'series',
              format: 'epub',
              created: 0,
            ),
          );
      await oldDb.batch((batch) {
        batch.insertAll(oldDb.chapters, [
          chapter(
            10,
            110,
            minNumber: -100000,
            maxNumber: -100000,
            pages: 5,
            wordCount: 50,
          ),
          chapter(11, 111, minNumber: 1, maxNumber: 1, pages: 7, wordCount: 70),
          chapter(12, 112, pages: 9, wordCount: 90, isSpecial: true),
        ]);
      });
      await oldDb.close();

      final migratedDb = await migrateTo19(schema);
      final volumes = {
        for (final v in await migratedDb.select(migratedDb.volumes).get())
          v.id: v,
      };

      expect(volumes.keys, unorderedEquals([110, 111, 112]));
      expect(volumes[110]!.minNumber, 0);
      expect(volumes[110]!.maxNumber, 0);
      expect(volumes[110]!.pages, 5);
      expect(volumes[110]!.wordCount, 50);
      expect(
        volumes[111]!.minNumber,
        DataConstants.singleVolumeChapterMinNumber,
      );
      expect(
        volumes[111]!.maxNumber,
        DataConstants.singleVolumeChapterMinNumber,
      );
      expect(volumes[112]!.minNumber, DataConstants.specialVolumeNumber);
      expect(volumes[112]!.maxNumber, DataConstants.specialVolumeNumber);
      expect(volumes.values.map((v) => v.seriesId), everyElement(1));

      await migratedDb.close();
    });

    test('preserves local data for chapters with missing volumes', () async {
      final schema = await verifier.schemaAt(18);
      final oldDb = v18.DatabaseAtV18(schema.newConnection());

      await oldDb
          .into(oldDb.libraries)
          .insert(
            v18.LibrariesCompanion.insert(
              id: const Value(1),
              name: 'lib',
              type: 'manga',
            ),
          );
      await oldDb
          .into(oldDb.series)
          .insert(
            v18.SeriesCompanion.insert(
              id: const Value(1),
              libraryId: 1,
              name: 'series',
              format: 'epub',
              created: 0,
            ),
          );

      final chapterVolumes = {10: 110, 11: 111, 12: 112};

      await oldDb.batch((batch) {
        batch.insertAll(oldDb.chapters, [
          chapter(
            10,
            110,
            minNumber: -100000,
            maxNumber: -100000,
            pages: 5,
            wordCount: 50,
          ),
          chapter(11, 111, minNumber: 1, maxNumber: 1, pages: 7, wordCount: 70),
          chapter(12, 112, pages: 9, wordCount: 90, isSpecial: true),
        ]);
        batch.insertAll(oldDb.downloadedPages, [
          for (final id in chapterVolumes.keys)
            v18.DownloadedPagesCompanion.insert(
              chapterId: id,
              page: 0,
              path: 'page-$id',
            ),
        ]);
        batch.insertAll(oldDb.readingProgress, [
          for (final MapEntry(key: id, value: volumeId)
              in chapterVolumes.entries)
            v18.ReadingProgressCompanion.insert(
              chapterId: Value(id),
              volumeId: volumeId,
              seriesId: 1,
              libraryId: 1,
              pagesRead: const Value(3),
              dirty: const Value(1),
            ),
        ]);
        batch.insertAll(oldDb.bookmarks, [
          for (final MapEntry(key: id, value: volumeId)
              in chapterVolumes.entries)
            v18.BookmarksCompanion.insert(
              seriesId: 1,
              volumeId: volumeId,
              chapterId: id,
              page: 1,
              dirty: const Value(1),
            ),
        ]);
        batch.insertAll(oldDb.annotations, [
          for (final MapEntry(key: id, value: volumeId)
              in chapterVolumes.entries)
            v18.AnnotationsCompanion.insert(
              seriesId: 1,
              volumeId: volumeId,
              chapterId: id,
              libraryId: 1,
              pageNumber: 1,
              ownerUserId: 1,
              xPath: '/p',
              endingXPath: '/p2',
              selectedText: 't',
              selectedSlotIndex: 0,
              created: 100,
              lastModified: 200,
              dirty: const Value(1),
            ),
        ]);
      });
      await oldDb.close();

      final migratedDb = await migrateTo19(schema);

      expect(
        await migratedDb.select(migratedDb.chapters).get(),
        hasLength(3),
      );
      expect(
        await migratedDb.select(migratedDb.downloadedPages).get(),
        hasLength(3),
      );
      expect(
        await migratedDb.select(migratedDb.readingProgress).get(),
        hasLength(3),
      );
      expect(
        await migratedDb.select(migratedDb.bookmarks).get(),
        hasLength(3),
      );
      expect(
        await migratedDb.select(migratedDb.annotations).get(),
        hasLength(3),
      );
      expect(
        (await migratedDb.select(migratedDb.readingProgress).get()).map(
          (row) => row.dirty,
        ),
        everyElement(1),
      );
      expect(
        (await migratedDb.select(migratedDb.bookmarks).get()).map(
          (row) => row.dirty,
        ),
        everyElement(1),
      );
      expect(
        (await migratedDb.select(migratedDb.annotations).get()).map(
          (row) => row.dirty,
        ),
        everyElement(1),
      );

      await migratedDb.close();
    });

    test('deletes chapters whose series is missing', () async {
      final schema = await verifier.schemaAt(18);
      final oldDb = v18.DatabaseAtV18(schema.newConnection());

      await oldDb
          .into(oldDb.libraries)
          .insert(
            v18.LibrariesCompanion.insert(
              id: const Value(1),
              name: 'lib',
              type: 'manga',
            ),
          );
      await oldDb.into(oldDb.chapters).insert(chapter(20, 999, seriesId: 999));
      await oldDb.close();

      final migratedDb = await migrateTo19(schema);

      expect(await migratedDb.select(migratedDb.chapters).get(), isEmpty);
      expect(await migratedDb.select(migratedDb.volumes).get(), isEmpty);

      await migratedDb.close();
    });
  });
}
