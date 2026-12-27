import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';

class Users extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get remoteId => integer()();
  TextColumn get username => text()();
  DateTimeColumn get created => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get lastModified =>
      dateTime().withDefault(currentDateAndTime)();

  @override
  List<Set<Column<Object>>>? get uniqueKeys => [
    {serverInstanceId, remoteId},
  ];
}
