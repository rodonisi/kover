import 'package:drift/drift.dart';
import 'package:kover/database/tables/reading_lists.dart';
import 'package:kover/database/tables/smart_filters.dart';

class SmartFilterReadingList extends Table {
  IntColumn get smartFilterId => integer().references(
    SmartFilters,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get readingListId => integer().references(
    ReadingLists,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>>? get primaryKey => {smartFilterId, readingListId};
}
