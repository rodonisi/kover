import 'package:drift/drift.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/credential_model.dart';
import 'package:kover/models/user_model.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/sync/users_sync_operations.dart';
import 'package:kover/utils/http_client/chopper_client.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'users_repository.g.dart';

@Riverpod(keepAlive: true)
UsersRepository usersRepository(Ref ref) {
  final db = ref.watch(databaseProvider);
  return UsersRepository(db: db);
}

class const UsersRepository({required final AppDatabase _db}) {
  /// Watch the user with [id].
  Stream<UserModel?> watchUser(int id) {
    return _db.usersDao
        .watchUser(id)
        .map(
          (user) => user == null ? null : UserModel.fromDatabaseModel(user),
        );
  }

  /// Watch all saved users ordered by username.
  Stream<List<UserModel>> watchUsers() {
    return _db.usersDao.watchUsers().map(
      (users) => users.map(UserModel.fromDatabaseModel).toList(),
    );
  }

  /// Insert or update [user].
  Future<void> upsertUser(UserModel user) async {
    await _db.usersDao.upsertUser(
      UsersCompanion(
        id: Value(user.id),
        username: Value(user.username),
        lastModified: Value(DateTime.timestamp()),
      ),
    );
  }

  /// Validate [credential] and store the associated user.
  Future<UserModel> authenticate(CredentialModel credential) async {
    final uri = Uri.tryParse(credential.url);
    if (uri == null) throw Exception('Invalid server URL');

    final client = getChopperClient(
      uri,
      credential.apiKey,
      customHeaders: credential.customHeaders,
      ignoreCertificateValidation: credential.ignoreCertificateValidation,
    );

    try {
      final account = await UsersSyncOperations(
        client: Openapi.create(client: client),
      ).getAccount();
      final user = UserModel.fromUserDto(account);
      await upsertUser(user);
      return user;
    } catch (error) {
      if (error is CertificateValidationException) rethrow;
      if (isCertificateValidationError(error)) {
        throw CertificateValidationException(error);
      }
      rethrow;
    } finally {
      client.dispose();
    }
  }
}
