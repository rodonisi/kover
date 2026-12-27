import 'dart:async';
import 'dart:math' hide log;

import 'package:async/async.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/credential_model.dart';
import 'package:kover/models/download_queue_state.dart';
import 'package:kover/riverpod/managers/active_work_coordinator.dart';
import 'package:kover/riverpod/managers/download_manager/download_worker.dart';
import 'package:kover/riverpod/providers/connectivity.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/settings/download_settings.dart';
import 'package:kover/riverpod/repository/download_queue_repository.dart';
import 'package:kover/riverpod/repository/download_repository.dart';
import 'package:kover/riverpod/repository/series_repository.dart';
import 'package:kover/riverpod/repository/volumes_repository.dart';
import 'package:kover/utils/lifecycle.dart';
import 'package:kover/utils/logging.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

export 'package:kover/models/download_queue_state.dart';

part 'download_manager.g.dart';

class const _DownloadAcquireCancelled();

class const _DownloadAcquireTimedOut();

class _DownloadWorkerFutureState {
  int pending = 0;
  bool accepted = false;
}

/// Timeout for acquiring a spawned download worker.
final downloadWorkerAcquireTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 10),
);

/// Returns a future that resolves to a ready download worker for the active
/// scope. Invalidation replaces the cached future without cancelling the
/// underlying spawn so abandoned workers can still be closed on arrival.
final downloadWorkerProvider = Provider<Future<DownloadWorker>>((ref) {
  final account = ref.watch(activeAccountProvider);
  final credential = ref.watch(activeCredentialProvider);
  if (account == null || credential == null || credential.apiKey.isEmpty) {
    return Future.error(NoCredentialsException());
  }
  final future = DownloadWorker.spawn(
    url: credential.url,
    key: credential.apiKey,
    customHeaders: credential.customHeaders,
    ignoreCertificateValidation: credential.ignoreCertificateValidation,
    serverInstanceId: account.serverInstanceId,
    userId: account.id,
    storageNamespace: StorageAdapter.serverNamespace(account.serverInstanceId),
  );
  ref.onDispose(() {
    unawaited(
      future.then<void>(
        (worker) async {
          try {
            await closeDownloadWorker(worker);
          } catch (_) {}
        },
        onError: (_) {},
      ),
    );
  });
  return future;
});

@Riverpod(keepAlive: true)
class DownloadManager extends _$DownloadManager {
  final Map<int, CancelableOperation<void>> _activeTasks = {};
  final Map<int, int> _pendingDeletionIds = {};
  final Set<Future<void>> _pendingQueueWrites = {};
  final Set<int> _quiescedAccounts = {};
  final Set<int> _forgottenAccounts = {};
  final Map<DownloadWorker, ({int serverInstanceId, int accountId})>
  _workerScopes = {};
  final Map<Future<DownloadWorker>, _DownloadWorkerFutureState>
  _workerFutureStates = {};
  Completer<void> _scopeCancel = Completer<void>();
  int _nextRequestId = 0;
  int _generation = 0;
  bool _switching = false;
  bool _processing = false;
  bool _processAgain = false;
  int? _observedAccountId;
  CredentialModel? _observedCredential;
  Future<DownloadWorker>? _currentWorkerFuture;
  bool _currentWorkerFutureAccepted = false;
  DownloadQueueRepository? _queueRepository;

  @override
  Future<DownloadManagerState> build() async {
    final repository = await ref.watch(downloadQueueRepositoryProvider.future);
    _queueRepository = repository;
    final queues = await repository.readQueues();
    _observedAccountId = ref.read(activeLocalUserIdProvider);
    _observedCredential = ref.read(activeCredentialProvider);

    listenSelf((previous, next) {
      unawaited(_processQueue());
    });
    _listenConnectivity();
    _listenAppLifecycle();
    _listenDownloadSettings();
    _listenActiveScope();
    final coordinator = ref.read(activeWorkCoordinatorProvider);
    coordinator.register(
      this,
      quiesce: _quiesceForRemoval,
      resume: _resumeAfterQuiesce,
      forgetAccounts: _forgetAccounts,
    );
    ref.onDispose(() {
      coordinator.unregister(this);
      _cancelPendingAcquisitions();
      _startClosingWorkers(_workerScopes.keys.toList());
      _generation++;
      _switching = false;
      final tasks = _activeTasks.values.toList();
      _activeTasks.clear();
      for (final task in tasks) {
        unawaited(task.cancel().catchError((_) {}));
      }
    });

    unawaited(
      Future.microtask(() {
        if (!ref.mounted) return;
        unawaited(_processQueue());
      }),
    );

    return DownloadManagerState(
      queues: queues,
      activeAccountId: _observedAccountId,
    );
  }

