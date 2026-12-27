import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';
import 'package:kover/database/tables/smart_filters.dart';
import 'package:kover/database/tables/users.dart';

@TableIndex(
  name: 'smart_filter_series_server_instance_series_idx',
  columns: {#serverInstanceId, #seriesId},
)
@TableIndex(
  name: 'smart_filter_series_smart_filter_idx',
  columns: {#smartFilterId},
)
class SmartFilterSeries extends Table {
  IntColumn get userId => integer().references(
    Users,
    #id,
    onDelete: .cascade,
    onUpdate: .cascade,
  )();
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get smartFilterId => integer().references(
    SmartFilters,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get seriesId => integer()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>>? get primaryKey => {
    userId,
    serverInstanceId,
    smartFilterId,
    seriesId,
  };

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, series_id) REFERENCES series(server_instance_id, id) ON DELETE CASCADE',
  ];
}
