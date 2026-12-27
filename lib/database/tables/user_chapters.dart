import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';
import 'package:kover/database/tables/users.dart';

@TableIndex(
  name: 'user_chapters_server_instance_chapter_idx',
  columns: {#serverInstanceId, #chapterId},
)
class UserChapters extends Table {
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
  IntColumn get chapterId => integer()();
  IntColumn get remotePagesRead => integer().nullable()();
  DateTimeColumn get remoteLastRead => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {
    userId,
    serverInstanceId,
    chapterId,
  };

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, chapter_id) REFERENCES chapters(server_instance_id, id) ON DELETE CASCADE',
  ];
}
