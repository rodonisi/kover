import 'package:kover/database/app_database.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/sync/server_settings_sync_operations.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'server_settings_repository.g.dart';

@Riverpod(keepAlive: true)
ServerSettingsRepository serverSettingsRepository(Ref ref) {
  final db = ref.watch(databaseProvider);
  final restClient = ref.watch(restClientProvider);
  final userId = ref.watch(activeLocalUserIdProvider);
  if (userId == null) throw NoCredentialsException();
  final client = ServerSettingsSyncOperations(
    client: restClient,
    userId: userId,
  );

  return ServerSettingsRepository(db: db, client: client, userId: userId);
}

class ServerSettingsRepository({
  required final AppDatabase _db,
  required final ServerSettingsSyncOperations _client,
  required final int _userId,
}) {
  /// Watch the server version stored for the active account.
  Stream<String?> watchServerVersion() {
    return _db.userSettingsDao.watchServerVersion(userId: _userId);
  }

  /// Fetch the user settings from the server and store them in the database
  Future<void> refreshServerSettings() async {
    final settingsCompanion = await _client.getServerSettings();
    await _db.userSettingsDao.upsertUserSettings(settingsCompanion);
  }
}
