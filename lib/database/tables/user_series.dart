import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';
import 'package:kover/database/tables/users.dart';

@TableIndex(
  name: 'user_series_server_instance_series_idx',
  columns: {#serverInstanceId, #seriesId},
)
class UserSeries extends Table {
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
  IntColumn get seriesId => integer()();
  DateTimeColumn get lastSynced => dateTime().nullable()();
  DateTimeColumn get remoteLastRead => dateTime().nullable()();
  BoolColumn get isRecentlyAdded =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get isRecentlyUpdated =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {
    userId,
    serverInstanceId,
    seriesId,
  };

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, series_id) REFERENCES series(server_instance_id, id) ON DELETE CASCADE',
  ];
}
