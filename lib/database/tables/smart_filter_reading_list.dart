import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';
import 'package:kover/database/tables/smart_filters.dart';
import 'package:kover/database/tables/users.dart';

@TableIndex(
  name: 'smart_filter_reading_list_server_instance_list_idx',
  columns: {#serverInstanceId, #readingListId},
)
@TableIndex(
  name: 'smart_filter_reading_list_smart_filter_idx',
  columns: {#smartFilterId},
)
class SmartFilterReadingList extends Table {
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
  IntColumn get readingListId => integer()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>>? get primaryKey => {
    userId,
    serverInstanceId,
    smartFilterId,
    readingListId,
  };

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, reading_list_id) REFERENCES reading_lists(server_instance_id, id) ON DELETE CASCADE',
  ];
}
