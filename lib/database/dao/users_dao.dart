import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/tables/users.dart';

part 'users_dao.g.dart';

@DriftAccessor(tables: [Users])
class UsersDao extends DatabaseAccessor<AppDatabase> with _$UsersDaoMixin {
  UsersDao(super.attachedDatabase);

  /// Watch the user with [id].
  Stream<User?> watchUser(int id) {
    return (select(
      users,
    )..where((row) => row.id.equals(id))).watchSingleOrNull();
  }

  /// Watch all users ordered by username.
  Stream<List<User>> watchUsers() {
    final query = select(users)
      ..orderBy([(row) => OrderingTerm.asc(row.username)]);
    return query.watch();
  }

  /// Insert or update [user].
  Future<void> upsertUser(UsersCompanion user) async {
    await into(users).insertOnConflictUpdate(user);
  }
}
