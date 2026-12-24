import 'package:drift/drift.dart';
import 'package:kover/database/tables/reading_lists.dart';
import 'package:kover/database/tables/users.dart';

class UserReadingLists extends Table {
  IntColumn get userId => integer().references(
    Users,
    #id,
    onDelete: .cascade,
    onUpdate: .cascade,
  )();
  IntColumn get readingListId => integer().references(
    ReadingLists,
    #id,
    onDelete: .cascade,
  )();

  @override
  Set<Column<Object>> get primaryKey => {userId, readingListId};
}
