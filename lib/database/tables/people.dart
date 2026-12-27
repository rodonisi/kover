import 'package:drift/drift.dart';
import 'package:kover/database/converters/string_list_converter.dart';
import 'package:kover/database/tables/servers.dart';

class People extends Table {
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get id => integer()();
  TextColumn get name => text()();
  TextColumn get description => text().nullable()();
  TextColumn get aliases =>
      text().map(const StringListConverter()).nullable()();

  @override
  Set<Column<Object>>? get primaryKey => {serverInstanceId, id};
}
