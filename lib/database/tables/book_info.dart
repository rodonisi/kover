import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';

class BookChaptersTable extends Table {
  @override
  String get tableName => 'book_chapters';

  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get chapterId => integer()();
  TextColumn get title => text()();
  IntColumn get page => integer()();
  IntColumn get parentPage => integer().nullable()();

  @override
  Set<Column<Object>>? get primaryKey => {
    serverInstanceId,
    chapterId,
    page,
    title,
  };

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, chapter_id) REFERENCES chapters(server_instance_id, id) ON DELETE CASCADE',
  ];
}
