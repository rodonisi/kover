import 'package:drift/drift.dart';
import 'package:kover/database/tables/chapters.dart';
import 'package:kover/database/tables/libraries.dart';
import 'package:kover/database/tables/series.dart';
import 'package:kover/database/tables/users.dart';
import 'package:kover/database/tables/volumes.dart';

@DataClassName('ReadingProgressData')
class ReadingProgress extends Table {
  IntColumn get userId => integer().references(
    Users,
    #id,
    onDelete: .cascade,
    onUpdate: .cascade,
  )();
  IntColumn get chapterId => integer().references(
    Chapters,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get volumeId => integer().references(
    Volumes,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get seriesId => integer().references(
    Series,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get libraryId => integer().references(
    Libraries,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get pagesRead => integer().withDefault(const Constant(0))();
  TextColumn get bookScrollId => text().nullable()();
  IntColumn get totalReads => integer().withDefault(const Constant(0))();

  DateTimeColumn get created => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get lastModified =>
      dateTime().withDefault(currentDateAndTime)();

  /// Whether the entry has been modified locally
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>>? get primaryKey => {userId, chapterId};
}
