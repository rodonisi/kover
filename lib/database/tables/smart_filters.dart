import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';
import 'package:kover/database/tables/users.dart';
import 'package:kover/models/enums/filter_type.dart';

@TableIndex(
  name: 'smart_filters_server_instance_idx',
  columns: {#serverInstanceId},
)
class SmartFilters extends Table {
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
  IntColumn get remoteId => integer()();
  TextColumn get name => text().nullable()();
  TextColumn get filter => text().nullable()();
  IntColumn get type => intEnum<FilterType>()();

  DateTimeColumn get lastModified =>
      dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get created => dateTime().withDefault(currentDateAndTime)();

  @override
  List<Set<Column<Object>>>? get uniqueKeys => [
    {userId, serverInstanceId, remoteId},
  ];
}
