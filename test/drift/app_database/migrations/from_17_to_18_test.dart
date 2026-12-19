import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/enums/library_type.dart';
import 'package:kover/models/enums/format.dart';
import 'package:kover/models/enums/publication_status.dart';

import '../generated/schema.dart';

import '../generated/schema_v17.dart' as v17;
import '../generated/schema_v18.dart' as v18;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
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
