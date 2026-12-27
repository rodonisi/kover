import 'package:kover/utils/logging.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'active_work_coordinator.g.dart';

typedef WorkScopeQuiesce = Future<void> Function({
  required int serverInstanceId,
  required Set<int> accountIds,
});

typedef WorkScopeResume = Future<void> Function({
  required int serverInstanceId,
  required Set<int> accountIds,
});

typedef WorkScopeForget = Future<void> Function(Set<int> accountIds);

@Riverpod(keepAlive: true)
ActiveWorkCoordinator activeWorkCoordinator(Ref ref) {
  return ActiveWorkCoordinator();
}

/// Coordinates pausing foreground sync/download work before destructive scope
/// operations such as clearing data or removing an account/server.
class ActiveWorkCoordinator {
  final Map<Object, (WorkScopeQuiesce, WorkScopeResume, WorkScopeForget?)>
  _handlers = {};

  void register(
    Object owner, {
    required WorkScopeQuiesce quiesce,
    required WorkScopeResume resume,
    WorkScopeForget? forgetAccounts,
  }) {
    _handlers[owner] = (quiesce, resume, forgetAccounts);
  }

  void unregister(Object owner) {
    _handlers.remove(owner);
  }

  Future<void> quiesce({
    required int serverInstanceId,
    required Iterable<int> accountIds,
  }) async {
    final ids = accountIds.toSet();
    if (ids.isEmpty) return;
    final handlers = _handlers.values.map((entry) => entry.$1).toList();
    await Future.wait(
      handlers.map((handler) async {
        try {
          await handler(serverInstanceId: serverInstanceId, accountIds: ids);
        } catch (error, stacktrace) {
          log.error(
            'failed to quiesce active work',
            error: error,
            stacktrace: stacktrace,
            attributes: {'server_instance_id': serverInstanceId},
          );
          rethrow;
        }
      }),
    );
  }

  Future<void> resume({
    required int serverInstanceId,
    required Iterable<int> accountIds,
  }) async {
    final ids = accountIds.toSet();
    if (ids.isEmpty) return;
    final handlers = _handlers.values.map((entry) => entry.$2).toList();
    await Future.wait(
      handlers.map((handler) async {
        try {
          await handler(serverInstanceId: serverInstanceId, accountIds: ids);
        } catch (error, stacktrace) {
          log.error(
            'failed to resume active work',
            error: error,
            stacktrace: stacktrace,
            attributes: {'server_instance_id': serverInstanceId},
          );
        }
      }),
    );
  }

  /// Notify handlers that [accountIds] no longer exist so in-memory queues
  /// and bookkeeping are pruned.
  Future<void> forgetAccounts(Iterable<int> accountIds) async {
    final ids = accountIds.toSet();
    if (ids.isEmpty) return;
    final handlers = _handlers.values
        .map((entry) => entry.$3)
        .whereType<WorkScopeForget>()
        .toList();
    await Future.wait(
      handlers.map((handler) async {
        try {
          await handler(ids);
        } catch (error, stacktrace) {
          log.error(
            'failed to forget removed accounts',
            error: error,
            stacktrace: stacktrace,
          );
        }
      }),
    );
  }
}
