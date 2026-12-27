import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';

@TableIndex(
  name: 'collection_series_server_instance_series_idx',
  columns: {#serverInstanceId, #seriesId},
)
class CollectionSeries extends Table {
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get collectionId => integer()();
  IntColumn get seriesId => integer()();

  @override
  Set<Column<Object>>? get primaryKey => {
    serverInstanceId,
    collectionId,
    seriesId,
  };

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, collection_id) REFERENCES collections(server_instance_id, id) ON DELETE CASCADE',
    'FOREIGN KEY (server_instance_id, series_id) REFERENCES series(server_instance_id, id) ON DELETE CASCADE',
  ];
}
