import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';
import 'package:kover/database/tables/users.dart';

@DataClassName('BookmarkData')
@TableIndex(
  name: 'bookmarks_server_instance_series_idx',
  columns: {#serverInstanceId, #seriesId},
)
@TableIndex(
  name: 'bookmarks_server_instance_volume_idx',
  columns: {#serverInstanceId, #volumeId},
)
@TableIndex(
  name: 'bookmarks_server_instance_chapter_idx',
  columns: {#serverInstanceId, #chapterId},
)
class Bookmarks extends Table {
  IntColumn get id => integer().autoIncrement()();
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
  IntColumn get remoteId => integer().nullable()();
  IntColumn get seriesId => integer()();
  IntColumn get volumeId => integer()();
  IntColumn get chapterId => integer()();
  IntColumn get page => integer()();
  IntColumn get imageOffset => integer().withDefault(const Constant(0))();
  TextColumn get xPath => text().nullable()();
  DateTimeColumn get created => dateTime().withDefault(currentDateAndTime)();
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();
  BoolColumn get removed => boolean().withDefault(const Constant(false))();

  @override
  List<Set<Column<Object>>>? get uniqueKeys => [
    {userId, serverInstanceId, chapterId, page, xPath, imageOffset},
  ];

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, series_id) REFERENCES series(server_instance_id, id) ON DELETE CASCADE',
    'FOREIGN KEY (server_instance_id, volume_id) REFERENCES volumes(server_instance_id, id) ON DELETE CASCADE',
    'FOREIGN KEY (server_instance_id, chapter_id) REFERENCES chapters(server_instance_id, id) ON DELETE CASCADE',
  ];
}
