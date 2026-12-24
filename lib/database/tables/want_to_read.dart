import 'package:drift/drift.dart';
import 'package:kover/database/tables/series.dart';
import 'package:kover/database/tables/users.dart';

class WantToRead extends Table {
  IntColumn get userId => integer().references(
    Users,
    #id,
    onDelete: .cascade,
    onUpdate: .cascade,
  )();
  IntColumn get seriesId => integer().references(
    Series,
    #id,
    onDelete: .cascade,
  )();

  BoolColumn get isWantToRead => boolean().withDefault(const Constant(true))();
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>>? get primaryKey => {userId, seriesId};
}
