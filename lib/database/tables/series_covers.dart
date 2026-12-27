import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';

class SeriesCovers extends Table {
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get seriesId => integer()();
  TextColumn get path => text()();
  DateTimeColumn get lastModified => dateTime()();

  @override
  Set<Column<Object>>? get primaryKey => {serverInstanceId, seriesId};

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, series_id) REFERENCES series(server_instance_id, id) ON DELETE CASCADE',
  ];
}
