import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/database/app_database.dart';

import '../generated/schema.dart';
import '../generated/schema_v18.dart' as v18;
import '../generated/schema_v19.dart' as v19;

const _expectedIndexes = {
  'user_libraries_server_instance_library_idx',
  'series_server_instance_library_idx',
  'user_series_server_instance_series_idx',
  'user_collections_server_instance_collection_idx',
  'user_reading_lists_server_instance_list_idx',
  'series_people_roles_server_instance_person_idx',
  'series_genres_server_instance_genre_idx',
  'series_tags_server_instance_tag_idx',
  'volumes_server_instance_series_idx',
  'chapters_server_instance_volume_idx',
  'chapters_server_instance_series_idx',
  'user_chapters_server_instance_chapter_idx',
  'chapter_people_roles_server_instance_person_idx',
  'chapter_genres_server_instance_genre_idx',
  'chapter_tags_server_instance_tag_idx',
  'reading_progress_server_instance_chapter_idx',
  'reading_progress_server_instance_volume_idx',
  'reading_progress_server_instance_series_idx',
  'reading_progress_server_instance_library_idx',
  'want_to_read_server_instance_series_idx',
  'bookmarks_server_instance_series_idx',
  'bookmarks_server_instance_volume_idx',
  'bookmarks_server_instance_chapter_idx',
  'annotations_server_instance_series_idx',
  'annotations_server_instance_volume_idx',
  'annotations_server_instance_chapter_idx',
  'annotations_server_instance_library_idx',
  'collection_series_server_instance_series_idx',
  'reading_lists_chapters_server_instance_chapter_idx',
  'sidenav_server_instance_library_idx',
  'dashboard_smart_filter_idx',
  'on_deck_removal_server_instance_series_idx',
  'smart_filter_series_server_instance_series_idx',
  'smart_filter_series_smart_filter_idx',
  'smart_filter_reading_list_server_instance_list_idx',
  'smart_filter_reading_list_smart_filter_idx',
  'smart_filter_person_server_instance_person_idx',
  'smart_filter_person_smart_filter_idx',
  'smart_filters_server_instance_idx',
};

