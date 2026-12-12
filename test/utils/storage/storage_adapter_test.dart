import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kover/utils/storage/storage_adapter.dart';

import 'memory_storage_adapter.dart';

void main() {
  test('formats cover keys across all entity types', () {
    expect(CoverType.values.map((t) => StorageAdapter.coverKey(t, 5)), [
      'covers/series/5',
      'covers/volumes/5',
      'covers/chapters/5',
      'covers/collections/5',
      'covers/reading_lists/5',
    ]);
  });

  test('formats chapter and server font storage keys', () {
    expect(StorageAdapter.chapterDir(12), 'chapters/12');
    expect(StorageAdapter.chapterPageKey(12, 3), 'chapters/12/3');
    expect(
      StorageAdapter.chapterResourceKey(12, 'abc123'),
      'chapters/12/resources/abc123',
    );
    expect(StorageAdapter.serverFontKey(7), 'fonts/server/7');
  });

  group('MemoryStorageAdapter', () {
    late MemoryStorageAdapter adapter;

    setUp(() => adapter = MemoryStorageAdapter());

    test('writes and overwrites stored bytes', () async {
      final key = StorageAdapter.coverKey(.series, 1);

      await adapter.writeBytes(key, Uint8List.fromList([1, 2, 3, 4]));
      expect(await adapter.resolveFilePath(key), isNull);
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
        yield List<int>.filled(64, 7);
        throw StateError('aborted');
      }

      await expectLater(
        adapter.writeStream(key, aborted()),
        throwsStateError,
      );
      expect(await adapter.readBytes(key), [10, 20, 30, 40, 50]);
      expect(await adapter.totalSizeBytes(), 5);
    });

    test('isolates prefix deletes from sibling keys', () async {
      final byte = Uint8List.fromList([1]);
      await adapter.writeBytes(StorageAdapter.chapterPageKey(1, 0), byte);
      await adapter.writeBytes(StorageAdapter.chapterResourceKey(1, 'f'), byte);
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
