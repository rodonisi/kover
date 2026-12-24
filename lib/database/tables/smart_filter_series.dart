import 'package:drift/drift.dart';
import 'package:kover/database/tables/series.dart';
import 'package:kover/database/tables/smart_filters.dart';

class SmartFilterSeries extends Table {
  IntColumn get smartFilterId => integer().references(
    SmartFilters,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get seriesId => integer().references(
    Series,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>>? get primaryKey => {smartFilterId, seriesId};
}
