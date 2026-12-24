import 'package:kover/riverpod/providers/auth.dart';
import 'package:kover/riverpod/repository/server_settings_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'server_settings.g.dart';

@riverpod
Stream<String?> serverVersion(Ref ref) async* {
  final user = await ref.watch(currentUserProvider.future);
  final serverSettings = ref.watch(serverSettingsRepositoryProvider);
  yield* serverSettings.watchServerVersion(userId: user.id);
}
