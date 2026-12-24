import 'package:drift/drift.dart';
import 'package:kover/database/tables/series.dart';
import 'package:kover/database/tables/users.dart';

class UserSeries extends Table {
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
  DateTimeColumn get lastSynced => dateTime().nullable()();
  DateTimeColumn get remoteLastRead => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {userId, seriesId};
}
