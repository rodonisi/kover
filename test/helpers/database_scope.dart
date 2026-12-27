import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';

/// Shared scope ids used by data-layer tests.
const testServerInstanceId = 1;
const testUserId = 1;
const testRemoteUserId = 1;

/// Seeds the local server and account rows required by scoped foreign keys.
Future<void> seedScope(
  AppDatabase db, {
  int serverInstanceId = testServerInstanceId,
  int userId = testUserId,
  int remoteUserId = testRemoteUserId,
  String username = 'user',
}) async {
  await db
      .into(db.servers)
      .insert(
        ServersCompanion.insert(
          id: Value(serverInstanceId),
          name: Value('server-$serverInstanceId'),
        ),
        mode: InsertMode.insertOrIgnore,
      );
  await db
      .into(db.users)
      .insert(
        UsersCompanion.insert(
          id: Value(userId),
          serverInstanceId: serverInstanceId,
          remoteId: remoteUserId,
          username: username,
        ),
        mode: InsertMode.insertOrIgnore,
      );
}
