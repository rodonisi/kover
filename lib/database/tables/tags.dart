import 'package:drift/drift.dart';

class Tags extends Table {
  IntColumn get id => integer()();
  TextColumn get label => text()();

  @override
  Set<Column<Object>>? get primaryKey => {id};
}
