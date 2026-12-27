import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/app_database.steps.dart';

const _legacyServerInstanceId = 1;
const _legacyUserKey = 'CurrentUser';
const _downloadManagerKey = 'DownloadManager';

/// Tables present in schema 18 that are dropped and recreated empty in schema
/// 19. The local user-action tables are exported before dropping and restored
/// afterwards, everything else is refetched from the server.
const _legacyTables = [
  'libraries',
  'series',
  'series_metadata',
  'series_covers',
  'people',
  'genres',
  'tags',
  'series_people_roles',
  'series_genres',
  'series_tags',
  'volumes',
  'volume_covers',
  'chapters',
  'chapter_covers',
  'chapter_people_roles',
  'chapter_genres',
  'chapter_tags',
  'reading_progress',
  'book_chapters',
  'want_to_read',
  'bookmarks',
  'annotations',
  'highlight_slots',
  'downloaded_pages',
  'server_settings',
  'collections',
  'collection_series',
  'collection_covers',
  'reading_lists',
  'reading_lists_chapters',
  'reading_list_covers',
  'sidenav',
  'smart_filters',
  'dashboard',
  'on_deck_removal',
  'smart_filter_series',
  'smart_filter_reading_list',
  'smart_filter_person',
  'server_fonts',
];

const _progressColumns = [
  'chapter_id',
  'volume_id',
  'series_id',
  'library_id',
  'pages_read',
  'book_scroll_id',
  'total_reads',
  'created',
  'last_modified',
  'dirty',
];
const _wantToReadColumns = ['series_id', 'is_want_to_read', 'dirty'];
const _bookmarkColumns = [
  'id',
  'server_id',
  'series_id',
  'volume_id',
  'chapter_id',
  'page',
  'image_offset',
  'x_path',
  'created',
  'dirty',
  'removed',
];
const _annotationColumns = [
  'id',
  'server_id',
  'series_id',
  'volume_id',
  'chapter_id',
  'library_id',
  'page_number',
  'owner_user_id',
  'owner_username',
  'x_path',
  'ending_x_path',
  'selected_text',
  'comment',
  'comment_html',
  'context',
  'highlight_count',
  'contains_spoiler',
  'selected_slot_index',
  'likes',
  'age_rating',
  'created',
  'last_modified',
  'dirty',
  'removed',
];
const _onDeckRemovalColumns = ['series_id', 'dirty', 'created'];

const _libraryColumns = [
  'id',
  'name',
  'type',
  'include_in_dashboard',
  'include_in_recommended',
  'include_in_search',
  'default_language',
  'last_scanned',
];
const _seriesColumns = [
  'id',
  'library_id',
  'name',
  'original_name',
  'localized_name',
  'sort_name',
  'format',
  'pages',
  'word_count',
  'min_hours_to_read',
  'max_hours_to_read',
  'avg_hours_to_read',
  'is_blacklisted',
  'created',
  'last_chapter_added',
];
const _volumeColumns = [
  'id',
  'series_id',
  'min_number',
  'max_number',
  'name',
  'word_count',
  'pages',
  'min_hours_to_read',
  'max_hours_to_read',
  'avg_hours_to_read',
  'created',
  'last_modified',
];
const _chapterColumns = [
  'id',
  'volume_id',
  'series_id',
  'title',
  'title_name',
  'description',
  'summary',
  'isbn',
  'format',
  'language',
  'min_number',
  'max_number',
  'sort_order',
  'pages',
  'word_count',
  'min_hours_to_read',
  'max_hours_to_read',
  'avg_hours_to_read',
  'age_rating',
  'is_special',
  'is_storyline',
  'release_date',
  'publication_status',
  'web_links',
  'total_reads',
  'created',
  'last_modified',
];

typedef _LegacyActions = ({
  List<Map<String, Object?>> progress,
  List<Map<String, Object?>> wantToRead,
  List<Map<String, Object?>> bookmarks,
  List<Map<String, Object?>> annotations,
  List<Map<String, Object?>> onDeckRemovals,
});

typedef _LegacyParents = ({
  Map<int, Map<String, Object?>> libraries,
  Map<int, Map<String, Object?>> series,
  Map<int, Map<String, Object?>> volumes,
  Map<int, Map<String, Object?>> chapters,
});

typedef _LegacyExport = ({
  _LegacyActions actions,
  _LegacyParents parents,
});

