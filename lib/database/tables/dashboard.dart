import 'package:drift/drift.dart';
import 'package:kover/database/tables/smart_filters.dart';
import 'package:kover/database/tables/users.dart';
import 'package:kover/models/enums/dashboard_stream_type.dart';

@TableIndex(
  name: 'dashboard_smart_filter_idx',
  columns: {#smartFilterId},
)
class Dashboard extends Table {
  IntColumn get userId => integer().references(
    Users,
    #id,
    onDelete: .cascade,
    onUpdate: .cascade,
  )();
  IntColumn get id => integer()();
  TextColumn get name => text().nullable()();
  IntColumn get order => integer()();
  BoolColumn get visible => boolean()();
  TextColumn get type => textEnum<DashboardSectionType>()();
  IntColumn get smartFilterId => integer().nullable().references(
    SmartFilters,
    #id,
    onDelete: .cascade,
  )();

  @override
  Set<Column<Object>>? get primaryKey => {userId, id};
}