const _preservedTables = {
  'riverpod_storage',
  'servers',
  'users',
  'libraries',
  'series',
  'volumes',
  'chapters',
  'reading_progress',
  'want_to_read',
  'bookmarks',
  'annotations',
  'on_deck_removal',
};

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
  });

  Future<v19.DatabaseAtV19> migrateTo19(
    InitializedSchema schema,
  ) async {
    final db = AppDatabase(schema.newConnection());
    await verifier.migrateAndValidate(
      db,
      19,
      options: const ValidationOptions(validateDropped: true),
    );
    await db.close();
    return v19.DatabaseAtV19(schema.newConnection());
  }

  Future<void> insertRow(
    v18.DatabaseAtV18 db,
    String table,
    Map<String, Object?> values,
  ) async {
    final columns = values.keys.map((column) => '"$column"').join(', ');
    final placeholders = List.filled(values.length, '?').join(', ');
    await db.customStatement(
      'INSERT INTO "$table" ($columns) VALUES ($placeholders)',
      values.values.toList(),
    );
  }

  Future<void> seedV18(
    v18.DatabaseAtV18 db, {
    required bool withLegacyUser,
  }) async {
    await insertRow(db, 'riverpod_storage', {
      'key': 'GeneralSettings',
      'data': '{"theme":"dark"}',
      'expire_at': 1700000000,
      'destroy_key': 'theme',
    });
    await insertRow(db, 'riverpod_storage', {
      'key': 'user_credentials',
      'data': '{"credentials":{}}',
    });
    await insertRow(db, 'riverpod_storage', {
      'key': 'selected_user',
      'data': '42',
    });
    await insertRow(db, 'riverpod_storage', {
      'key': 'DownloadManager',
      'data': '{"downloadQueue":[1000]}',
    });
    if (withLegacyUser) {
      await insertRow(db, 'riverpod_storage', {
        'key': 'CurrentUser',
        'data': jsonEncode({'id': 42, 'username': 'reader'}),
      });
    }

    await insertRow(db, 'libraries', {
      'id': 1,
      'name': 'Used Library',
      'type': 'book',
    });
    await insertRow(db, 'libraries', {
      'id': 2,
      'name': 'Unused Library',
      'type': 'book',
    });

    await insertRow(db, 'series', {
      'id': 10,
      'library_id': 1,
      'name': 'Used Series',
      'format': 'epub',
      'pages': 50,
      'created': 1000,
      'last_chapter_added': 1500,
      'is_recently_added': 1,
      'is_recently_updated': 1,
    });
    await insertRow(db, 'series', {
      'id': 11,
      'library_id': 1,
      'name': 'Unused Series',
      'format': 'epub',
      'created': 1000,
    });
    await insertRow(db, 'series', {
      'id': 20,
      'library_id': 2,
      'name': 'Other Series',
      'format': 'epub',
      'created': 1000,
    });

    await insertRow(db, 'volumes', {
      'id': 100,
      'series_id': 10,
      'min_number': 1.0,
      'max_number': 1.0,
      'pages': 20,
      'created': 2000,
      'last_modified': 2000,
    });
    await insertRow(db, 'volumes', {
      'id': 101,
      'series_id': 10,
      'min_number': 2.0,
      'max_number': 2.0,
      'pages': 30,
      'created': 2000,
      'last_modified': 2000,
    });
    await insertRow(db, 'volumes', {
      'id': 200,
      'series_id': 20,
      'min_number': 1.0,
      'max_number': 1.0,
      'pages': 10,
      'created': 2000,
      'last_modified': 2000,
    });

    await insertRow(db, 'chapters', {
      'id': 1000,
      'volume_id': 100,
      'series_id': 10,
      'title': 'Chapter One',
      'format': 'epub',
      'min_number': 1.0,
      'max_number': 1.0,
      'sort_order': 1.0,
      'pages': 20,
      'word_count': 100,
      'age_rating': 0,
      'release_date': 3000,
      'publication_status': 'ongoing',
      'remote_pages_read': 10,
      'remote_last_read': 4000,
      'created': 3000,
      'last_modified': 3000,
    });
    await insertRow(db, 'chapters', {
      'id': 1001,
      'volume_id': 100,
      'series_id': 10,
      'title': 'Unused Chapter',
      'format': 'epub',
      'min_number': 2.0,
      'max_number': 2.0,
      'sort_order': 2.0,
      'pages': 20,
      'word_count': 100,
      'age_rating': 0,
      'release_date': 3000,
      'publication_status': 'ongoing',
      'created': 3000,
      'last_modified': 3000,
    });
    await insertRow(db, 'chapters', {
      'id': 2000,
      'volume_id': 200,
      'series_id': 20,
      'title': 'Other Chapter',
      'format': 'epub',
      'min_number': 1.0,
      'max_number': 1.0,
      'sort_order': 1.0,
      'pages': 10,
      'word_count': 50,
      'age_rating': 0,
      'release_date': 3000,
      'publication_status': 'ongoing',
      'created': 3000,
      'last_modified': 3000,
    });

    await insertRow(db, 'series_metadata', {
      'id': 1,
      'series_id': 10,
      'summary': 'Metadata summary',
      'age_rating': 0,
      'max_count': 1,
      'total_count': 1,
      'publication_status': 'ongoing',
    });
    await insertRow(db, 'series_covers', {
      'series_id': 10,
      'path': 'covers/series-10.jpg',
      'last_modified': 10,
    });
    await insertRow(db, 'volume_covers', {
      'volume_id': 100,
      'path': 'covers/volume-100.jpg',
      'last_modified': 10,
    });
    await insertRow(db, 'chapter_covers', {
      'chapter_id': 1000,
      'path': 'covers/chapter-1000.jpg',
      'last_modified': 10,
    });
    await insertRow(db, 'people', {'id': 1, 'name': 'Person One'});
    await insertRow(db, 'genres', {'id': 1, 'label': 'Genre One'});
    await insertRow(db, 'tags', {'id': 1, 'label': 'Tag One'});
    await insertRow(db, 'series_people_roles', {
      'series_metadata_id': 1,
      'person_id': 1,
      'role': 'writer',
    });
    await insertRow(db, 'series_genres', {
      'series_metadata_id': 1,
      'genre_id': 1,
    });
    await insertRow(db, 'series_tags', {'series_metadata_id': 1, 'tag_id': 1});
    await insertRow(db, 'chapter_people_roles', {
      'chapter_id': 1000,
      'person_id': 1,
      'role': 'writer',
    });
    await insertRow(db, 'chapter_genres', {'chapter_id': 1000, 'genre_id': 1});
    await insertRow(db, 'chapter_tags', {'chapter_id': 1000, 'tag_id': 1});
    await insertRow(db, 'book_chapters', {
      'chapter_id': 1000,
      'title': 'Book Page',
      'page': 1,
    });

    await insertRow(db, 'collections', {
      'id': 1,
      'title': 'Collection One',
      'owner': 'reader',
      'last_synced': 10,
    });
    await insertRow(db, 'collection_series', {
      'collection_id': 1,
      'series_id': 10,
    });
    await insertRow(db, 'collection_covers', {
      'collection_id': 1,
      'path': 'covers/collection-1.jpg',
      'last_modified': 10,
    });
    await insertRow(db, 'reading_lists', {
      'id': 1,
      'title': 'Reading List One',
      'owner': 'reader',
    });
    await insertRow(db, 'reading_lists_chapters', {
      'reading_list_id': 1,
      'chapter_id': 1000,
      'order': 1,
    });
    await insertRow(db, 'reading_list_covers', {
      'reading_list_id': 1,
      'path': 'covers/list-1.jpg',
      'last_modified': 10,
    });

    await insertRow(db, 'downloaded_pages', {
      'chapter_id': 1000,
      'page': 0,
      'path': 'downloads/chapter-1000/0.jpg',
    });
    await insertRow(db, 'highlight_slots', {
      'slot_number': 1,
      'red': 255,
      'green': 0,
      'blue': 0,
      'alpha': 1.0,
    });
    await insertRow(db, 'server_settings', {
      'key': 'settings',
      'install_version': '0.1.0',
      'on_deck_progress_days': 30,
      'on_deck_update_days': 7,
    });
    await insertRow(db, 'sidenav', {
      'id': 1,
      'name': 'Home',
      'order': 1,
      'visible': 1,
      'stream_type': 'library',
      'library_id': 1,
    });
    await insertRow(db, 'smart_filters', {
      'id': 1,
      'name': 'Filter One',
      'filter': '{}',
      'type': 1,
    });
    await insertRow(db, 'smart_filter_series', {
      'smart_filter_id': 1,
      'series_id': 10,
    });
    await insertRow(db, 'smart_filter_reading_list', {
      'smart_filter_id': 1,
      'reading_list_id': 1,
    });
    await insertRow(db, 'smart_filter_person', {
      'smart_filter_id': 1,
      'person_id': 1,
    });
    await insertRow(db, 'dashboard', {
      'id': 1,
      'name': 'On Deck',
      'order': 1,
      'visible': 1,
      'type': 'onDeck',
    });
    await insertRow(db, 'server_fonts', {
      'id': 1,
      'family': 'Server Font',
      'provider': 'system',
      'path': 'fonts/server.ttf',
    });

    await insertRow(db, 'reading_progress', {
      'chapter_id': 1000,
      'volume_id': 100,
      'series_id': 10,
      'library_id': 1,
      'pages_read': 5,
      'book_scroll_id': 'scroll-1',
      'total_reads': 1,
      'created': 111,
      'last_modified': 222,
      'dirty': 1,
    });
    await insertRow(db, 'reading_progress', {
      'chapter_id': 9999,
      'volume_id': 9999,
      'series_id': 9999,
      'library_id': 9999,
      'pages_read': 1,
    });
    await insertRow(db, 'bookmarks', {
      'id': 9,
      'server_id': 555,
      'series_id': 9997,
      'volume_id': 9997,
      'chapter_id': 9997,
      'page': 1,
      'x_path': '/orphan',
    });
    await insertRow(db, 'want_to_read', {
      'series_id': 10,
      'is_want_to_read': 1,
      'dirty': 1,
    });
    await insertRow(db, 'bookmarks', {
      'id': 7,
      'server_id': 99,
      'series_id': 10,
      'volume_id': 100,
      'chapter_id': 1000,
      'page': 3,
      'image_offset': 2,
      'x_path': '/p[1]',
      'created': 333,
      'dirty': 1,
      'removed': 0,
    });
    await insertRow(db, 'annotations', {
      'id': 8,
      'server_id': 77,
      'series_id': 10,
      'volume_id': 100,
      'chapter_id': 1000,
      'library_id': 1,
      'page_number': 4,
      'owner_user_id': 42,
      'owner_username': 'reader',
      'x_path': '/p[2]',
      'ending_x_path': '/p[3]',
      'selected_text': 'Quote',
      'comment': '{"text":"note"}',
      'comment_html': '<p>note</p>',
      'context': 'context',
      'highlight_count': 1,
      'contains_spoiler': 0,
      'selected_slot_index': 1,
      'likes': '[5]',
      'age_rating': 0,
      'created': 444,
      'last_modified': 555,
      'dirty': 1,
      'removed': 0,
    });
    await insertRow(db, 'on_deck_removal', {
      'series_id': 10,
      'dirty': 1,
      'created': 666,
    });
  }

  Future<void> expectForeignKeysAndIndexes(v19.DatabaseAtV19 db) async {
    final violations = await db.customSelect('PRAGMA foreign_key_check').get();
    expect(violations, isEmpty);

    final indexNames =
        (await db
                .customSelect(
                  "SELECT name FROM sqlite_master WHERE type = 'index' "
                  "AND name NOT LIKE 'sqlite_autoindex_%'",
                )
                .get())
            .map((row) => row.read<String>('name'))
            .toSet();
    expect(indexNames, _expectedIndexes);
  }

  group('from 18 to 19', () {
    test('copies legacy actions with server and account scope', () async {
      final schema = await verifier.schemaAt(18);
      final oldDb = v18.DatabaseAtV18(schema.newConnection());
      await seedV18(oldDb, withLegacyUser: true);
      await oldDb.close();

      final migratedDb = await migrateTo19(schema);

      final server = await migratedDb.select(migratedDb.servers).getSingle();
      expect(server.id, 1);
      expect(server.name, isNull);

      final account = await migratedDb.select(migratedDb.users).getSingle();
      expect(account.id, 1);
      expect(account.serverInstanceId, 1);
      expect(account.remoteId, 42);
      expect(account.username, 'reader');

      final libraries = await migratedDb.select(migratedDb.libraries).get();
      expect(libraries, hasLength(1));
      expect(libraries.single.serverInstanceId, 1);
      expect(libraries.single.id, 1);
      expect(libraries.single.name, 'Used Library');

      final series = await migratedDb.select(migratedDb.series).get();
      expect(series, hasLength(1));
      expect(series.single.serverInstanceId, 1);
      expect(series.single.id, 10);
      expect(series.single.libraryId, 1);
      expect(series.single.name, 'Used Series');

      final volumes = await migratedDb.select(migratedDb.volumes).get();
      expect(volumes, hasLength(1));
      expect(volumes.single.serverInstanceId, 1);
      expect(volumes.single.id, 100);
      expect(volumes.single.seriesId, 10);

      final chapters = await migratedDb.select(migratedDb.chapters).get();
      expect(chapters, hasLength(1));
      expect(chapters.single.serverInstanceId, 1);
      expect(chapters.single.id, 1000);
      expect(chapters.single.title, 'Chapter One');
      expect(chapters.single.volumeId, 100);
      expect(chapters.single.seriesId, 10);

      final progress = await migratedDb
          .select(migratedDb.readingProgress)
          .get();
      expect(progress, hasLength(1));
      expect(progress.single.userId, account.id);
      expect(progress.single.serverInstanceId, 1);
      expect(progress.single.chapterId, 1000);
      expect(progress.single.volumeId, 100);
      expect(progress.single.seriesId, 10);
      expect(progress.single.libraryId, 1);
      expect(progress.single.pagesRead, 5);
      expect(progress.single.bookScrollId, 'scroll-1');
      expect(progress.single.totalReads, 1);
      expect(progress.single.dirty, 1);

      final wantToRead = await migratedDb
          .select(migratedDb.wantToRead)
          .getSingle();
      expect(wantToRead.userId, account.id);
      expect(wantToRead.serverInstanceId, 1);
      expect(wantToRead.seriesId, 10);
      expect(wantToRead.isWantToRead, 1);
      expect(wantToRead.dirty, 1);

      final bookmark = await migratedDb
          .select(migratedDb.bookmarks)
          .getSingle();
      expect(bookmark.id, 7);
      expect(bookmark.userId, account.id);
      expect(bookmark.serverInstanceId, 1);
      expect(bookmark.remoteId, 99);
      expect(bookmark.seriesId, 10);
      expect(bookmark.volumeId, 100);
      expect(bookmark.chapterId, 1000);
      expect(bookmark.page, 3);
      expect(bookmark.imageOffset, 2);
      expect(bookmark.xPath, '/p[1]');
      expect(bookmark.dirty, 1);
      expect(bookmark.removed, 0);

      final annotation = await migratedDb
          .select(migratedDb.annotations)
          .getSingle();
      expect(annotation.id, 8);
      expect(annotation.userId, account.id);
      expect(annotation.serverInstanceId, 1);
      expect(annotation.remoteId, 77);
      expect(annotation.seriesId, 10);
      expect(annotation.volumeId, 100);
      expect(annotation.chapterId, 1000);
      expect(annotation.libraryId, 1);
      expect(annotation.pageNumber, 4);
      expect(annotation.ownerUserId, 42);
      expect(annotation.ownerUsername, 'reader');
      expect(annotation.selectedText, 'Quote');
      expect(annotation.comment, '{"text":"note"}');
      expect(annotation.selectedSlotIndex, 1);
      expect(annotation.dirty, 1);
      expect(annotation.removed, 0);

      final onDeck = await migratedDb
          .select(migratedDb.onDeckRemoval)
          .getSingle();
      expect(onDeck.userId, account.id);
      expect(onDeck.serverInstanceId, 1);
      expect(onDeck.seriesId, 10);
      expect(onDeck.dirty, 1);

      final storage = await migratedDb.select(migratedDb.riverpodStorage).get();
      final storageByKey = {
        for (final row in storage) row.key: row,
      };
      expect(
        storageByKey.keys,
        unorderedEquals([
          'GeneralSettings',
          'user_credentials',
          'selected_user',
          'CurrentUser',
        ]),
      );
      expect(
        storageByKey['GeneralSettings']?.data,
        '{"theme":"dark"}',
      );
      expect(storageByKey['GeneralSettings']?.expireAt, 1700000000);
      expect(storageByKey['GeneralSettings']?.destroyKey, 'theme');
      expect(storageByKey['user_credentials']?.data, '{"credentials":{}}');
      expect(storageByKey['selected_user']?.data, '42');
      expect(
        storageByKey['CurrentUser']?.data,
        jsonEncode({'id': 42, 'username': 'reader'}),
      );

      for (final table
          in migratedDb.allSchemaEntities
              .whereType<TableInfo<Table, Object?>>()) {
        if (_preservedTables.contains(table.actualTableName)) continue;
        final rows = await migratedDb
            .customSelect(
              'SELECT 1 FROM "${table.actualTableName}" LIMIT 1',
            )
            .get();
        expect(
          rows,
          isEmpty,
          reason: '${table.actualTableName} should be dropped',
        );
      }

      Future<Set<String>> tableColumns(String table) async {
        final rows = await migratedDb
            .customSelect('PRAGMA table_info("$table")')
            .get();
        return rows.map((row) => row.read<String>('name')).toSet();
      }

      Future<List<String>> primaryKeyColumns(String table) async {
        final rows = await migratedDb
            .customSelect('PRAGMA table_info("$table")')
            .get();
        final entries =
            rows
                .where((row) => row.read<int>('pk') > 0)
                .map((row) => (row.read<int>('pk'), row.read<String>('name')))
                .toList()
              ..sort((a, b) => a.$1.compareTo(b.$1));
        return [for (final entry in entries) entry.$2];
      }

      final seriesColumns = await tableColumns('series');
      expect(seriesColumns, isNot(contains('last_synced')));
      expect(seriesColumns, isNot(contains('remote_last_read')));
      expect(seriesColumns, isNot(contains('is_recently_added')));
      expect(seriesColumns, isNot(contains('is_recently_updated')));
      final userSeriesColumns = await tableColumns('user_series');
      expect(
        userSeriesColumns,
        containsAll(['is_recently_added', 'is_recently_updated']),
      );
      expect(
        await primaryKeyColumns('smart_filter_series'),
        ['user_id', 'server_instance_id', 'smart_filter_id', 'series_id'],
      );
      expect(
        await primaryKeyColumns('smart_filter_reading_list'),
        [
          'user_id',
          'server_instance_id',
          'smart_filter_id',
          'reading_list_id',
        ],
      );
      expect(
        await primaryKeyColumns('smart_filter_person'),
        ['user_id', 'server_instance_id', 'smart_filter_id', 'person_id'],
      );
      final chapterColumns = await tableColumns('chapters');
      expect(chapterColumns, isNot(contains('remote_pages_read')));
      expect(chapterColumns, isNot(contains('remote_last_read')));

      final smartFilterColumns = await tableColumns('smart_filters');
      expect(
        smartFilterColumns,
        containsAll(['user_id', 'server_instance_id', 'remote_id']),
      );
      final smartFilterIndexes = await migratedDb
          .customSelect("PRAGMA index_list('smart_filters')")
          .get();
      final smartFilterUnique = smartFilterIndexes.firstWhere(
        (row) => row.read<String>('origin') == 'u',
      );
      final smartFilterUniqueColumns = await migratedDb
          .customSelect(
            'PRAGMA index_info("${smartFilterUnique.read<String>('name')}")',
          )
          .get();
      expect(
        smartFilterUniqueColumns
            .map((row) => row.read<String>('name'))
            .toList(),
        ['user_id', 'server_instance_id', 'remote_id'],
      );

      final oldSettingsTable = await migratedDb
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name = 'server_settings'",
          )
          .get();
      expect(oldSettingsTable, isEmpty);

      await expectForeignKeysAndIndexes(migratedDb);
      await migratedDb.close();
    });

    test('leaves an empty registry without a legacy user', () async {
      final schema = await verifier.schemaAt(18);
      final oldDb = v18.DatabaseAtV18(schema.newConnection());
      await seedV18(oldDb, withLegacyUser: false);
      await oldDb.close();

      final migratedDb = await migrateTo19(schema);

      expect(await migratedDb.select(migratedDb.servers).get(), isEmpty);
      expect(await migratedDb.select(migratedDb.users).get(), isEmpty);
      expect(await migratedDb.select(migratedDb.libraries).get(), isEmpty);
      expect(await migratedDb.select(migratedDb.series).get(), isEmpty);
      expect(await migratedDb.select(migratedDb.volumes).get(), isEmpty);
      expect(await migratedDb.select(migratedDb.chapters).get(), isEmpty);
      expect(
        await migratedDb.select(migratedDb.readingProgress).get(),
        isEmpty,
      );
      expect(
        await migratedDb.select(migratedDb.wantToRead).get(),
        isEmpty,
      );
      expect(await migratedDb.select(migratedDb.bookmarks).get(), isEmpty);
      expect(await migratedDb.select(migratedDb.annotations).get(), isEmpty);
      expect(
        await migratedDb.select(migratedDb.onDeckRemoval).get(),
        isEmpty,
      );

      final storage = await migratedDb.select(migratedDb.riverpodStorage).get();
      final keys = storage.map((row) => row.key).toSet();
      expect(
        keys,
        unorderedEquals([
          'GeneralSettings',
          'user_credentials',
          'selected_user',
        ]),
      );
      expect(
        storage.singleWhere((row) => row.key == 'GeneralSettings').data,
        '{"theme":"dark"}',
      );

      await migratedDb.customStatement(
        "INSERT INTO servers (name) VALUES ('Fresh Server')",
      );
      final server = await migratedDb.select(migratedDb.servers).getSingle();
      expect(server.id, 1);
      expect(server.name, 'Fresh Server');

      await expectForeignKeysAndIndexes(migratedDb);
      await migratedDb.close();
    });
  });
}
