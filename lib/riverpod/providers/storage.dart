import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'storage.g.dart';

/// Provides the app-wide [StorageAdapter] instance.
@Riverpod(keepAlive: true)
StorageAdapter storageAdapter(Ref ref) {
  return StorageAdapter();
}