Future<void> migrateFrom18To19(
  AppDatabase db,
  Migrator m,
  Schema19 schema,
) async {
  final foreignKeysEnabled =
      (await db.customSelect('PRAGMA foreign_keys').getSingle()).read<bool>(
        'foreign_keys',
      );
  if (foreignKeysEnabled) {
    await db.customStatement('PRAGMA foreign_keys = OFF;');
  }

  try {
    await db.transaction(() async {
      final persistedUser = await _readPersistedUser(db);
      final actions = persistedUser == null
          ? null
          : await _readLegacyActions(db);
      final export = actions == null
          ? null
          : await _readLegacyExport(db, actions);

      for (final table in _legacyTables) {
        await db.customStatement('DROP TABLE IF EXISTS "$table";');
      }
      await _createSchema(db, m, schema);
      await db.customStatement(
        'DELETE FROM riverpod_storage WHERE key = ?',
        [_downloadManagerKey],
      );

      if (persistedUser != null && export != null) {
        await _restoreLegacyData(
          db,
          persistedUser,
          export.parents,
          export.actions,
        );
      }

      final violations = await db
          .customSelect('PRAGMA foreign_key_check')
          .get();
      if (violations.isNotEmpty) {
        throw StateError(
          'v19 migration produced ${violations.length} foreign key violations',
        );
      }
    });
  } finally {
    if (foreignKeysEnabled) {
      await db.customStatement('PRAGMA foreign_keys = ON;');
    }
  }
}

Future<void> _createSchema(
  AppDatabase db,
  Migrator m,
  Schema19 schema,
) async {
  for (final entity in schema.entities) {
    if (entity is TableInfo<Table, Object>) {
      if (entity.actualTableName == 'riverpod_storage') continue;
      await m.createTable(entity);
    }
  }
  for (final entity in schema.entities.whereType<Index>()) {
    await m.createIndex(entity);
  }
}

Future<({int id, String username})?> _readPersistedUser(
  AppDatabase db,
) async {
  final rows = await db
      .customSelect(
        'SELECT data FROM riverpod_storage WHERE key = ?',
        variables: [Variable.withString(_legacyUserKey)],
      )
      .get();
  if (rows.isEmpty) return null;

  final raw = rows.first.data['data'];
  if (raw is! String) return null;

  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    final id = decoded['id'];
    if (id is! int || id <= 0) return null;
    final username = decoded['username'];
    return (id: id, username: username is String ? username : '');
  } catch (_) {
    return null;
  }
}

Future<_LegacyActions> _readLegacyActions(AppDatabase db) async {
  return (
    progress: await _selectAll(db, 'reading_progress', _progressColumns),
    wantToRead: await _selectAll(db, 'want_to_read', _wantToReadColumns),
    bookmarks: await _selectAll(db, 'bookmarks', _bookmarkColumns),
    annotations: await _selectAll(db, 'annotations', _annotationColumns),
    onDeckRemovals: await _selectAll(
      db,
      'on_deck_removal',
      _onDeckRemovalColumns,
    ),
  );
}

