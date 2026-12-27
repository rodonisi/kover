import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';
import 'package:kover/database/tables/users.dart';

@TableIndex(
  name: 'user_reading_lists_server_instance_list_idx',
  columns: {#serverInstanceId, #readingListId},
)
class UserReadingLists extends Table {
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
  IntColumn get readingListId => integer()();

  @override
  Set<Column<Object>> get primaryKey => {
    userId,
    serverInstanceId,
    readingListId,
  };

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, reading_list_id) REFERENCES reading_lists(server_instance_id, id) ON DELETE CASCADE',
  ];
}
