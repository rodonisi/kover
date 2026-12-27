import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';

class CollectionCovers extends Table {
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get collectionId => integer()();
  TextColumn get path => text()();
  DateTimeColumn get lastModified => dateTime()();

  @override
  Set<Column<Object>>? get primaryKey => {serverInstanceId, collectionId};

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, collection_id) REFERENCES collections(server_instance_id, id) ON DELETE CASCADE',
  ];
}
