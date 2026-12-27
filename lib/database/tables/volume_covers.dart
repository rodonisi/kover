import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';

class VolumeCovers extends Table {
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get volumeId => integer()();
  TextColumn get path => text()();
  DateTimeColumn get lastModified => dateTime()();

  @override
  Set<Column<Object>>? get primaryKey => {serverInstanceId, volumeId};

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, volume_id) REFERENCES volumes(server_instance_id, id) ON DELETE CASCADE',
  ];
}
