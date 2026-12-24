import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/tables/user_settings.dart';

part 'user_settings_dao.g.dart';

@DriftAccessor(tables: [UserSettings])
class UserSettingsDao extends DatabaseAccessor<AppDatabase>
    with _$UserSettingsDaoMixin {
  UserSettingsDao(super.attachedDatabase);

  /// Watch the server version stored for [userId].
  Stream<String?> watchServerVersion({required int userId}) {
    return (select(userSettings)..where((row) => row.userId.equals(userId)))
        .map((row) => row.installVersion)
        .watchSingleOrNull();
  }

  /// Insert or update the user settings in the database.
  Future<void> upsertUserSettings(
    UserSettingsCompanion companion,
  ) async {
    await into(userSettings).insertOnConflictUpdate(companion);
  }
}
