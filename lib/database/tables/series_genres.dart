import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';

@TableIndex(
  name: 'series_genres_server_instance_genre_idx',
  columns: {#serverInstanceId, #genreId},
)
class SeriesGenres extends Table {
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get seriesMetadataId => integer()();
  IntColumn get genreId => integer()();

  @override
  Set<Column<Object>>? get primaryKey => {
    serverInstanceId,
    seriesMetadataId,
    genreId,
  };

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, series_metadata_id) REFERENCES series_metadata(server_instance_id, id) ON DELETE CASCADE',
    'FOREIGN KEY (server_instance_id, genre_id) REFERENCES genres(server_instance_id, id) ON DELETE CASCADE',
  ];
}
