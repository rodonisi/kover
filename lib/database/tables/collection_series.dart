import 'package:drift/drift.dart';
import 'package:kover/database/tables/collections.dart';
import 'package:kover/database/tables/series.dart';

class CollectionSeries extends Table {
  IntColumn get collectionId => integer().references(
    Collections,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get seriesId => integer().references(
    Series,
    #id,
    onDelete: .cascade,
  )();

  @override
  Set<Column<Object>>? get primaryKey => {collectionId, seriesId};
}
