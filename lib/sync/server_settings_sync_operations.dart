import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/mapping/dto/user_settings_dto_mappings.dart';

class const ServerSettingsSyncOperations({
  required final Openapi _client,
  required final int _userId,
}) {
  /// Fetch the server settings owned by the active local account.
  Future<UserSettingsCompanion> getServerSettings() async {
    final res = await _client.apiSettingsGet();

    if (!res.isSuccessful || res.body == null) {
      throw Exception('Failed to load server settings: ${res.error}');
    }

    return res.body!.toUserSettingsCompanion(userId: _userId);
  }
}
