import 'package:drift/drift.dart';
import 'package:kover/database/tables/series.dart';
import 'package:kover/database/tables/users.dart';

class OnDeckRemoval extends Table {
  IntColumn get userId => integer().references(
    Users,
    #id,
    onDelete: .cascade,
    onUpdate: .cascade,
  )();
  IntColumn get seriesId => integer().references(
    Series,
    #id,
    onDelete: .cascade,
  )();
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();
  DateTimeColumn get created => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column<Object>>? get primaryKey => {userId, seriesId};
}
