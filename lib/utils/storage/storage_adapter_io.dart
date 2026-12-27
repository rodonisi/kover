import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:kover/utils/logging.dart';
import 'package:kover/utils/safe_platform.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'storage_adapter.dart';

StorageAdapter createStorageAdapter({String? baseDir}) =>
    IoStorageAdapter(baseDir: baseDir);

/// Native filesystem-backed [StorageAdapter] with atomic temp-file writes and
/// Windows best-effort deletes.
class IoStorageAdapter({final String? baseDir}) implements StorageAdapter {
  static const _defaultSubdir = 'storage';
  static final _random = Random();

  Future<Directory>? _root;

  @override
  Future<String?> resolveFilePath(String key) async {
    try {
      final file = File(_pathFor(await _openRoot(), key));
      final stat = await file.stat();
      return stat.type == .file && stat.size > 0 ? file.path : null;
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<bool> exists(String key) async => await resolveFilePath(key) != null;

  @override
  Future<Uint8List?> readBytes(String key) async {
    try {
      final file = File(_pathFor(await _openRoot(), key));
      return await file.readAsBytes();
    } on PathNotFoundException {
      return null;
    } on FileSystemException catch (e) {
      log.warning(
        'failed to read storage file',
        attributes: {'key': key, 'errno': ?e.osError?.errorCode},
      );
      return null;
    }
  }

  @override
  Future<void> writeBytes(String key, Uint8List bytes) =>
      writeStream(key, Stream.value(bytes));

  @override
  Future<void> writeStream(String key, Stream<List<int>> chunks) async {
    final target = File(_pathFor(await _openRoot(), key));
    await target.parent.create(recursive: true);
    final temp = _tempSibling(target);
    try {
      final raf = await temp.open(mode: .write);
      try {
        await for (final chunk in chunks) {
          await raf.writeFrom(chunk);
        }
      } finally {
        await raf.close();
      }
      await temp.rename(target.path);
    } on Object {
      try {
        await temp.delete();
      } on FileSystemException {
        // Preserve the original write failure when temp cleanup also fails.
      }
      rethrow;
    }
  }

  @override
  Future<void> delete(String key) async =>
      _deleteFileBestEffort(File(_pathFor(await _openRoot(), key)));

  @override
  Future<void> deletePrefix(String prefix) async {
    if (prefix.isEmpty) return;
    await _deleteDirBestEffort(Directory(_pathFor(await _openRoot(), prefix)));
  }

  @override
  Future<void> clear() async => _deleteChildren(await _openRoot());

  @override
  Future<int> totalSizeBytes({String? prefix}) async {
    final root = await _openRoot();
    final target = prefix == null || prefix.isEmpty
        ? root
        : Directory(_pathFor(root, prefix));
    if (prefix != null && prefix.isNotEmpty && !await target.exists()) {
      return 0;
    }
    var total = 0;
    await for (final entity in _listSafe(target, recursive: true)) {
      if (entity is! File) continue;
      try {
        total += await entity.length();
      } on FileSystemException {
        continue;
      }
    }
    return total;
  }

  Future<Directory> _openRoot() => _root ??= _initRoot();

  Future<Directory> _initRoot() async {
    try {
      final path =
          baseDir ??
          p.join(
            (await getApplicationSupportDirectory()).path,
            _defaultSubdir,
          );
      final dir = Directory(path);
      await dir.create(recursive: true);
      return dir;
    } on Object {
      _root = null;
      rethrow;
    }
  }

  Future<void> _deleteFileBestEffort(File file) async {
    try {
      await file.delete();
    } on PathNotFoundException {
      return;
    } on FileSystemException catch (e) {
      if (!SafePlatform.isWindows) rethrow;
      log.warning(
        'skipping undeletable storage file during delete',
        attributes: {
          'key': _toPosixKey(await _openRoot(), file.path),
          'errno': ?e.osError?.errorCode,
        },
      );
    }
  }

  Future<void> _deleteDirBestEffort(Directory dir) async {
    if (!await dir.exists()) return;
    try {
      await dir.delete(recursive: true);
      return;
    } on PathNotFoundException {
      return;
    } on FileSystemException {
      if (!SafePlatform.isWindows) rethrow;
    }
    await _deleteChildren(dir);
    try {
      await dir.delete();
    } on FileSystemException {
      return;
    }
  }

  Future<void> _deleteChildren(Directory dir) async {
    await for (final child in _listSafe(dir)) {
      if (child is Directory) {
        await _deleteDirBestEffort(child);
      } else if (child is File) {
        await _deleteFileBestEffort(child);
      }
    }
  }

  static File _tempSibling(File target) => File(
    '${target.path}.tmp.${DateTime.now().microsecondsSinceEpoch}.${_random.nextInt(0x7fffffff)}',
  );

  static String _pathFor(Directory root, String rel) =>
      p.joinAll([root.path, ...rel.split('/')]);

  static String _toPosixKey(Directory root, String entityPath) =>
      p.split(p.relative(entityPath, from: root.path)).join('/');

  static Stream<FileSystemEntity> _listSafe(
    Directory dir, {
    bool recursive = false,
  }) => dir
      .list(recursive: recursive, followLinks: false)
      .handleError(
        (_) {},
        test: (e) =>
            e is PathNotFoundException ||
            (SafePlatform.isWindows && e is PathAccessException),
      );
}
