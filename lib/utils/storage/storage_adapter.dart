import 'dart:async';
import 'dart:typed_data';

import 'storage_adapter_stub.dart'
    if (dart.library.js_interop) 'storage_adapter_web.dart'
    if (dart.library.io) 'storage_adapter_io.dart'
    as platform;

/// Entity categories that store cover images under [StorageAdapter.coversDir].
enum CoverType {
  series('series'),
  volumes('volumes'),
  chapters('chapters'),
  collections('collections'),
  readingLists('reading_lists');

  final String _dir;
  const CoverType(this._dir);
}

/// Cross-platform key-addressed binary storage for downloaded reader assets.
abstract class StorageAdapter {
  static const chaptersDir = 'chapters';
  static const coversDir = 'covers';
  static const serversDir = 'servers';

  factory StorageAdapter({String? baseDir}) =>
      platform.createStorageAdapter(baseDir: baseDir);

  /// Creates a view that prefixes every key with the namespace of
  /// [serverInstanceId] (or [namespace] when provided).
  factory StorageAdapter.scoped({
    required StorageAdapter base,
    required int serverInstanceId,
    String? namespace,
  }) => ScopedStorageAdapter(
    base: base,
    namespace: namespace ?? serverNamespace(serverInstanceId),
  );

  static String serverNamespace(int serverInstanceId) =>
      '$serversDir/$serverInstanceId';

  static String chapterDir(int chapterId) => '$chaptersDir/$chapterId';

  static String chapterPageKey(int chapterId, int page) =>
      '${chapterDir(chapterId)}/$page';

  static String chapterResourceKey(int chapterId, String hash) =>
      '${chapterDir(chapterId)}/resources/$hash';

  static String coverKey(CoverType type, int id) =>
      '$coversDir/${type._dir}/$id';

  static String serverFontKey(int id) => 'fonts/server/$id';

  /// Returns the native OS file path when [key] exists on disk and is
  /// non-empty, else `null`.
  Future<String?> resolveFilePath(String key);

  Future<bool> exists(String key);

  /// Returns stored bytes for [key], or `null` when missing or unreadable.
  Future<Uint8List?> readBytes(String key);

  Future<void> writeBytes(String key, Uint8List bytes);

  /// Atomically streams [chunks] into [key], preserving prior state on error.
  Future<void> writeStream(String key, Stream<List<int>> chunks);

  Future<void> delete(String key);

  Future<void> deletePrefix(String prefix);

  Future<void> clear();

  /// Total stored bytes, optionally limited to keys below [prefix].
  Future<int> totalSizeBytes({String? prefix});
}

/// Server-namespaced view over another [StorageAdapter].
///
/// Keys stored in the database stay relative (for example `chapters/1/0`),
/// while physical storage keys live under `<namespace>/...`.
class ScopedStorageAdapter implements StorageAdapter {
  final StorageAdapter base;
  final String namespace;

  ScopedStorageAdapter({
    required this.base,
    required String namespace,
  }) : namespace = _validateStoragePath(namespace, name: 'namespace');

  String _scopedKey(String key) {
    _validateStoragePath(key, name: 'key');
    return '$namespace/$key';
  }

  @override
  Future<String?> resolveFilePath(String key) =>
      base.resolveFilePath(_scopedKey(key));

  @override
  Future<bool> exists(String key) => base.exists(_scopedKey(key));

  @override
  Future<Uint8List?> readBytes(String key) => base.readBytes(_scopedKey(key));

  @override
  Future<void> writeBytes(String key, Uint8List bytes) =>
      base.writeBytes(_scopedKey(key), bytes);

  @override
  Future<void> writeStream(String key, Stream<List<int>> chunks) =>
      base.writeStream(_scopedKey(key), chunks);

  @override
  Future<void> delete(String key) => base.delete(_scopedKey(key));

  @override
  Future<void> deletePrefix(String prefix) async {
    if (prefix.isEmpty) return;
    await base.deletePrefix(_scopedKey(prefix));
  }

  @override
  Future<void> clear() => base.deletePrefix(namespace);

  @override
  Future<int> totalSizeBytes({String? prefix}) => base.totalSizeBytes(
    prefix: prefix == null || prefix.isEmpty ? namespace : _scopedKey(prefix),
  );
}

String _validateStoragePath(String value, {required String name}) {
  if (value.isEmpty) {
    throw ArgumentError.value(value, name, 'must not be empty');
  }
  if (value.startsWith('/') ||
      value.contains('\\') ||
      value.contains('\x00') ||
      RegExp(r'[\x00-\x1f]').hasMatch(value) ||
      RegExp(r'^[A-Za-z]:').hasMatch(value)) {
    throw ArgumentError.value(value, name, 'must be a safe relative path');
  }
  final segments = value.split('/');
  if (segments.any(
    (segment) => segment.isEmpty || segment == '.' || segment == '..',
  )) {
    throw ArgumentError.value(value, name, 'contains an invalid path segment');
  }
  return value;
}
