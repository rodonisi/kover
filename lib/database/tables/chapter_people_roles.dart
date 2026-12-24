import 'package:drift/drift.dart';
import 'package:kover/database/tables/chapters.dart';
import 'package:kover/database/tables/people.dart';
import 'package:kover/models/enums/person_role.dart';

class ChapterPeopleRoles extends Table {
  IntColumn get chapterId => integer().references(
    Chapters,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get personId => integer().references(
    People,
    #id,
    onDelete: .cascade,
  )();
  TextColumn get role => textEnum<PersonRole>()();

  @override
  Set<Column<Object>>? get primaryKey => {chapterId, personId, role};
}
