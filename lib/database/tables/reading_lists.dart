import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';

class ReadingLists extends Table {
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get id => integer()();
  TextColumn get title => text()();
  TextColumn get summary => text().nullable()();
  TextColumn get owner => text()();
  BoolColumn get promoted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get lastSyncCheck => dateTime().nullable()();
  DateTimeColumn get lastSynced => dateTime().nullable()();

  DateTimeColumn get created => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get lastModified =>
      dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column<Object>>? get primaryKey => {serverInstanceId, id};
}

@TableIndex(
  name: 'reading_lists_chapters_server_instance_chapter_idx',
  columns: {#serverInstanceId, #chapterId},
)
class ReadingListsChapters extends Table {
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get readingListId => integer()();
  IntColumn get chapterId => integer()();
  IntColumn get order => integer()();

  @override
  Set<Column<Object>>? get primaryKey => {
    serverInstanceId,
    readingListId,
    chapterId,
  };

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, reading_list_id) REFERENCES reading_lists(server_instance_id, id) ON DELETE CASCADE',
    'FOREIGN KEY (server_instance_id, chapter_id) REFERENCES chapters(server_instance_id, id) ON DELETE CASCADE',
  ];
}

class ReadingListCovers extends Table {
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get readingListId => integer()();
  TextColumn get path => text()();
  DateTimeColumn get lastModified => dateTime()();

  @override
  Set<Column<Object>>? get primaryKey => {serverInstanceId, readingListId};

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, reading_list_id) REFERENCES reading_lists(server_instance_id, id) ON DELETE CASCADE',
  ];
}
