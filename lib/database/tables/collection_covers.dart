import 'package:drift/drift.dart';
import 'package:kover/database/tables/collections.dart';

class CollectionCovers extends Table {
  IntColumn get collectionId => integer().references(
    Collections,
    #id,
    onDelete: .cascade,
  )();
  TextColumn get path => text()();
  DateTimeColumn get lastModified => dateTime()();

  @override
  Set<Column<Object>>? get primaryKey => {collectionId};
}
