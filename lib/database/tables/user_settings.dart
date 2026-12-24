import 'package:drift/drift.dart';
import 'package:kover/database/tables/users.dart';
import 'package:kover/utils/constants/data_constants.dart';

class UserSettings extends Table {
  IntColumn get userId => integer().references(
    Users,
    #id,
    onDelete: .cascade,
    onUpdate: .cascade,
  )();
  TextColumn get installVersion => text().nullable()();
  IntColumn get onDeckProgressDays => integer().withDefault(
    const Constant(DataConstants.onDeckProgressDays),
  )();
  IntColumn get onDeckUpdateDays => integer().withDefault(
    const Constant(DataConstants.onDeckUpdateDays),
  )();

  @override
  Set<Column<Object>> get primaryKey => {userId};
}
