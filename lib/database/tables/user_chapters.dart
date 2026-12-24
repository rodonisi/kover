// IntColumn get remotePagesRead => integer().nullable()();
// DateTimeColumn get remoteLastRead => dateTime().nullable()();
//
import 'package:drift/drift.dart';
import 'package:kover/database/tables/chapters.dart';
import 'package:kover/database/tables/users.dart';

class UserChapters extends Table {
  IntColumn get userId => integer().references(
    Users,
    #id,
    onDelete: .cascade,
    onUpdate: .cascade,
  )();
  IntColumn get chapterId =>
      integer().references(Chapters, #id, onDelete: .cascade)();

  IntColumn get remotePagesRead => integer().nullable()();
  DateTimeColumn get remoteLastRead => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {userId, chapterId};
}
