import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';

@TableIndex(
  name: 'chapter_genres_server_instance_genre_idx',
  columns: {#serverInstanceId, #genreId},
)
class ChapterGenres extends Table {
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get chapterId => integer()();
  IntColumn get genreId => integer()();

  @override
  Set<Column<Object>>? get primaryKey => {
    serverInstanceId,
    chapterId,
    genreId,
  };

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, chapter_id) REFERENCES chapters(server_instance_id, id) ON DELETE CASCADE',
    'FOREIGN KEY (server_instance_id, genre_id) REFERENCES genres(server_instance_id, id) ON DELETE CASCADE',
  ];
}