  DownloadQueueRepository? get _repository => _queueRepository;

  Future<void> _persistQueue(int accountId, Set<int> queue) {
    late final Future<void> operation;
    operation = _persistQueueInner(accountId, queue).whenComplete(() {
      _pendingQueueWrites.remove(operation);
    });
    _pendingQueueWrites.add(operation);
    return operation;
  }

  Future<void> _persistQueueInner(int accountId, Set<int> queue) async {
    try {
      final DownloadQueueRepository repository =
          _repository ?? await ref.read(downloadQueueRepositoryProvider.future);
      await repository.writeQueue(accountId, queue);
    } catch (error) {
      log.warning(
        'could not persist download queue',
        attributes: {'account_id': accountId, 'error': error},
      );
    }
  }

  Future<void> _waitForPendingQueueWrites() async {
    while (_pendingQueueWrites.isNotEmpty) {
      await Future.wait(_pendingQueueWrites.toList());
    }
  }

  Map<int, Set<int>> _replaceQueue(
    Map<int, Set<int>> queues,
    int accountId,
    Set<int> queue,
  ) {
    final next = Map<int, Set<int>>.from(queues);
    if (queue.isEmpty) {
      next.remove(accountId);
    } else {
      next[accountId] = Set.unmodifiable(queue);
    }
    return next;
  }

  bool _isStillActive(int accountId, int generation) {
    if (!ref.mounted) return false;
    if (generation != _generation || _switching) return false;
    if (_quiescedAccounts.contains(accountId)) return false;
    if (_forgottenAccounts.contains(accountId)) return false;
    if (ref.read(activeLocalUserIdProvider) != accountId) return false;
    return state.value?.activeAccountId == accountId;
  }

  void _cancelPendingAcquisitions() {
    if (!_scopeCancel.isCompleted) _scopeCancel.complete();
    _scopeCancel = Completer<void>();
  }

  @visibleForTesting
  int get debugWorkerFutureStateCount => _workerFutureStates.length;

  void _requestProviderInvalidation() {
    _currentWorkerFuture = null;
    _currentWorkerFutureAccepted = false;
    if (ref.mounted) ref.invalidate(downloadWorkerProvider);
  }

  void _startClosingWorkers(Iterable<DownloadWorker> workers) {
    for (final worker in workers.toList()) {
      unawaited(
        closeDownloadWorker(worker).then(
          (_) => _workerScopes.remove(worker),
          onError: (_) => _workerScopes.remove(worker),
        ),
      );
    }
  }

  _DownloadWorkerFutureState _watchWorkerFuture(
    Future<DownloadWorker> future,
  ) {
    final existing = _workerFutureStates[future];
    if (existing != null) {
      existing.pending++;
      return existing;
    }
    final state = _DownloadWorkerFutureState()
      ..accepted =
          identical(_currentWorkerFuture, future) &&
          _currentWorkerFutureAccepted
      ..pending = 1;
    _workerFutureStates[future] = state;
    return state;
  }

  void _releaseWorkerFuture(
    Future<DownloadWorker> future,
    _DownloadWorkerFutureState state, {
    required bool accepted,
  }) {
    if (accepted) state.accepted = true;
    state.pending--;
    if (state.pending > 0) return;
    _workerFutureStates.remove(future);
    if (state.accepted) {
      if (identical(_currentWorkerFuture, future)) {
        _currentWorkerFutureAccepted = true;
      }
      return;
    }
    if (identical(_currentWorkerFuture, future)) {
      _requestProviderInvalidation();
    }
    unawaited(
      future.then<void>(
        (worker) async {
          try {
            await closeDownloadWorker(worker);
          } catch (_) {
            if (identical(_currentWorkerFuture, future)) {
              _requestProviderInvalidation();
            }
          }
        },
        onError: (_) {},
      ),
    );
  }

