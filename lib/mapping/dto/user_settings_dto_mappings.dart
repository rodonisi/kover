import 'package:drift/drift.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/utils/constants/data_constants.dart';

extension UserSettingDtoMappings on ServerSettingDto {
  UserSettingsCompanion toUserSettingsCompanion({required int userId}) {
    return UserSettingsCompanion(
      userId: Value(userId),
      installVersion: Value.absentIfNull(installVersion),
      onDeckProgressDays: Value(
        onDeckProgressDays ?? DataConstants.onDeckProgressDays,
      ),
      onDeckUpdateDays: Value(
        onDeckUpdateDays ?? DataConstants.onDeckUpdateDays,
      ),
    );
  }
}
