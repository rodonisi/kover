import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/mapping/dto/user_settings_dto_mappings.dart';

class ServerSettingsSyncOperations {
  final Openapi _client;

  const ServerSettingsSyncOperations({
    required this._client,
  });

  /// Fetch the server settings owned by the current user.
  Future<UserSettingsCompanion> getServerSettings() async {
    final userId = await _currentUserId();
    final res = await _client.apiSettingsGet();

    if (!res.isSuccessful || res.body == null) {
      throw Exception('Failed to load server settings: ${res.error}');
    }

    return res.body!.toUserSettingsCompanion(userId: userId);
  }

  /// Resolve the id of the authenticated user, which owns the settings row.
  Future<int> _currentUserId() async {
    final res = await _client.apiAccountGet();
    final userId = res.body?.id;

    if (!res.isSuccessful || userId == null) {
      throw Exception('Failed to load current user: ${res.error}');
    }

    return userId;
  }
}
