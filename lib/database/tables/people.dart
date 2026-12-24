import 'package:drift/drift.dart';
import 'package:kover/database/converters/string_list_converter.dart';

class People extends Table {
  IntColumn get id => integer()();
  TextColumn get name => text()();
  TextColumn get description => text().nullable()();
  TextColumn get aliases =>
      text().map(const StringListConverter()).nullable()();

  @override
  Set<Column<Object>>? get primaryKey => {id};
}
