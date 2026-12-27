import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';

class Collections extends Table {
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
  DateTimeColumn get lastSynced => dateTime()();
  DateTimeColumn get created => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get lastModified =>
      dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column<Object>>? get primaryKey => {serverInstanceId, id};
}
