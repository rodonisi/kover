import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';

class ChapterCovers extends Table {
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get chapterId => integer()();
  TextColumn get path => text()();
  DateTimeColumn get lastModified => dateTime()();

  @override
  Set<Column<Object>>? get primaryKey => {serverInstanceId, chapterId};

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, chapter_id) REFERENCES chapters(server_instance_id, id) ON DELETE CASCADE',
  ];
}
