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

  group('from 17 to 18', () {
    Future<v18.DatabaseAtV18> migrateTo18(
      InitializedSchema schema,
    ) async {
      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(
        db,
        18,
        options: const ValidationOptions(validateDropped: true),
      );
      await db.close();
      return v18.DatabaseAtV18(schema.newConnection());
    }

    test('drops color columns and preserves existing rows', () async {
      final schema = await verifier.schemaAt(17);
      final oldDb = v17.DatabaseAtV17(schema.newConnection());
      final timestamp = DateTime.now().millisecondsSinceEpoch;

      await oldDb
          .into(oldDb.libraries)
          .insert(
            v17.LibrariesCompanion.insert(
              id: const Value(1),
              name: 'Test Library',
              type: LibraryType.book.name,
            ),
          );
      await oldDb
          .into(oldDb.series)
          .insert(
            v17.SeriesCompanion.insert(
              id: const Value(1),
              libraryId: 1,
              name: 'Test Series',
              format: Format.epub.name,
              primaryColor: const Value('#112233'),
              secondaryColor: const Value('#445566'),
              created: timestamp,
            ),
          );
      await oldDb
          .into(oldDb.volumes)
          .insert(
            v17.VolumesCompanion.insert(
              id: const Value(1),
              seriesId: 1,
              minNumber: 1,
              maxNumber: 1,
              name: const Value('Test Volume'),
              pages: 42,
              primaryColor: const Value('#112233'),
              secondaryColor: const Value('#445566'),
              created: timestamp,
              lastModified: timestamp,
            ),
          );
      await oldDb
          .into(oldDb.chapters)
          .insert(
            v17.ChaptersCompanion.insert(
              id: const Value(1),
              volumeId: 1,
              seriesId: 1,
              title: const Value('Test Chapter'),
              format: Format.epub.name,
              minNumber: 1,
              maxNumber: 1,
              sortOrder: 1,
              pages: 42,
              wordCount: 100,
              ageRating: 0,
              primaryColor: const Value('#112233'),
              secondaryColor: const Value('#445566'),
              releaseDate: timestamp,
              publicationStatus: PublicationStatus.unknown.name,
              created: timestamp,
              lastModified: timestamp,
            ),
          );
      await oldDb
          .into(oldDb.people)
          .insert(
            v17.PeopleCompanion.insert(
              id: const Value(1),
              name: 'Test Person',
              primaryColor: const Value('#112233'),
              secondaryColor: const Value('#445566'),
              description: const Value('Test Description'),
            ),
          );
      await oldDb
          .into(oldDb.collections)
          .insert(
            v17.CollectionsCompanion.insert(
              id: const Value(1),
              title: 'Test Collection',
              summary: const Value('Test Summary'),
              primaryColor: const Value('#112233'),
              secondaryColor: const Value('#445566'),
              owner: 'Test Owner',
              lastSynced: timestamp,
            ),
          );
      await oldDb
          .into(oldDb.readingLists)
          .insert(
            v17.ReadingListsCompanion.insert(
              id: const Value(1),
              title: 'Test Reading List',
              summary: const Value('Test Summary'),
              primaryColor: const Value('#112233'),
              secondaryColor: const Value('#445566'),
              owner: 'Test Owner',
            ),
          );
      await oldDb.close();

      final migratedDb = await migrateTo18(schema);

      final series = await migratedDb.select(migratedDb.series).getSingle();
      expect(series.id, 1);
      expect(series.name, 'Test Series');
      expect(series.created, timestamp);

      final volume = await migratedDb.select(migratedDb.volumes).getSingle();
      expect(volume.id, 1);
      expect(volume.name, 'Test Volume');
      expect(volume.pages, 42);

      final chapter = await migratedDb.select(migratedDb.chapters).getSingle();
      expect(chapter.id, 1);
      expect(chapter.title, 'Test Chapter');
      expect(chapter.pages, 42);
      expect(chapter.wordCount, 100);

      final person = await migratedDb.select(migratedDb.people).getSingle();
      expect(person.id, 1);
      expect(person.name, 'Test Person');
      expect(person.description, 'Test Description');

      final collection = await migratedDb
          .select(migratedDb.collections)
          .getSingle();
      expect(collection.id, 1);
      expect(collection.title, 'Test Collection');
      expect(collection.summary, 'Test Summary');
      expect(collection.owner, 'Test Owner');
      expect(collection.lastSynced, timestamp);

      final readingList = await migratedDb
          .select(migratedDb.readingLists)
          .getSingle();
      expect(readingList.id, 1);
      expect(readingList.title, 'Test Reading List');
      expect(readingList.summary, 'Test Summary');
      expect(readingList.owner, 'Test Owner');

      await migratedDb.close();
    });
  });
}
