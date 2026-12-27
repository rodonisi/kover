import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/tables/servers.dart';
import 'package:kover/database/tables/users.dart';

part 'users_dao.g.dart';

@DriftAccessor(tables: [Users, Servers])
class UsersDao extends DatabaseAccessor<AppDatabase> with _$UsersDaoMixin {
  UsersDao(super.attachedDatabase);

  /// Read the server with [id].
  Future<Server?> getServer(int id) {
    return (select(
      servers,
    )..where((row) => row.id.equals(id))).getSingleOrNull();
  }

  /// Read all servers ordered by local id.
  Future<List<Server>> getServers() {
    final query = select(servers)..orderBy([(row) => OrderingTerm.asc(row.id)]);
    return query.get();
  }

  /// Read all local accounts ordered by local id.
  Future<List<User>> getUsers() {
    final query = select(users)..orderBy([(row) => OrderingTerm.asc(row.id)]);
    return query.get();
  }

  /// Insert a server identity row with an explicit local id.
  Future<void> insertServer(ServersCompanion server) async {
    await into(servers).insert(server);
  }

  /// Update the mutable identity fields of the server with [id].
  Future<void> updateServer(int id, ServersCompanion server) async {
    await (update(servers)..where((row) => row.id.equals(id))).write(server);
  }

  /// Delete the server with [id]. Cascades to its accounts and scoped rows.
  Future<void> deleteServer(int id) async {
    await (delete(servers)..where((row) => row.id.equals(id))).go();
  }

  /// Insert a local account row with an explicit local id.
  Future<void> insertUser(UsersCompanion user) async {
    await into(users).insert(user);
  }

  /// Update the mutable identity fields of the local account with [id].
  Future<void> updateUser(int id, UsersCompanion user) async {
    await (update(users)..where((row) => row.id.equals(id))).write(user);
  }

  /// Delete the local account with [id].
  Future<void> deleteUser(int id) async {
    await (delete(users)..where((row) => row.id.equals(id))).go();
  }
}
