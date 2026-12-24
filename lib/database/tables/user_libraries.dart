import 'package:drift/drift.dart';
import 'package:kover/database/tables/libraries.dart';
import 'package:kover/database/tables/users.dart';

class UserLibraries extends Table {
  IntColumn get userId => integer().references(
    Users,
    #id,
    onDelete: KeyAction.cascade,
    onUpdate: KeyAction.cascade,
  )();
  IntColumn get libraryId =>
      integer().references(Libraries, #id, onDelete: KeyAction.cascade)();

  @override
  Set<Column<Object>> get primaryKey => {userId, libraryId};
}
