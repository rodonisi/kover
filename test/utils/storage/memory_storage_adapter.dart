import 'dart:async';
import 'dart:typed_data';

import 'package:kover/utils/storage/storage_adapter.dart';

/// In-memory [StorageAdapter] for unit tests.
class MemoryStorageAdapter() implements StorageAdapter {
  final _entries = <String, Uint8List>{};

  @override
  Future<String?> resolveFilePath(String key) async => null;

  @override
  Future<bool> exists(String key) async => _entries[key]?.isNotEmpty ?? false;

  @override
  Future<Uint8List?> readBytes(String key) async => switch (_entries[key]) {
    final bytes? => Uint8List.fromList(bytes),
    null => null,
  };

  @override
  Future<void> writeBytes(String key, Uint8List bytes) async {
    _entries[key] = Uint8List.fromList(bytes);
  }

  @override
  Future<void> writeStream(String key, Stream<List<int>> chunks) async {
    final builder = BytesBuilder();
    await for (final chunk in chunks) {
      builder.add(chunk);
    }
    _entries[key] = builder.takeBytes();
  }

  @override
  Future<void> delete(String key) async => _entries.remove(key);

  @override
  Future<void> deletePrefix(String prefix) async {
    if (prefix.isEmpty) return;
    final dir = '$prefix/';
    _entries.removeWhere((key, _) => key.startsWith(dir));
  }

  @override
  Future<void> clear() async => _entries.clear();

  @override
  Future<int> totalSizeBytes({String? prefix}) async {
    final matching = prefix == null || prefix.isEmpty
        ? _entries.values
        : _entries.entries
              .where(
                (entry) =>
                    entry.key == prefix || entry.key.startsWith('$prefix/'),
              )
              .map((entry) => entry.value);
    return matching.fold<int>(0, (sum, bytes) => sum + bytes.length);
  }
}
