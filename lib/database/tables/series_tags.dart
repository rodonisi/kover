import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';

@TableIndex(
  name: 'series_tags_server_instance_tag_idx',
  columns: {#serverInstanceId, #tagId},
)
class SeriesTags extends Table {
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get seriesMetadataId => integer()();
  IntColumn get tagId => integer()();

  @override
  Set<Column<Object>>? get primaryKey => {
    serverInstanceId,
    seriesMetadataId,
    tagId,
  };

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, series_metadata_id) REFERENCES series_metadata(server_instance_id, id) ON DELETE CASCADE',
    'FOREIGN KEY (server_instance_id, tag_id) REFERENCES tags(server_instance_id, id) ON DELETE CASCADE',
  ];
}