  Iterable<DownloadWorker> _workersForScope(
    int? accountId,
    int? serverInstanceId,
  ) {
    return _workerScopes.entries
        .where(
          (entry) =>
              (accountId != null && entry.value.accountId == accountId) ||
              (serverInstanceId != null &&
                  entry.value.serverInstanceId == serverInstanceId),
        )
        .map((entry) => entry.key)
        .toList();
  }

  Future<DownloadWorker> _acquireDownloadWorker({
    required int accountId,
    required int serverInstanceId,
    required int generation,
  }) async {
    if (!_isStillActive(accountId, generation)) {
      throw const _DownloadAcquireCancelled();
    }
    final cancelSignal = _scopeCancel.future;
    final acquireTimeout = ref.read(downloadWorkerAcquireTimeoutProvider);
    final timeoutCompleter = Completer<void>();
    final timer = Timer(acquireTimeout, () {
      if (!timeoutCompleter.isCompleted) timeoutCompleter.complete();
    });
    final workerFuture = ref.read(downloadWorkerProvider);
    if (!identical(_currentWorkerFuture, workerFuture)) {
      _currentWorkerFuture = workerFuture;
      _currentWorkerFutureAccepted = false;
    }
    final futureState = _watchWorkerFuture(workerFuture);
    var accepted = false;
    try {
      final result = await Future.any<Object?>([
        workerFuture.then<Object?>((worker) => worker),
        cancelSignal.then((_) => const _DownloadAcquireCancelled()),
        timeoutCompleter.future.then((_) => const _DownloadAcquireTimedOut()),
      ]);
      if (result is DownloadWorker) {
        if (!_isStillActive(accountId, generation)) {
          try {
            await closeDownloadWorker(result);
          } catch (_) {}
          throw const _DownloadAcquireCancelled();
        }
        accepted = true;
        _workerScopes[result] = (
          serverInstanceId: serverInstanceId,
          accountId: accountId,
        );
        return result;
      }
      if (result is _DownloadAcquireTimedOut) {
        throw TimeoutException(
          'Timed out acquiring download worker',
          acquireTimeout,
        );
      }
      throw const _DownloadAcquireCancelled();
    } finally {
      timer.cancel();
      _releaseWorkerFuture(workerFuture, futureState, accepted: accepted);
    }
  }

  Future<void> enqueue(int chapterId) async {
    final accountId = ref.read(activeLocalUserIdProvider);
    if (accountId == null) return;
    final generation = _generation;
    final current = await future;
    if (!_isStillActive(accountId, generation)) return;
    final queue = <int>{...current.queueFor(accountId), chapterId};
    state = AsyncData(
      current.copyWith(
        queues: _replaceQueue(current.queues, accountId, queue),
      ),
    );
    log.info(
      'enqueued chapter for download',
      attributes: {
        'chapter_id': chapterId,
        'account_id': accountId,
      },
    );
    await _persistQueue(accountId, queue);
  }

  Future<void> enqueueVolume(int volumeId) async {
    final repository = ref.read(volumesRepositoryProvider);
    final accountId = ref.read(activeLocalUserIdProvider);
    if (accountId == null) return;
    final generation = _generation;
    final ids = await repository.fetchChapterIds(volumeId: volumeId);
    final current = await future;
    if (!_isStillActive(accountId, generation)) return;
    final queue = <int>{...current.queueFor(accountId), ...ids};
    state = AsyncData(
      current.copyWith(
        queues: _replaceQueue(current.queues, accountId, queue),
      ),
    );
    log.info(
      'enqueued volume for download',
      attributes: {
        'volume_id': volumeId,
        'chapter_count': ids.length,
        'account_id': accountId,
      },
    );
    await _persistQueue(accountId, queue);
  }

  Future<void> enqueueSeries(
    int seriesId, {
    bool unreadOnly = false,
  }) async {
    final repository = ref.read(seriesRepositoryProvider);
    final accountId = ref.read(activeLocalUserIdProvider);
    if (accountId == null) return;
    final generation = _generation;
    final ids = unreadOnly
        ? await repository.unreadChapterIds(seriesId: seriesId)
        : await repository.fetchChapterIds(seriesId: seriesId);
    final current = await future;
    if (!_isStillActive(accountId, generation)) return;
    final queue = <int>{...current.queueFor(accountId), ...ids};
    state = AsyncData(
      current.copyWith(
        queues: _replaceQueue(current.queues, accountId, queue),
      ),
    );
    log.info(
      'enqueued series for download',
      attributes: {
        'series_id': seriesId,
        'chapter_count': ids.length,
        'unread_only': unreadOnly,
        'account_id': accountId,
      },
    );
    await _persistQueue(accountId, queue);
  }