Future<_LegacyExport> _readLegacyExport(
  AppDatabase db,
  _LegacyActions actions,
) async {
  final requestedLibraries = <int>{};
  final requestedSeries = <int>{};
  final requestedVolumes = <int>{};
  final requestedChapters = <int>{};

  void addIds(
    Iterable<Map<String, Object?>> rows,
    List<String> cols,
    Set<int> target,
  ) {
    for (final row in rows) {
      for (final col in cols) {
        if (row[col] case final int id) target.add(id);
      }
    }
  }

  addIds(actions.progress, ['chapter_id'], requestedChapters);
  addIds(actions.progress, ['volume_id'], requestedVolumes);
  addIds(actions.progress, ['series_id'], requestedSeries);
  addIds(actions.progress, ['library_id'], requestedLibraries);
  addIds(actions.wantToRead, ['series_id'], requestedSeries);
  addIds(actions.bookmarks, ['series_id'], requestedSeries);
  addIds(actions.bookmarks, ['volume_id'], requestedVolumes);
  addIds(actions.bookmarks, ['chapter_id'], requestedChapters);
  addIds(actions.annotations, ['series_id'], requestedSeries);
  addIds(actions.annotations, ['volume_id'], requestedVolumes);
  addIds(actions.annotations, ['chapter_id'], requestedChapters);
  addIds(actions.annotations, ['library_id'], requestedLibraries);
  addIds(actions.onDeckRemovals, ['series_id'], requestedSeries);

  final libraries = <int, Map<String, Object?>>{};
  final series = <int, Map<String, Object?>>{};
  final volumes = <int, Map<String, Object?>>{};
  final chapters = <int, Map<String, Object?>>{};
  final triedLibraries = <int>{};
  final triedSeries = <int>{};
  final triedVolumes = <int>{};
  final triedChapters = <int>{};

  bool hasPending() =>
      requestedLibraries.difference(triedLibraries).isNotEmpty ||
      requestedSeries.difference(triedSeries).isNotEmpty ||
      requestedVolumes.difference(triedVolumes).isNotEmpty ||
      requestedChapters.difference(triedChapters).isNotEmpty;

  while (hasPending()) {
    await _loadMissing(
      db,
      'libraries',
      requestedLibraries,
      triedLibraries,
      libraries,
      _libraryColumns,
    );
    await _loadMissing(
      db,
      'series',
      requestedSeries,
      triedSeries,
      series,
      _seriesColumns,
    );
    await _loadMissing(
      db,
      'volumes',
      requestedVolumes,
      triedVolumes,
      volumes,
      _volumeColumns,
    );
    await _loadMissing(
      db,
      'chapters',
      requestedChapters,
      triedChapters,
      chapters,
      _chapterColumns,
    );

    for (final chapter in chapters.values) {
      requestedVolumes.add(chapter['volume_id']! as int);
      requestedSeries.add(chapter['series_id']! as int);
    }
    for (final volume in volumes.values) {
      requestedSeries.add(volume['series_id']! as int);
    }
    for (final item in series.values) {
      requestedLibraries.add(item['library_id']! as int);
    }
  }

  final validSeriesIds = {
    for (final entry in series.entries)
      if (libraries.containsKey(entry.value['library_id'])) entry.key,
  };
  final validVolumeIds = {
    for (final entry in volumes.entries)
      if (validSeriesIds.contains(entry.value['series_id'])) entry.key,
  };
  final validChapterIds = {
    for (final entry in chapters.entries)
      if (validVolumeIds.contains(entry.value['volume_id']) &&
          validSeriesIds.contains(entry.value['series_id']))
        entry.key,
  };
  final validLibraryIds = libraries.keys.toSet();

  bool isValid(
    Map<String, Object?> row,
    String column,
    Set<int> validIds,
  ) => validIds.contains(row[column]);

  final progress = actions.progress
      .where(
        (row) =>
            isValid(row, 'chapter_id', validChapterIds) &&
            isValid(row, 'volume_id', validVolumeIds) &&
            isValid(row, 'series_id', validSeriesIds) &&
            isValid(row, 'library_id', validLibraryIds),
      )
      .toList();
  final wantToRead = actions.wantToRead
      .where((row) => isValid(row, 'series_id', validSeriesIds))
      .toList();
  final bookmarks = actions.bookmarks
      .where(
        (row) =>
            isValid(row, 'series_id', validSeriesIds) &&
            isValid(row, 'volume_id', validVolumeIds) &&
            isValid(row, 'chapter_id', validChapterIds),
      )
      .toList();
  final annotations = actions.annotations
      .where(
        (row) =>
            isValid(row, 'series_id', validSeriesIds) &&
            isValid(row, 'volume_id', validVolumeIds) &&
            isValid(row, 'chapter_id', validChapterIds) &&
            isValid(row, 'library_id', validLibraryIds),
      )
      .toList();
  final onDeckRemovals = actions.onDeckRemovals
      .where((row) => isValid(row, 'series_id', validSeriesIds))
      .toList();

  final copyLibraries = <int>{};
  final copySeries = <int>{};
  final copyVolumes = <int>{};
  final copyChapters = <int>{};

  void addLibrary(Object? id) {
    if (id is int && libraries.containsKey(id)) copyLibraries.add(id);
  }

  void addSeries(Object? id) {
    if (id is int && series.containsKey(id) && copySeries.add(id)) {
      addLibrary(series[id]!['library_id']);
    }
  }

  void addVolume(Object? id) {
    if (id is int && volumes.containsKey(id) && copyVolumes.add(id)) {
      addSeries(volumes[id]!['series_id']);
    }
  }

  void addChapter(Object? id) {
    if (id is int && chapters.containsKey(id) && copyChapters.add(id)) {
      addVolume(chapters[id]!['volume_id']);
      addSeries(chapters[id]!['series_id']);
    }
  }

  for (final row in progress) {
    addChapter(row['chapter_id']);
    addVolume(row['volume_id']);
    addSeries(row['series_id']);
    addLibrary(row['library_id']);
  }
  for (final row in wantToRead) {
    addSeries(row['series_id']);
  }
  for (final row in bookmarks) {
    addSeries(row['series_id']);
    addVolume(row['volume_id']);
    addChapter(row['chapter_id']);
  }
  for (final row in annotations) {
    addSeries(row['series_id']);
    addVolume(row['volume_id']);
    addChapter(row['chapter_id']);
    addLibrary(row['library_id']);
  }
  for (final row in onDeckRemovals) {
    addSeries(row['series_id']);
  }

  return (
    actions: (
      progress: progress,
      wantToRead: wantToRead,
      bookmarks: bookmarks,
      annotations: annotations,
      onDeckRemovals: onDeckRemovals,
    ),
    parents: (
      libraries: {
        for (final id in copyLibraries) id: libraries[id]!,
      },
      series: {
        for (final id in copySeries) id: series[id]!,
      },
      volumes: {
        for (final id in copyVolumes) id: volumes[id]!,
      },
      chapters: {
        for (final id in copyChapters) id: chapters[id]!,
      },
    ),
  );
}

