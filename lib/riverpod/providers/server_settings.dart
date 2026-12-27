import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/repository/server_settings_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'server_settings.g.dart';

@riverpod
Stream<String?> serverVersion(Ref ref) async* {
  final account = ref.watch(activeAccountProvider);
  if (account == null) {
    yield null;
    return;
  }

  final serverSettings = ref.watch(serverSettingsRepositoryProvider);
  yield* serverSettings.watchServerVersion();
}