  Future<void> cancel(int chapterId) async {
    final accountId = ref.read(activeLocalUserIdProvider);
    if (accountId == null) return;
    final generation = _generation;
    final current = await future;
    if (!_isStillActive(accountId, generation)) return;
    final newQueue = Set<int>.from(current.queueFor(accountId))
      ..remove(chapterId);
    state = AsyncData(
      current.copyWith(
        queues: _replaceQueue(current.queues, accountId, newQueue),
      ),
    );
    await _persistQueue(accountId, newQueue);

    final task = _activeTasks[chapterId];
    await task?.cancel();
    // A retry may register a new task for this chapter while cancel awaits.
    if (task != null && identical(_activeTasks[chapterId], task)) {
      _activeTasks.remove(chapterId);
    }

    log.info(
      'canceled download for chapter',
      attributes: {'chapter_id': chapterId, 'account_id': accountId},
    );
  }

  Future<void> cancelAll() async {
    final accountId = ref.read(activeLocalUserIdProvider);
    if (accountId == null) return;
    final generation = _generation;
    final current = await future;
    if (!_isStillActive(accountId, generation)) return;
    final count = current.queueFor(accountId).length;

    // Clear the queue before awaiting cancellation so chapters enqueued while
    // tasks stop survive this call.
    state = AsyncData(
      current.copyWith(
        queues: _replaceQueue(current.queues, accountId, const <int>{}),
      ),
    );
    await _persistQueue(accountId, const <int>{});

    await _clearActiveTasks();

    log.info(
      'canceled all downloads',
      attributes: {'count': count, 'account_id': accountId},
    );
  }

  Future<void> deleteChapter(int chapterId) async {
    final accountId = ref.read(activeLocalUserIdProvider);
    if (accountId == null) return;
    final generation = _generation;
    final repository = ref.read(downloadRepositoryProvider);
    _beginDeletion([chapterId]);
    try {
      if (!_isStillActive(accountId, generation)) return;
      await _removeFromQueue(accountId, generation, [chapterId]);
      if (!_isStillActive(accountId, generation)) return;
      await _cancelTasksFor([chapterId]);
      if (!_isStillActive(accountId, generation)) return;
      await repository.deleteChapter(chapterId: chapterId);
      log.info(
        'deleted downloaded chapter',
        attributes: {'chapter_id': chapterId, 'account_id': accountId},
      );
    } finally {
      _endDeletion([chapterId]);
      unawaited(_processQueue());
    }
  }

  Future<void> deleteVolume(int volumeId) async {
    final accountId = ref.read(activeLocalUserIdProvider);
    if (accountId == null) return;
    final generation = _generation;
    final volumesRepository = ref.read(volumesRepositoryProvider);
    final repository = ref.read(downloadRepositoryProvider);
    final ids = await volumesRepository.getChapterIds(volumeId: volumeId);

    _beginDeletion(ids);
    try {
      if (!_isStillActive(accountId, generation)) return;
      await _clearIds(accountId, generation, ids);
      if (!_isStillActive(accountId, generation)) return;
      await repository.deleteVolume(volumeId);
    } finally {
      _endDeletion(ids);
      unawaited(_processQueue());
    }
  }

  Future<void> deleteSeries(int seriesId) async {
    final accountId = ref.read(activeLocalUserIdProvider);
    if (accountId == null) return;
    final generation = _generation;
    final seriesRepository = ref.read(seriesRepositoryProvider);
    final repository = ref.read(downloadRepositoryProvider);
    final ids = await seriesRepository.allChapterIds(seriesId: seriesId);

    _beginDeletion(ids);
    try {
      if (!_isStillActive(accountId, generation)) return;
      await _clearIds(accountId, generation, ids);
      if (!_isStillActive(accountId, generation)) return;
      await repository.deleteSeries(seriesId: seriesId);
    } finally {
      _endDeletion(ids);
      unawaited(_processQueue());
    }
  }

