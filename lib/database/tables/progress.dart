import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';
import 'package:kover/database/tables/users.dart';

@DataClassName('ReadingProgressData')
@TableIndex(
  name: 'reading_progress_server_instance_chapter_idx',
  columns: {#serverInstanceId, #chapterId},
)
@TableIndex(
  name: 'reading_progress_server_instance_volume_idx',
  columns: {#serverInstanceId, #volumeId},
)
@TableIndex(
  name: 'reading_progress_server_instance_series_idx',
  columns: {#serverInstanceId, #seriesId},
)
@TableIndex(
  name: 'reading_progress_server_instance_library_idx',
  columns: {#serverInstanceId, #libraryId},
)
class ReadingProgress extends Table {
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
  IntColumn get volumeId => integer()();
  IntColumn get seriesId => integer()();
  IntColumn get libraryId => integer()();
  IntColumn get pagesRead => integer().withDefault(const Constant(0))();
  TextColumn get bookScrollId => text().nullable()();
  IntColumn get totalReads => integer().withDefault(const Constant(0))();

  DateTimeColumn get created => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get lastModified =>
      dateTime().withDefault(currentDateAndTime)();

  /// Whether the entry has been modified locally
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>>? get primaryKey => {
    userId,
    serverInstanceId,
    chapterId,
  };

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, chapter_id) REFERENCES chapters(server_instance_id, id) ON DELETE CASCADE',
    'FOREIGN KEY (server_instance_id, volume_id) REFERENCES volumes(server_instance_id, id) ON DELETE CASCADE',
    'FOREIGN KEY (server_instance_id, series_id) REFERENCES series(server_instance_id, id) ON DELETE CASCADE',
    'FOREIGN KEY (server_instance_id, library_id) REFERENCES libraries(server_instance_id, id) ON DELETE CASCADE',
  ];
}
