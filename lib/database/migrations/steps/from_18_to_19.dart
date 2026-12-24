import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/app_database.steps.dart';

Future<void> migrateFrom18To19(
  AppDatabase db,
  Migrator m,
  Schema19 schema,
) async {
  final persistedUser = await _readPersistedUser(db);
  final ownerId = persistedUser?.id ?? -1;

  await m.createTable(schema.users);
  await db.users.insertOnConflictUpdate(
    UsersCompanion.insert(
      username: persistedUser?.username ?? '',
      id: Value(ownerId),
    ),
  );

  await m.createTable(schema.userLibraries);
  await m.createTable(schema.userSeries);
  await m.createTable(schema.userChapters);
  await m.createTable(schema.userCollections);
  await m.createTable(schema.userReadingLists);
}

Future<({int id, String username})?> _readPersistedUser(
  AppDatabase db,
) async {
  final rows = await db
      .customSelect(
        "SELECT data FROM riverpod_storage WHERE key = 'CurrentUser'",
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
