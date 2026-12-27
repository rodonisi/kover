import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';
import 'package:kover/database/tables/users.dart';

@TableIndex(
  name: 'user_collections_server_instance_collection_idx',
  columns: {#serverInstanceId, #collectionId},
)
class UserCollections extends Table {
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
  IntColumn get collectionId => integer()();

  @override
  Set<Column<Object>> get primaryKey => {
    userId,
    serverInstanceId,
    collectionId,
  };

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, collection_id) REFERENCES collections(server_instance_id, id) ON DELETE CASCADE',
  ];
}
