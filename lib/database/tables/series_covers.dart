import 'package:drift/drift.dart';
import 'package:kover/database/tables/series.dart';

class SeriesCovers extends Table {
  IntColumn get seriesId => integer().references(
    Series,
    #id,
    onDelete: .cascade,
  )();
  TextColumn get path => text()();
  DateTimeColumn get lastModified => dateTime()();

  @override
  Set<Column<Object>>? get primaryKey => {seriesId};
}
