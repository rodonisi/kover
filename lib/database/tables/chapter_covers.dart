import 'package:drift/drift.dart';
import 'package:kover/database/tables/chapters.dart';

class ChapterCovers extends Table {
  IntColumn get chapterId => integer().references(
    Chapters,
    #id,
    onDelete: .cascade,
  )();
  TextColumn get path => text()();
  DateTimeColumn get lastModified => dateTime()();

  @override
  Set<Column<Object>>? get primaryKey => {chapterId};
}