  void _beginDeletion(List<int> chapterIds) {
    for (final chapterId in chapterIds) {
      _pendingDeletionIds.update(
        chapterId,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
  }

  void _endDeletion(List<int> chapterIds) {
    for (final chapterId in chapterIds) {
      final count = _pendingDeletionIds[chapterId];
      if (count == null) continue;
      if (count == 1) {
        _pendingDeletionIds.remove(chapterId);
      } else {
        _pendingDeletionIds[chapterId] = count - 1;
      }
    }
  }

  Future<void> _removeFromQueue(
    int accountId,
    int generation,
    Iterable<int> chapterIds,
  ) async {
    final current = await future;
    if (!_isStillActive(accountId, generation)) return;
    final queue = Set<int>.from(current.queueFor(accountId))
      ..removeAll(chapterIds);
    state = AsyncData(
      current.copyWith(
        queues: _replaceQueue(current.queues, accountId, queue),
      ),
    );
    await _persistQueue(accountId, queue);
  }

  Future<void> _cancelTasksFor(Iterable<int> chapterIds) async {
    final ids = chapterIds.toSet();
    final entries = _activeTasks.entries
        .where((entry) => ids.contains(entry.key))
        .toList();

    for (final entry in entries) {
      await entry.value.cancel();
      if (identical(_activeTasks[entry.key], entry.value)) {
        _activeTasks.remove(entry.key);
      }
    }
  }

  Future<void> _processQueue() async {
    if (_switching) return;
    if (_processing) {
      _processAgain = true;
      return;
    }
    _processing = true;
    try {
      try {
        if (!ref.mounted) return;
        if (ref.read(hasConnectionProvider).value != true) return;
        final generation = _generation;
        final accountId = ref.read(activeLocalUserIdProvider);
        final serverInstanceId = ref.read(activeServerInstanceIdProvider);
        if (accountId == null ||
            serverInstanceId == null ||
            _quiescedAccounts.contains(accountId)) {
          return;
        }

        final concurrentDownloads = await ref.read(
          downloadSettingsProvider.selectAsync(
            (state) => state.concurrentDownloads,
          ),
        );
        if (!_isStillActive(accountId, generation)) return;

        final activeCount = _activeTasks.length;
        final current = await future;
        if (!_isStillActive(accountId, generation)) return;

        final toStart = current
            .queueFor(accountId)
            .where(
              (i) =>
                  !_activeTasks.containsKey(i) &&
                  !_pendingDeletionIds.containsKey(i),
            )
            .take(max(0, concurrentDownloads - activeCount))
            .toList();

        if (toStart.isEmpty) return;

        final worker = await _acquireDownloadWorker(
          accountId: accountId,
          serverInstanceId: serverInstanceId,
          generation: generation,
        );
        if (!_isStillActive(accountId, generation)) return;

        final latest = state.value;
        if (latest == null || latest.activeAccountId != accountId) return;

        for (final chapterId in toStart) {
          if (_activeTasks.containsKey(chapterId) ||
              _pendingDeletionIds.containsKey(chapterId)) {
            continue;
          }
          if (!latest.queueFor(accountId).contains(chapterId)) continue;

          log.info(
            'starting download for chapter',
            attributes: {
              'chapter_id': chapterId,
              'account_id': accountId,
            },
          );

          unawaited(_startDownload(chapterId, worker, accountId, generation));
        }
      } on _DownloadAcquireCancelled {
        return;
      } catch (error, stacktrace) {
        log.error(
          'failed to process download queue',
          error: error,
          stacktrace: stacktrace,
        );
      }
    } finally {
      _processing = false;
      if (_processAgain && ref.mounted) {
        _processAgain = false;
        unawaited(_processQueue());
      }
    }
  }

  Future<void> _clearActiveTasks() async {
    final entries = _activeTasks.entries.toList();
    for (final entry in entries) {
      await entry.value.cancel();
      // A retry may register a new task for this chapter while cancel awaits.
      if (identical(_activeTasks[entry.key], entry.value)) {
        _activeTasks.remove(entry.key);
      }
    }
  }

  Future<void> _startDownload(
    int chapterId,
    DownloadWorker worker,
    int accountId,
    int generation,
  ) async {
    final requestId = _nextRequestId++;

    final download = worker.downloadChapter(
      requestId: requestId,
      chapterId: chapterId,
    );
    final task = CancelableOperation.fromFuture(
      download,
      onCancel: () {
        unawaited(worker.cancel(requestId).catchError((_) {}));
        return download.onError((_, _) {});
      },
    );

    _activeTasks[chapterId] = task;

    try {
      await task.valueOrCancellation();
      log.info(
        'download finished for chapter',
        attributes: {
          'chapter_id': chapterId,
          'account_id': accountId,
          'is_cancelled': task.isCanceled,
        },
      );
    } catch (e, stacktrace) {
      if (e is StateError &&
          (e.message == 'Closed' || e.message == 'DownloadWorker exited')) {
        _workerScopes.remove(worker);
        _requestProviderInvalidation();
      }
      log.error(
        'download failed for chapter',
        error: e,
        stacktrace: stacktrace,
        attributes: {
          'chapter_id': chapterId,
          'account_id': accountId,
        },
      );
    } finally {
      if (identical(_activeTasks[chapterId], task)) {
        _activeTasks.remove(chapterId);
      }

      if (!task.isCanceled && _isStillActive(accountId, generation)) {
        final current = await future;
        if (_isStillActive(accountId, generation)) {
          final queue = Set<int>.from(current.queueFor(accountId))
            ..remove(chapterId);
          state = AsyncData(
            current.copyWith(
              queues: _replaceQueue(current.queues, accountId, queue),
            ),
          );
          await _persistQueue(accountId, queue);
        }
      }

      if (ref.mounted) {
        unawaited(_processQueue());
      }
    }
  }

  Future<void> _clearIds(
    int accountId,
    int generation,
    List<int> chapterIds,
  ) async {
    await _removeFromQueue(accountId, generation, chapterIds);
    if (!_isStillActive(accountId, generation)) return;
    await _cancelTasksFor(chapterIds);
  }

  Future<void> _handleActiveAccountChange(int? previous, int? next) async {
    _cancelPendingAcquisitions();
    _requestProviderInvalidation();
    _startClosingWorkers(_workersForScope(previous, null));
    final generation = ++_generation;
    _switching = true;
    _quiescedAccounts.remove(previous);

    final oldState = state.value;
    final oldQueue = oldState?.queueFor(previous) ?? const <int>{};

    final oldTasks = _activeTasks.values.toList();
    _activeTasks.clear();
    for (final task in oldTasks) {
      unawaited(task.cancel().catchError((_) {}));
    }

    if (!ref.mounted || generation != _generation) return;

    final current = await future;
    if (!ref.mounted || generation != _generation) return;

    final queues = Map<int, Set<int>>.from(current.queues);
    if (previous != null && oldState != null) {
      if (oldQueue.isEmpty || _forgottenAccounts.contains(previous)) {
        queues.remove(previous);
      } else {
        queues[previous] = Set.unmodifiable(oldQueue);
      }
    }
    state = AsyncData(current.copyWith(queues: queues, activeAccountId: next));

    _switching = false;
    await _processQueue();
  }

  Future<void> _handleCredentialChange() async {
    _cancelPendingAcquisitions();
    _requestProviderInvalidation();
    _startClosingWorkers(
      _workersForScope(ref.read(activeLocalUserIdProvider), null),
    );
    final generation = ++_generation;
    _switching = true;

    final oldTasks = _activeTasks.values.toList();
    _activeTasks.clear();
    for (final task in oldTasks) {
      unawaited(task.cancel().catchError((_) {}));
    }

    if (!ref.mounted || generation != _generation) return;

    final current = await future;
    if (!ref.mounted || generation != _generation) return;

    state = AsyncData(
      current.copyWith(activeAccountId: ref.read(activeLocalUserIdProvider)),
    );
    _switching = false;
    await _processQueue();
  }

  Future<void> _quiesceForRemoval({
    required int serverInstanceId,
    required Set<int> accountIds,
  }) async {
    if (accountIds.isEmpty) return;
    final activeAccountId = ref.read(activeLocalUserIdProvider);
    final activeTarget =
        activeAccountId != null && accountIds.contains(activeAccountId);
    final workersToClose = _workerScopes.entries
        .where((entry) => accountIds.contains(entry.value.accountId))
        .map((entry) => entry.key)
        .toSet();
    if (!activeTarget && workersToClose.isEmpty) return;

    List<CancelableOperation<void>> tasks = const [];
    if (activeTarget) {
      _cancelPendingAcquisitions();
      _requestProviderInvalidation();
      _generation++;
      _quiescedAccounts.addAll(accountIds);
      tasks = _activeTasks.values.toList();
      _activeTasks.clear();
    }

    final taskCancellations = tasks.map((task) async {
      try {
        await task.cancel();
      } catch (_) {}
    }).toList();

    final closeFutures = <DownloadWorker, Future<void>>{
      for (final worker in workersToClose) worker: closeDownloadWorker(worker),
    };

    if (activeTarget) {
      await Future.wait(taskCancellations);
      await _waitForPendingQueueWrites();
    }

    Object? firstError;
    StackTrace? firstStack;
    for (final entry in closeFutures.entries) {
      try {
        await entry.value;
        _workerScopes.remove(entry.key);
      } catch (error, stacktrace) {
        firstError ??= error;
        firstStack ??= stacktrace;
      }
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstStack!);
    }
  }

  Future<void> _forgetAccounts(Set<int> accountIds) async {
    _forgottenAccounts.addAll(accountIds);
    _quiescedAccounts.removeAll(accountIds);
    _workerScopes.removeWhere(
      (_, scope) => accountIds.contains(scope.accountId),
    );
    final activeAccountId = ref.read(activeLocalUserIdProvider);
    if (activeAccountId != null && accountIds.contains(activeAccountId)) {
      _requestProviderInvalidation();
    }
    if (!ref.mounted) return;
    final current = state.value;
    if (current == null || !current.queues.keys.any(accountIds.contains)) {
      return;
    }
    final queues = Map<int, Set<int>>.from(current.queues)
      ..removeWhere((accountId, _) => accountIds.contains(accountId));
    state = AsyncData(current.copyWith(queues: queues));
  }

  Future<void> _resumeAfterQuiesce({
    required int serverInstanceId,
    required Set<int> accountIds,
  }) async {
    _quiescedAccounts.removeAll(accountIds);
    if (!ref.mounted) return;
    final activeAccountId = ref.read(activeLocalUserIdProvider);
    if (activeAccountId != null && accountIds.contains(activeAccountId)) {
      _requestProviderInvalidation();
    }
    if (activeAccountId == null ||
        _switching ||
        _quiescedAccounts.contains(activeAccountId)) {
      return;
    }
    unawaited(_processQueue());
  }

  /// Removes queued chapter ids for all [accountIds] without affecting other
  /// accounts' persisted queues.
  Future<void> clearQueuesForAccounts(Iterable<int> accountIds) async {
    final ids = accountIds.toSet();
    if (ids.isEmpty) return;
    await _waitForPendingQueueWrites();
    final current = state.value;
    if (ref.mounted &&
        current != null &&
        current.queues.keys.any(ids.contains)) {
      final next = Map<int, Set<int>>.from(current.queues)
        ..removeWhere((accountId, _) => ids.contains(accountId));
      state = AsyncData(current.copyWith(queues: next));
    }
    final DownloadQueueRepository repository =
        _repository ?? await ref.read(downloadQueueRepositoryProvider.future);
    await repository.removeAccounts(ids);
  }

  void _listenConnectivity() {
    ref.listen(hasConnectionProvider, (prev, next) {
      next.whenData((good) async {
        if (prev != null && good != prev.value) {
          await _clearActiveTasks();
          if (good) await _processQueue();
        }
      });
    });
  }

  void _listenAppLifecycle() async {
    final observer = LifecycleOnResumeObserver(
      onResume: () async {
        await _clearActiveTasks();
        await _processQueue();
      },
    );
    WidgetsBinding.instance.addObserver(observer);
    ref.onDispose(() => WidgetsBinding.instance.removeObserver(observer));
  }

  void _listenDownloadSettings() {
    ref.listen(
      downloadSettingsProvider,
      (prev, next) async {
        next.whenData((next) async {
          if (next.concurrentDownloads != prev?.value?.concurrentDownloads) {
            await _clearActiveTasks();
            await _processQueue();
          }
        });
      },
    );
  }

  void _listenActiveScope() {
    ref.listen<int?>(activeLocalUserIdProvider, (previous, next) {
      if (next == _observedAccountId) return;
      _observedAccountId = next;
      unawaited(_handleActiveAccountChange(previous, next));
    });
    ref.listen<CredentialModel?>(activeCredentialProvider, (previous, next) {
      if (next == _observedCredential) return;
      _observedCredential = next;
      if (_switching) return;
      if (ref.read(activeLocalUserIdProvider) != _observedAccountId) return;
      unawaited(_handleCredentialChange());
    });
  }
}