Future<void> _loadMissing(
  AppDatabase db,
  String table,
  Set<int> requested,
  Set<int> tried,
  Map<int, Map<String, Object?>> loaded,
  List<String> columns,
) async {
  final missing = requested.difference(tried).toList();
  if (missing.isEmpty) return;
  tried.addAll(missing);

  for (var offset = 0; offset < missing.length; offset += 500) {
    final end = offset + 500 < missing.length ? offset + 500 : missing.length;
    final chunk = missing.sublist(offset, end);
    final placeholders = List.filled(chunk.length, '?').join(', ');
    final rows = await db
        .customSelect(
          'SELECT ${_quotedColumns(columns)} FROM "$table" '
          'WHERE id IN ($placeholders)',
          variables: [for (final id in chunk) Variable.withInt(id)],
        )
        .get();
    for (final row in rows) {
      loaded[row.read<int>('id')] = Map<String, Object?>.from(row.data);
    }
  }
}

Future<List<Map<String, Object?>>> _selectAll(
  AppDatabase db,
  String table,
  List<String> columns,
) async {
  final rows = await db
      .customSelect(
        'SELECT ${_quotedColumns(columns)} FROM "$table"',
      )
      .get();
  return [for (final row in rows) Map<String, Object?>.from(row.data)];
}

String _quotedColumns(List<String> columns) =>
    columns.map((column) => '"$column"').join(', ');

Future<void> _restoreLegacyData(
  AppDatabase db,
  ({int id, String username}) persistedUser,
  _LegacyParents parents,
  _LegacyActions actions,
) async {
  await _insertRow(db, 'servers', {'id': _legacyServerInstanceId});
  await _insertRow(db, 'users', {
    'server_instance_id': _legacyServerInstanceId,
    'remote_id': persistedUser.id,
    'username': persistedUser.username,
  });
  final accountId =
      (await db.customSelect('SELECT last_insert_rowid() AS id').getSingle())
          .read<int>('id');

  for (final row in parents.libraries.values) {
    await _insertRow(db, 'libraries', {
      ...row,
      'server_instance_id': _legacyServerInstanceId,
    });
  }
  for (final row in parents.series.values) {
    await _insertRow(db, 'series', {
      ...row,
      'server_instance_id': _legacyServerInstanceId,
    });
  }
  for (final row in parents.volumes.values) {
    await _insertRow(db, 'volumes', {
      ...row,
      'server_instance_id': _legacyServerInstanceId,
    });
  }
  for (final row in parents.chapters.values) {
    await _insertRow(db, 'chapters', {
      ...row,
      'server_instance_id': _legacyServerInstanceId,
    });
  }

  for (final row in actions.progress) {
    await _insertRow(db, 'reading_progress', {
      ...row,
      'user_id': accountId,
      'server_instance_id': _legacyServerInstanceId,
    });
  }
  for (final row in actions.wantToRead) {
    await _insertRow(db, 'want_to_read', {
      ...row,
      'user_id': accountId,
      'server_instance_id': _legacyServerInstanceId,
    });
  }
  for (final row in actions.bookmarks) {
    await _insertRow(
      db,
      'bookmarks',
      _withRenamedRemoteId(row, userId: accountId),
    );
  }
  for (final row in actions.annotations) {
    await _insertRow(
      db,
      'annotations',
      _withRenamedRemoteId(row, userId: accountId),
    );
  }
  for (final row in actions.onDeckRemovals) {
    await _insertRow(db, 'on_deck_removal', {
      ...row,
      'user_id': accountId,
      'server_instance_id': _legacyServerInstanceId,
    });
  }
}

Map<String, Object?> _withRenamedRemoteId(
  Map<String, Object?> row, {
  required int userId,
}) {
  final values = Map<String, Object?>.from(row);
  final remoteId = values.remove('server_id');
  values['remote_id'] = remoteId;
  values['user_id'] = userId;
  values['server_instance_id'] = _legacyServerInstanceId;
  return values;
}

Future<void> _insertRow(
  AppDatabase db,
  String table,
  Map<String, Object?> values,
) async {
  final columns = _quotedColumns(values.keys.toList());
  final placeholders = List.filled(values.length, '?').join(', ');
  await db.customStatement(
    'INSERT INTO "$table" ($columns) VALUES ($placeholders)',
    values.values.toList(),
  );
}
