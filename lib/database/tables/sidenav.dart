import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';
import 'package:kover/database/tables/users.dart';
import 'package:kover/models/enums/sidenav_stream_type.dart';

@TableIndex(
  name: 'sidenav_server_instance_library_idx',
  columns: {#serverInstanceId, #libraryId},
)
class Sidenav extends Table {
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
  IntColumn get id => integer()();
  TextColumn get name => text().nullable()();
  IntColumn get order => integer()();
  BoolColumn get visible => boolean()();
  TextColumn get streamType => textEnum<SidenavStreamType>()();
  IntColumn get libraryId => integer().nullable()();

  @override
  Set<Column<Object>>? get primaryKey => {
    userId,
    serverInstanceId,
    id,
  };

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, library_id) REFERENCES libraries(server_instance_id, id) ON DELETE CASCADE',
  ];
}
