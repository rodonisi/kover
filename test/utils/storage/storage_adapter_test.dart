import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kover/utils/safe_platform.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:path/path.dart' as p;

import 'memory_storage_adapter.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('kover_storage_');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('formats cover keys', () {
    expect(CoverType.values.map((t) => StorageAdapter.coverKey(t, 5)), [
      'covers/series/5',
      'covers/volumes/5',
      'covers/chapters/5',
      'covers/collections/5',
      'covers/reading_lists/5',
    ]);
  });

  final adapters = <String, StorageAdapter Function(String)>{
    'IoStorageAdapter': (dir) => StorageAdapter(baseDir: dir),
    'MemoryStorageAdapter': (_) => MemoryStorageAdapter(),
  };

  for (final entry in adapters.entries) {
    group(entry.key, () {
      late StorageAdapter adapter;

      setUp(() => adapter = entry.value(tempDir.path));

      test('writes and overwrites stored bytes', () async {
        final key = StorageAdapter.coverKey(.series, 1);

        await adapter.writeBytes(key, Uint8List.fromList([1, 2, 3, 4]));
        expect(await adapter.exists(key), isTrue);
        expect(await adapter.readBytes(key), [1, 2, 3, 4]);

        await adapter.writeBytes(key, Uint8List.fromList([9, 8]));
        expect(await adapter.readBytes(key), [9, 8]);
        expect(await adapter.totalSizeBytes(), 2);

        await adapter.writeBytes(key, Uint8List(0));
        expect(await adapter.exists(key), isFalse);
      });

      test('deletes keys and clears storage', () async {
        final key = StorageAdapter.coverKey(.series, 1);
        await adapter.writeBytes(key, Uint8List.fromList([1, 2]));

        await adapter.delete(key);
        await adapter.delete('chapters/99/0');
        expect(await adapter.exists(key), isFalse);
        expect(await adapter.readBytes(key), isNull);

        final fontKey = StorageAdapter.serverFontKey(3);
        await adapter.writeBytes(fontKey, Uint8List(5));
        await adapter.clear();
        expect(await adapter.exists(fontKey), isFalse);
        expect(await adapter.totalSizeBytes(), 0);
      });

      test('preserves prior data when stream aborts', () async {
        final key = StorageAdapter.chapterPageKey(1, 0);
        await adapter.writeStream(
          key,
          Stream<List<int>>.fromIterable(const [
            [10, 20],
            [30, 40, 50],
          ]),
        );
        expect(await adapter.readBytes(key), [10, 20, 30, 40, 50]);

        Stream<List<int>> aborted() async* {
          yield List<int>.filled(8192, 7);
          throw StateError('aborted');
        }

        await expectLater(
          adapter.writeStream(key, aborted()),
          throwsStateError,
        );
        expect(await adapter.readBytes(key), [10, 20, 30, 40, 50]);
        expect(await adapter.totalSizeBytes(), 5);
      });

      test('isolates prefix deletes from sibling keys and files', () async {
        final byte = Uint8List.fromList([1]);
        await adapter.writeBytes(StorageAdapter.chapterPageKey(1, 0), byte);
        await adapter.writeBytes(
          StorageAdapter.chapterResourceKey(1, 'f'),
          byte,
        );
        await adapter.writeBytes(StorageAdapter.chapterPageKey(10, 0), byte);
        await adapter.writeBytes(StorageAdapter.coverKey(.series, 1), byte);

        await adapter.deletePrefix('');
        await adapter.deletePrefix(StorageAdapter.chapterPageKey(10, 0));
        await adapter.deletePrefix(StorageAdapter.chapterDir(1));

        expect(await adapter.exists('chapters/1/0'), isFalse);
        expect(await adapter.exists('chapters/1/resources/f'), isFalse);
        expect(await adapter.exists('chapters/10/0'), isTrue);
        expect(await adapter.exists('covers/series/1'), isTrue);
      });

      test('isolates stored bytes from buffer mutations', () async {
        final writeKey = StorageAdapter.coverKey(.series, 2);
        final input = Uint8List.fromList([1, 2, 3]);
        await adapter.writeBytes(writeKey, input);
        input[0] = 99;

        final read = (await adapter.readBytes(writeKey))!;
        expect(read, [1, 2, 3]);
        read[1] = 88;
        expect(await adapter.readBytes(writeKey), [1, 2, 3]);

        final streamKey = StorageAdapter.chapterPageKey(2, 0);
        final chunk = Uint8List.fromList([4, 5, 6]);
        Stream<List<int>> mutatedStream() async* {
          yield chunk;
          chunk[0] = 77;
        }

        await adapter.writeStream(streamKey, mutatedStream());
        expect(await adapter.readBytes(streamKey), [4, 5, 6]);
      });
    });
  }

  test('recovers when root directory creation initially fails', () async {
    final blockedPath = p.join(tempDir.path, 'blocked');
    await File(blockedPath).writeAsBytes([1]);
    final io = StorageAdapter(baseDir: blockedPath);
    final key = StorageAdapter.coverKey(.series, 1);

    expect(await io.exists(key), isFalse);
    await expectLater(
      io.writeBytes(key, Uint8List.fromList([4, 5])),
      throwsA(isA<FileSystemException>()),
    );

    await File(blockedPath).delete();
    await io.writeBytes(key, Uint8List.fromList([4, 5]));
    expect(await io.readBytes(key), [4, 5]);
  });

  test('resolves native paths and ignores empty files', () async {
    final io = StorageAdapter(baseDir: tempDir.path);
    final key = StorageAdapter.chapterPageKey(1, 0);

    expect(await io.resolveFilePath(key), isNull);

    await io.writeBytes(key, Uint8List.fromList([1, 2, 3, 4, 5]));
    await File(
      p.join(tempDir.path, 'chapters', '1', '0.tmp.1'),
    ).writeAsBytes([9]);

    expect(
      await io.resolveFilePath(key),
      p.join(tempDir.path, 'chapters', '1', '0'),
    );
    expect(await io.readBytes(StorageAdapter.chapterDir(1)), isNull);
    expect(await io.totalSizeBytes(), 6);

    final emptyKey = StorageAdapter.chapterPageKey(1, 1);
    await io.writeBytes(emptyKey, Uint8List(0));
    expect(await io.exists(emptyKey), isFalse);
    expect(await io.resolveFilePath(emptyKey), isNull);
    expect(await io.readBytes(emptyKey), isEmpty);
  });

  test('handles prefix deletes during concurrent scans', () async {
    final adapter = StorageAdapter(baseDir: tempDir.path);
    final payload = Uint8List.fromList([1, 2, 3, 4]);
    for (var ch = 0; ch < 8; ch++) {
      await adapter.writeBytes(StorageAdapter.chapterPageKey(ch, 0), payload);
      await adapter.writeBytes(StorageAdapter.chapterPageKey(ch, 1), payload);
    }

    await Future.wait([
      for (var ch = 0; ch < 8; ch++) ...[
        adapter.deletePrefix(StorageAdapter.chapterDir(ch)),
        adapter.totalSizeBytes(),
      ],
    ]);

    expect(await adapter.exists(StorageAdapter.chapterPageKey(0, 0)), isFalse);
    expect(await adapter.totalSizeBytes(), 0);
  });

  test('deletes unlocked siblings when a file is locked', () async {
    final adapter = StorageAdapter(baseDir: tempDir.path);
    final lockedKey = StorageAdapter.chapterPageKey(1, 0);
    await adapter.writeBytes(lockedKey, Uint8List(1));
    await adapter.writeBytes(
      StorageAdapter.chapterPageKey(1, 1),
      Uint8List(1),
    );
    await adapter.writeBytes(
      StorageAdapter.chapterResourceKey(1, 'a'),
      Uint8List(1),
    );

    final raf = await File(
      (await adapter.resolveFilePath(lockedKey))!,
    ).open(mode: .append);
    await raf.lock();
    try {
      await adapter.delete(lockedKey);
      await adapter.deletePrefix(StorageAdapter.chapterDir(1));

      expect(await adapter.exists('chapters/1/1'), isFalse);
      expect(await adapter.exists('chapters/1/resources/a'), isFalse);
      expect(await adapter.exists(lockedKey), SafePlatform.isWindows);
    } finally {
      await raf.unlock();
      await raf.close();
    }
  });
}
