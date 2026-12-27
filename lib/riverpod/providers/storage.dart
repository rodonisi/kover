import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'storage.g.dart';

/// Provides the app-wide physical [StorageAdapter] shared by all servers.
@Riverpod(keepAlive: true)
StorageAdapter baseStorageAdapter(Ref ref) {
  return StorageAdapter();
}

/// Provides the active server's namespaced [StorageAdapter] view.
@Riverpod(keepAlive: true)
StorageAdapter storageAdapter(Ref ref) {
  final serverInstanceId = ref.watch(activeServerInstanceIdProvider);
  if (serverInstanceId == null) throw NoCredentialsException();
  return StorageAdapter.scoped(
    base: ref.watch(baseStorageAdapterProvider),
    serverInstanceId: serverInstanceId,
  );
}
