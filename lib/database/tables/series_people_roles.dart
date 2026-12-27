import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';
import 'package:kover/models/enums/person_role.dart';

@TableIndex(
  name: 'series_people_roles_server_instance_person_idx',
  columns: {#serverInstanceId, #personId},
)
class SeriesPeopleRoles extends Table {
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get seriesMetadataId => integer()();
  IntColumn get personId => integer()();
  TextColumn get role => textEnum<PersonRole>()();

  @override
  Set<Column<Object>>? get primaryKey => {
    serverInstanceId,
    seriesMetadataId,
    personId,
    role,
  };

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, series_metadata_id) REFERENCES series_metadata(server_instance_id, id) ON DELETE CASCADE',
    'FOREIGN KEY (server_instance_id, person_id) REFERENCES people(server_instance_id, id) ON DELETE CASCADE',
  ];
}
