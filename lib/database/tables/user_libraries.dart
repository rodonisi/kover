import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';
import 'package:kover/database/tables/users.dart';

@TableIndex(
  name: 'user_libraries_server_instance_library_idx',
  columns: {#serverInstanceId, #libraryId},
)
class UserLibraries extends Table {
  IntColumn get userId => integer().references(
    Users,
    #id,
    onDelete: KeyAction.cascade,
    onUpdate: KeyAction.cascade,
  )();
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: KeyAction.cascade,
  )();
  IntColumn get libraryId => integer()();

  @override
  Set<Column<Object>> get primaryKey => {
    userId,
    serverInstanceId,
    libraryId,
  };

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, library_id) REFERENCES libraries(server_instance_id, id) ON DELETE CASCADE',
  ];
}
