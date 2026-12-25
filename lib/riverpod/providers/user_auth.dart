import 'package:hooks_riverpod/experimental/persist.dart';
import 'package:kover/models/credential_model.dart';
import 'package:kover/models/credentials_state.dart';
import 'package:kover/models/user_model.dart';
import 'package:kover/riverpod/repository/secure_storage.dart';
import 'package:kover/riverpod/repository/storage_repository.dart';
import 'package:kover/riverpod/repository/users_repository.dart';
import 'package:riverpod_annotation/experimental/json_persist.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'user_auth.g.dart';

/// Credentials for all saved users, keyed by user id.
@Riverpod(keepAlive: true)
@JsonPersist()
class UserCredentials extends _$UserCredentials {
  static const String persistKey = 'user_credentials';

  @override
  Future<CredentialsState> build() async {
    await persist(
      ref.watch(secureStorageProvider),
      key: persistKey,
      options: const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
    ).future;

    return state.value ?? const CredentialsState();
  }

  Future<void> updateCredential({
    required int userId,
    required CredentialModel credential,
  }) async {
    final current = await future;
    final credentials = {...current.credentials, userId: credential};
    state = AsyncData(current.copyWith(credentials: credentials));
  }

  Future<void> removeCredential(int userId) async {
    final current = await future;
    if (!current.credentials.containsKey(userId)) return;

    final credentials = {...current.credentials}..remove(userId);
    state = AsyncData(current.copyWith(credentials: credentials));

    final selectedUserId = await ref.read(selectedUserProvider.future);
    if (selectedUserId == userId) {
      await ref.read(selectedUserProvider.notifier).clearSelection();
    }
  }

  /// Validate [credential], store the user and select it.
  Future<UserModel> authenticate(CredentialModel credential) async {
    final user = await ref
        .read(usersRepositoryProvider)
        .authenticate(credential);
    await updateCredential(userId: user.id, credential: credential);
    await ref.read(selectedUserProvider.notifier).selectUser(user.id);
    return user;
  }
}

/// The id of the currently selected user.
@Riverpod(keepAlive: true)
@JsonPersist()
class SelectedUser extends _$SelectedUser {
  static const String persistKey = 'selected_user';

  @override
  Future<int?> build() async {
    await persist(
      ref.watch(storageProvider.future),
      key: persistKey,
      options: const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
    ).future;

    return state.value;
  }

  Future<void> selectUser(int userId) async {
    final credentials = await ref.read(userCredentialsProvider.future);
    if (!credentials.credentials.containsKey(userId)) return;

    state = AsyncData(userId);
  }

  Future<void> clearSelection() async {
    state = const AsyncData(null);
  }
}

/// The selected user id if a matching credential exists.
@riverpod
int? currentUserId(Ref ref) {
  final selectedUserId = ref.watch(selectedUserProvider).value;
  final credentials = ref.watch(userCredentialsProvider).value?.credentials;
  if (selectedUserId == null || credentials == null) return null;

  return credentials.containsKey(selectedUserId) ? selectedUserId : null;
}

/// The credential for the currently selected user.
@riverpod
CredentialModel? activeCredential(Ref ref) {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return null;

  return ref.watch(userCredentialsProvider).value?.credentials[userId];
}

/// The currently selected user stored in the database.
@riverpod
Stream<UserModel?> activeUser(Ref ref) {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return Stream.value(null);

  return ref.watch(usersRepositoryProvider).watchUser(userId);
}

/// All users that have saved credentials.
@riverpod
Stream<List<UserModel>> availableUsers(Ref ref) async* {
  final usersRepository = ref.watch(usersRepositoryProvider);
  final credentials = await ref.watch(userCredentialsProvider.future);
  final userIds = credentials.credentials.keys.toSet();
  if (userIds.isEmpty) {
    yield const [];
    return;
  }

  yield* usersRepository.watchUsers().map(
    (users) => users.where((user) => userIds.contains(user.id)).toList(),
  );
}
