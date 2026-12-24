import 'package:drift/drift.dart';
import 'package:kover/database/tables/people.dart';
import 'package:kover/database/tables/smart_filters.dart';

class SmartFilterPerson extends Table {
  IntColumn get smartFilterId => integer().references(
    SmartFilters,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get personId => integer().references(
    People,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>>? get primaryKey => {smartFilterId, personId};
}
