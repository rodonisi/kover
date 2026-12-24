import 'package:drift/drift.dart';
import 'package:kover/database/tables/chapters.dart';
import 'package:kover/database/tables/genres.dart';

class ChapterGenres extends Table {
  IntColumn get chapterId => integer().references(
    Chapters,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get genreId => integer().references(
    Genres,
    #id,
    onDelete: .cascade,
  )();

  @override
  Set<Column<Object>>? get primaryKey => {chapterId, genreId};
}
