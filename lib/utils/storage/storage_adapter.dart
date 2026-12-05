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

  factory StorageAdapter({String? baseDir}) =>
      platform.createStorageAdapter(baseDir: baseDir);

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

  Future<int> totalSizeBytes();
}
