import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';

@TableIndex(
  name: 'volumes_server_instance_series_idx',
  columns: {#serverInstanceId, #seriesId},
)
class Volumes extends Table {
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get id => integer()();
  IntColumn get seriesId => integer()();
  RealColumn get minNumber => real()();
  RealColumn get maxNumber => real()();
  TextColumn get name => text().nullable()();
  IntColumn get wordCount => integer().withDefault(const Constant(0))();
  IntColumn get pages => integer()();
  IntColumn get minHoursToRead => integer().nullable()();
  IntColumn get maxHoursToRead => integer().nullable()();
  RealColumn get avgHoursToRead => real().nullable()();

  DateTimeColumn get created => dateTime()();
  DateTimeColumn get lastModified => dateTime()();

  @override
  Set<Column<Object>>? get primaryKey => {serverInstanceId, id};

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, series_id) REFERENCES series(server_instance_id, id) ON DELETE CASCADE',
  ];
}
