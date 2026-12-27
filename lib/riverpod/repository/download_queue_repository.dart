import 'dart:convert';

import 'package:hooks_riverpod/experimental/persist.dart';
import 'package:kover/models/download_queue_state.dart';
import 'package:kover/riverpod/repository/storage_repository.dart';
import 'package:kover/utils/logging.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'download_queue_repository.g.dart';

@Riverpod(keepAlive: true)
Future<DownloadQueueRepository> downloadQueueRepository(Ref ref) async {
  return DownloadQueueRepository(
    storage: await ref.watch(storageProvider.future),
  );
}

/// Persists per-account download queues in device [RiverpodStorage].
class DownloadQueueRepository({
  required final Storage<String, String> _storage,
}) {
  static const storageKey = 'DownloadManager';
  static const _options = StorageOptions(
    cacheTime: StorageCacheTime.unsafe_forever,
  );

  Future<void> _tail = Future.value();

  Future<T> _serialized<T>(Future<T> Function() action) {
    final previous = _tail;
    final result = previous.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (_, _) {});
    return result;
  }

  /// Read all persisted per-account queues.
  Future<Map<int, Set<int>>> readQueues() => _serialized(_readQueues);

  /// Persist [queue] for [accountId], removing the entry when empty.
  Future<void> writeQueue(int accountId, Set<int> queue) {
    return _serialized(() async {
      final current = await _readQueues();
      final updated = <int, Set<int>>{...current};
      if (queue.isEmpty) {
        updated.remove(accountId);
      } else {
        updated[accountId] = Set.unmodifiable(queue);
      }
      await _writeQueues(updated);
    });
  }

  /// Remove persisted queues for all [accountIds].
  Future<void> removeAccounts(Iterable<int> accountIds) {
    final ids = accountIds.toSet();
    if (ids.isEmpty) return Future.value();
    return _serialized(() async {
      final current = await _readQueues();
      final changed = current.keys.any(ids.contains);
      if (!changed) return;
      current.removeWhere((accountId, _) => ids.contains(accountId));
      await _writeQueues(current);
    });
  }

  Future<Map<int, Set<int>>> _readQueues() async {
    final entry = await _storage.read(storageKey);
    if (entry == null) return <int, Set<int>>{};
    try {
      final decoded = jsonDecode(entry.data);
      if (decoded is! Map) return <int, Set<int>>{};
      final state = DownloadManagerState.fromJson(
        Map<String, dynamic>.from(decoded),
      );
      return {
        for (final entry in state.queues.entries)
          if (entry.value.isNotEmpty) entry.key: Set<int>.from(entry.value),
      };
    } catch (error) {
      log.warning(
        'could not decode persisted download queues',
        attributes: {'error': error},
      );
      return <int, Set<int>>{};
    }
  }

  Future<void> _writeQueues(Map<int, Set<int>> queues) async {
    final clean = {
      for (final entry in queues.entries)
        if (entry.value.isNotEmpty) entry.key: entry.value.toList(),
    };
    if (clean.isEmpty) {
      await _storage.delete(storageKey);
      return;
    }
    final encoded = DownloadManagerState(
      queues: {
        for (final entry in clean.entries) entry.key: entry.value.toSet(),
      },
    ).toJson();
    await _storage.write(storageKey, jsonEncode(encoded), _options);
  }
}
