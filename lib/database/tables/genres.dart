import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';

class Genres extends Table {
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get id => integer()();
  TextColumn get label => text()();

  @override
  Set<Column<Object>>? get primaryKey => {serverInstanceId, id};
}
