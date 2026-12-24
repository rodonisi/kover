import 'package:drift/drift.dart';
import 'package:kover/database/tables/collections.dart';
import 'package:kover/database/tables/users.dart';

class UserCollections extends Table {
  IntColumn get userId => integer().references(
    Users,
    #id,
    onDelete: KeyAction.cascade,
    onUpdate: KeyAction.cascade,
  )();
  IntColumn get collectionId =>
      integer().references(Collections, #id, onDelete: KeyAction.cascade)();

  @override
  Set<Column<Object>> get primaryKey => {userId, collectionId};
}
