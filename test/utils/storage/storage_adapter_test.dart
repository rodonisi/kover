import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:path/path.dart' as p;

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

  group('server namespaces', () {
    test('scope relative keys under per-server physical keys', () async {
      final base = MemoryStorageAdapter();
      final server1 = StorageAdapter.scoped(base: base, serverInstanceId: 1);
      final server2 = StorageAdapter.scoped(base: base, serverInstanceId: 2);
      final key = StorageAdapter.chapterPageKey(4, 1);

      await server1.writeBytes(key, Uint8List.fromList([1, 2, 3]));
      await server2.writeBytes(key, Uint8List.fromList([4, 5]));

      expect(await base.exists('servers/1/chapters/4/1'), isTrue);
      expect(await base.exists('servers/2/chapters/4/1'), isTrue);
      expect(await server1.readBytes(key), [1, 2, 3]);
      expect(await server2.readBytes(key), [4, 5]);
      expect(await server1.totalSizeBytes(), 3);
      expect(await server2.totalSizeBytes(), 2);
      expect(await base.totalSizeBytes(), 5);
    });

    test('isolates prefix deletes, clears and total size per server', () async {
      final base = MemoryStorageAdapter();
      final server1 = StorageAdapter.scoped(base: base, serverInstanceId: 1);
      final server2 = StorageAdapter.scoped(base: base, serverInstanceId: 2);
      final pageKey = StorageAdapter.chapterPageKey(4, 1);
      final coverKey = StorageAdapter.coverKey(.series, 4);

      await server1.writeBytes(pageKey, Uint8List.fromList([1, 2]));
      await server1.writeBytes(coverKey, Uint8List.fromList([3]));
      await server2.writeBytes(pageKey, Uint8List.fromList([4, 5]));
      await server2.writeBytes(coverKey, Uint8List.fromList([6]));

      await server1.deletePrefix(StorageAdapter.chapterDir(4));
      expect(await server1.exists(pageKey), isFalse);
      expect(await server1.exists(coverKey), isTrue);
      expect(await server2.exists(pageKey), isTrue);

      await server1.clear();
      expect(await server1.exists(coverKey), isFalse);
      expect(await server1.totalSizeBytes(), 0);
      expect(await server2.exists(pageKey), isTrue);
      expect(await server2.exists(coverKey), isTrue);
      expect(await server2.totalSizeBytes(), 3);
    });

    test(
      'removing a server namespace leaves other server files intact',
      () async {
        final base = MemoryStorageAdapter();
        final server1 = StorageAdapter.scoped(base: base, serverInstanceId: 1);
        final server2 = StorageAdapter.scoped(base: base, serverInstanceId: 2);
        final key = StorageAdapter.serverFontKey(7);

        await server1.writeBytes(key, Uint8List.fromList([1]));
        await server2.writeBytes(key, Uint8List.fromList([2]));

        await base.deletePrefix(StorageAdapter.serverNamespace(1));

        expect(await base.exists('servers/1/fonts/server/7'), isFalse);
        expect(await base.exists('servers/2/fonts/server/7'), isTrue);
        expect(await server2.readBytes(key), [2]);
      },
    );

    test(
      'io adapter stores namespaced keys on disk and isolates deletes',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'kover_storage_namespace_test',
        );
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });

        final base = StorageAdapter(baseDir: dir.path);
        final server1 = StorageAdapter.scoped(base: base, serverInstanceId: 1);
        final server2 = StorageAdapter.scoped(base: base, serverInstanceId: 2);
        final pageKey = StorageAdapter.chapterPageKey(12, 3);
        final coverKey = StorageAdapter.coverKey(.series, 5);

        await server1.writeBytes(pageKey, Uint8List.fromList([1, 2, 3]));
        await server2.writeBytes(pageKey, Uint8List.fromList([9]));
        await server1.writeBytes(coverKey, Uint8List.fromList([7]));

        final physicalPage = File(
          p.join(dir.path, 'servers', '1', 'chapters', '12', '3'),
        );
        expect(await physicalPage.readAsBytes(), [1, 2, 3]);
        expect(
          await server1.resolveFilePath(pageKey),
          physicalPage.path,
        );
        expect(await server1.totalSizeBytes(), 4);
        expect(await server2.totalSizeBytes(), 1);

        await server1.deletePrefix(StorageAdapter.chaptersDir);
        expect(await physicalPage.exists(), isFalse);
        expect(
          await File(
            p.join(dir.path, 'servers', '1', 'covers', 'series', '5'),
          ).exists(),
          isTrue,
        );
        expect(
          await File(
            p.join(dir.path, 'servers', '2', 'chapters', '12', '3'),
          ).exists(),
          isTrue,
        );

        await base.deletePrefix(StorageAdapter.serverNamespace(1));
        expect(
          await Directory(p.join(dir.path, 'servers', '1')).exists(),
          isFalse,
        );
        expect(
          await File(
            p.join(dir.path, 'servers', '2', 'chapters', '12', '3'),
          ).exists(),
          isTrue,
        );
      },
    );

    test('rejects unsafe keys, prefixes and namespaces', () async {
      final base = MemoryStorageAdapter();
      final adapter = StorageAdapter.scoped(base: base, serverInstanceId: 1);
      final invalid = <String>[
        '',
        '/absolute',
        '../escape',
        'chapters/../escape',
        './relative',
        'chapters//1',
        r'chapters\1',
        'C:/absolute',
        '.',
        'chapters/.',
      ];

      for (final key in invalid) {
        expect(
          () => adapter.writeBytes(key, Uint8List.fromList([1])),
          throwsArgumentError,
          reason: key,
        );
        expect(
          () => adapter.readBytes(key),
          throwsArgumentError,
          reason: key,
        );
        expect(
          () => adapter.exists(key),
          throwsArgumentError,
          reason: key,
        );
        expect(
          () => adapter.delete(key),
          throwsArgumentError,
          reason: key,
        );
        if (key.isNotEmpty) {
          await expectLater(
            adapter.deletePrefix(key),
            throwsArgumentError,
            reason: key,
          );
        }
      }
      await adapter.deletePrefix('');
      expect(await base.totalSizeBytes(), 0);

      for (final namespace in invalid) {
        expect(
          () => StorageAdapter.scoped(
            base: base,
            serverInstanceId: 1,
            namespace: namespace,
          ),
          throwsArgumentError,
          reason: namespace,
        );
      }
    });
  });
}
