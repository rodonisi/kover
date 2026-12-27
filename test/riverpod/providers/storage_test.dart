import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/utils/storage/storage_adapter.dart';

import '../../utils/storage/memory_storage_adapter.dart';

void main() {
  test('storageAdapterProvider scopes storage to the active server', () async {
    final base = MemoryStorageAdapter();
    final container = ProviderContainer.test(
      overrides: [
        baseStorageAdapterProvider.overrideWithValue(base),
        activeServerInstanceIdProvider.overrideWithValue(2),
      ],
    );

    final storage = container.read(storageAdapterProvider);
    await storage.writeBytes(
      StorageAdapter.chapterPageKey(1, 0),
      Uint8List.fromList([1, 2]),
    );

    expect(await base.exists('servers/2/chapters/1/0'), isTrue);
    expect(await base.exists('servers/1/chapters/1/0'), isFalse);
    expect(await storage.readBytes('chapters/1/0'), [1, 2]);

    await storage.clear();
    expect(await base.exists('servers/2/chapters/1/0'), isFalse);
  });

  test('switching accounts on the same server keeps shared files', () async {
    final base = MemoryStorageAdapter();
    var accountId = 1;
    final container = ProviderContainer.test(
      overrides: [
        baseStorageAdapterProvider.overrideWithValue(base),
        activeServerInstanceIdProvider.overrideWithValue(1),
        activeLocalUserIdProvider.overrideWith((ref) => accountId),
      ],
    );

    final firstStorage = container.read(storageAdapterProvider);
    await firstStorage.writeBytes(
      StorageAdapter.chapterPageKey(1, 0),
      Uint8List.fromList([1, 2]),
    );

    accountId = 2;
    container.invalidate(activeLocalUserIdProvider);
    expect(container.read(activeLocalUserIdProvider), 2);
    final secondStorage = container.read(storageAdapterProvider);

    expect(identical(firstStorage, secondStorage), isTrue);
    expect(await secondStorage.readBytes('chapters/1/0'), [1, 2]);
    expect(await base.exists('servers/1/chapters/1/0'), isTrue);
  });
}
