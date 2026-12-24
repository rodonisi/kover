import 'package:drift/drift.dart';
import 'package:kover/database/tables/users.dart';

class HighlightSlots extends Table {
  IntColumn get userId => integer().references(
    Users,
    #id,
    onDelete: .cascade,
    onUpdate: .cascade,
  )();
  IntColumn get slotNumber => integer()();
  IntColumn get red => integer().nullable()();
  IntColumn get green => integer().nullable()();
  IntColumn get blue => integer().nullable()();
  RealColumn get alpha => real().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {userId, slotNumber};
}
