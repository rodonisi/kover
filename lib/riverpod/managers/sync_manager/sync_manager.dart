import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/riverpod/managers/active_work_coordinator.dart';
import 'package:kover/riverpod/providers/auth.dart';
import 'package:kover/riverpod/providers/connectivity.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/settings/download_settings.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_worker.dart';
import 'package:kover/utils/lifecycle.dart';
import 'package:kover/utils/logging.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'sync_manager.freezed.dart';
part 'sync_manager.g.dart';

class const _SyncAcquireCancelled();

class const _SyncAcquireTimedOut();

class _SyncWorkerFutureState {
  int pending = 0;
  bool accepted = false;
}

@freezed
sealed class SyncPhase with _$SyncPhase {
  const new _();

  const factory allSeries() = AllSeries;
  const factory metadata() = Metadata;
  const factory tocs() = Tocs;
  const factory onDeck() = OnDeck;
  const factory recentlyAdded() = RecentlyAdded;
  const factory recentlyUpdated() = RecentlyUpdated;
  const factory libraries() = Libraries;
  const factory progress() = Progress;
  const factory covers() = Covers;
  const factory wantToRead() = WantToRead;
  const factory bookmarks() = Bookmarks;
  const factory annotations() = Annotations;
  const factory collections() = Collections;
  const factory readingLists() = ReadingLists;
  const factory smartFilters() = SmartFilters;
  const factory sidenav() = Sidenav;
  const factory dashboard() = Dashboard;
  const factory refreshServerSettings() = RefreshServerSettings;
  const factory refreshServerFonts() = RefreshServerFonts;
  const factory refreshMetadata({required int seriesId}) = RefreshMetadata;
  const factory refreshCovers({required int seriesId}) = RefreshCovers;
  const factory refreshToc({required int chapterId}) = RefreshToc;
  const factory refreshChapterProgress({required int chapterId}) =
      RefreshChapterProgress;
  const factory refreshChapterAnnotations({required int chapterId}) =
      RefreshChapterAnnotations;
  const factory ensureDetailsAndProgress({required int seriesId}) =
      EnsureDetailsAndProgress;
  const factory seriesDetails() = SeriesDetails;

  Set<SyncPhase> get dependencies {
    return switch (this) {
      Libraries() ||
      Sidenav() ||
      RefreshServerSettings() ||
      RefreshServerFonts() ||
      RefreshMetadata() ||
      RefreshCovers() ||
      RefreshToc() ||
      RefreshChapterProgress() ||
      RefreshChapterAnnotations() => {},
      AllSeries() => {const .libraries()},
      SeriesDetails() => {const .allSeries()},
      Metadata() ||
      RecentlyAdded() ||
      RecentlyUpdated() ||
      WantToRead() ||
      Collections() ||
      ReadingLists() ||
      EnsureDetailsAndProgress() => {const .allSeries()},
      Tocs() ||
      Progress() ||
      Bookmarks() ||
      Annotations() => {const .allSeries(), const .seriesDetails()},
      SmartFilters() => {
        const .allSeries(),
        const .readingLists(),
        const .metadata(),
      },
      OnDeck() => {const .allSeries(), const .progress()},
      Covers() => {
        const .allSeries(),
        const .collections(),
        const .readingLists(),
        const .seriesDetails(),
      },
      Dashboard() => {const .smartFilters()},
    };
  }
}

@Riverpod(keepAlive: true)
SyncQuiesceGate syncQuiesceGate(Ref ref) => SyncQuiesceGate();

class SyncQuiesceGate {
  final Set<int> _quiescedAccounts = {};

  void markQuiesced(Iterable<int> accountIds) {
    _quiescedAccounts.addAll(accountIds);
  }

  void unmarkQuiesced(Iterable<int> accountIds) {
    _quiescedAccounts.removeAll(accountIds);
  }

  bool isQuiesced(int accountId) => _quiescedAccounts.contains(accountId);
}

/// Timeout for acquiring a spawned sync worker.
final syncWorkerAcquireTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 10),
);

/// Returns a future that resolves to a ready sync worker for the active scope.
///
/// This is intentionally a raw `Future` provider: invalidation replaces the
/// cached future without cancelling the underlying spawn, so the manager can
/// close a worker that arrives after its acquisition was abandoned.
final syncWorkerProvider = Provider<Future<SyncWorker>>((ref) {
  final account = ref.watch(activeAccountProvider);
  final credential = ref.watch(activeCredentialProvider);
  if (account == null || credential == null || credential.apiKey.isEmpty) {
    return Future.error(NoCredentialsException());
  }
  if (ref.read(syncQuiesceGateProvider).isQuiesced(account.id)) {
    return Future.error(StateError('SyncWorker quiesced'));
  }
  final future = SyncWorker.spawn(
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
            await closeSyncWorker(worker);
          } catch (_) {}
        },
        onError: (_) {},
      ),
    );
  });
  return future;
});

@freezed
sealed class SyncState with _$SyncState {
  const factory SyncState.idle() = IdleState;

  const factory SyncState.syncing({required Set<SyncPhase> phases}) =
      SyncingState;

  const factory SyncState.error({
    required SyncPhase phase,
    required Object error,
  }) = ErrorState;
}

@Riverpod(keepAlive: true)
class SyncManager extends _$SyncManager {
  final Set<SyncPhase> _queuedPhases = {};
  final Set<SyncPhase> _runningPhases = {};
  final Map<Future<void>, ({int? serverInstanceId, int? accountId})>
  _inFlightPhaseRuns = {};
  final Map<SyncWorker, ({int serverInstanceId, int accountId})> _workerScopes =
      {};
  final Map<Future<SyncWorker>, _SyncWorkerFutureState> _workerFutureStates =
      {};
  final Set<int> _quiescedAccounts = {};
  final Set<int> _pausedActiveAccounts = {};
  final Set<int> _deferredScopeSyncAccounts = {};
  Completer<void> _scopeCancel = Completer<void>();
  bool _quiescing = false;
  SyncWorker? _currentWorker;
  Future<SyncWorker>? _currentWorkerFuture;
  bool _currentWorkerFutureAccepted = false;
  int _generation = 0;
  int? _processingGeneration;
  bool _processAgain = false;
  int? _scopeAccountId;
  int? _scopeServerId;

  @override
  SyncState build() {
    _scopeAccountId = ref.read(activeLocalUserIdProvider);
    _scopeServerId = ref.read(activeServerInstanceIdProvider);
    _listenSession();
    _listenScope();
    _listenConnectivity();
    _listenAppLifecycle();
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
      _queuedPhases.clear();
      _runningPhases.clear();
      _processAgain = false;
    });

    return const SyncState.idle();
  }

  bool _isActiveScopeQuiesced() {
    if (_quiescing) return true;
    final activeAccountId = ref.read(activeLocalUserIdProvider);
    return activeAccountId != null &&
        _quiescedAccounts.contains(activeAccountId);
  }

  /// Perform full sync with server
  Future<void> fullSync() async {
    if (_isActiveScopeQuiesced()) return;
    final settings = await ref.read(downloadSettingsProvider.future);
    if (!ref.mounted || _isActiveScopeQuiesced()) return;

    _enqueuePhases({
      const .allSeries(),
      const .progress(),
      const .libraries(),
      const .onDeck(),
      const .recentlyUpdated(),
      const .recentlyAdded(),
      const .readingLists(),
      const .wantToRead(),
      const .bookmarks(),
      const .annotations(),
      const .sidenav(),
      const .dashboard(),
      const .smartFilters(),
      const .collections(),
      const .metadata(),
      const .tocs(),
      const .seriesDetails(),
      const .refreshServerSettings(),
      const .refreshServerFonts(),
      if (settings.downloadCovers) const .covers(),
    });
  }

  /// Sync libraries
  void syncLibraries() {
    _enqueuePhases({const .libraries()});
  }

  /// Sync collections
  void syncCollections() {
    _enqueuePhases({const .collections()});
  }

  /// Sync reading lists
  void syncReadingLists() {
    _enqueuePhases({const .readingLists()});
  }

  /// Sync progress
  void syncProgress() {
    _enqueuePhases({const .progress()});
  }

  /// Sync bookmarks
  void syncBookmarks() {
    _enqueuePhases({const .bookmarks()});
  }

  /// Sync annotations
  void syncAnnotations() {
    _enqueuePhases({const .annotations()});
  }

  /// Refresh metadata and details for series [seriesId]
  void refreshMetadataAndDetails({required int seriesId}) {
    _runPhase(.refreshMetadata(seriesId: seriesId));
  }

  /// Ensure series [seriesId] has details and progress if never fetched.
  void ensureDetailsAndProgress({required int seriesId}) {
    _runPhase(.ensureDetailsAndProgress(seriesId: seriesId));
  }

  /// Refresh covers for series [seriesId]
  void refreshCovers({required int seriesId}) {
    _runPhase(.refreshCovers(seriesId: seriesId));
  }

  /// Refresh chapter toc for chapter [chapterId]
  void refreshChapterToc({required int chapterId}) {
    _runPhase(.refreshToc(chapterId: chapterId));
  }

  /// Refresh reading progress for chapter [chapterId]
  Future<void> refreshChapterProgress({required int chapterId}) async {
    await _runPhase(.refreshChapterProgress(chapterId: chapterId));
  }

  /// Refresh annotations for chapter [chapterId]
  Future<void> refreshChapterAnnotations({required int chapterId}) async {
    await _runPhase(.refreshChapterAnnotations(chapterId: chapterId));
  }

  void _enqueuePhases(Set<SyncPhase> phases) {
    if (!ref.mounted || _isActiveScopeQuiesced()) return;
    _queuedPhases.addAll(phases);
    _processQueue();
  }

  Future<void> _processQueue() async {
    if (!ref.mounted ||
        _isActiveScopeQuiesced() ||
        _runningPhases.isNotEmpty ||
        _queuedPhases.isEmpty) {
      return;
    }

    final generation = _generation;
    if (_processingGeneration == generation) {
      _processAgain = true;
      return;
    }
    _processingGeneration = generation;
    try {
      while (generation == _generation && _queuedPhases.isNotEmpty) {
        final batch = _queuedPhases
            .where(
              (phase) => !phase.dependencies.any(
                (dep) =>
                    _queuedPhases.contains(dep) || _runningPhases.contains(dep),
              ),
            )
            .toSet();

        if (batch.isEmpty) {
          if (generation == _generation) {
            log.error(
              'sync queue deadlock: unsatisfiable dependencies',
              attributes: {'phases': _queuedPhases},
            );
            _queuedPhases.clear();
          }
          break;
        }

        final runs = batch.map(
          (phase) async {
            try {
              await _runPhase(phase);
            } catch (error, stacktrace) {
              log.error(
                'failed sync phase',
                error: error,
                stacktrace: stacktrace,
                attributes: {'phase': phase},
              );
            }
          },
        ).toList();
        await Future.wait(runs);
        if (generation != _generation) return;
        _queuedPhases.removeAll(batch);
      }

      if (generation == _generation &&
          _runningPhases.isEmpty &&
          _queuedPhases.isEmpty) {
        state = const SyncState.idle();
      }
    } finally {
      final wasCurrent = _processingGeneration == generation;
      if (wasCurrent) _processingGeneration = null;
      if (wasCurrent && _processAgain) {
        _processAgain = false;
        if (ref.mounted) unawaited(_processQueue());
      }
    }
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
    if (ref.mounted) ref.invalidate(syncWorkerProvider);
  }

  void _startClosingWorkers(Iterable<SyncWorker> workers) {
    for (final worker in workers.toList()) {
      void retire() {
        _workerScopes.remove(worker);
        if (identical(_currentWorker, worker)) _currentWorker = null;
      }

      unawaited(
        closeSyncWorker(worker).then(
          (_) => retire(),
          onError: (_) => retire(),
        ),
      );
    }
  }

  _SyncWorkerFutureState _watchWorkerFuture(Future<SyncWorker> future) {
    final existing = _workerFutureStates[future];
    if (existing != null) {
      existing.pending++;
      return existing;
    }
    final state = _SyncWorkerFutureState()
      ..accepted =
          identical(_currentWorkerFuture, future) &&
          _currentWorkerFutureAccepted
      ..pending = 1;
    _workerFutureStates[future] = state;
    return state;
  }

  void _releaseWorkerFuture(
    Future<SyncWorker> future,
    _SyncWorkerFutureState state, {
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
            await closeSyncWorker(worker);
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

  Iterable<SyncWorker> _workersForScope(int? accountId, int? serverInstanceId) {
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

  Future<SyncWorker> _acquireSyncWorker({
    required int generation,
    required int serverInstanceId,
    required int accountId,
  }) async {
    if (!ref.mounted || generation != _generation || _isActiveScopeQuiesced()) {
      throw const _SyncAcquireCancelled();
    }
    final cancelSignal = _scopeCancel.future;
    final acquireTimeout = ref.read(syncWorkerAcquireTimeoutProvider);
    final timeoutCompleter = Completer<void>();
    final timer = Timer(acquireTimeout, () {
      if (!timeoutCompleter.isCompleted) timeoutCompleter.complete();
    });
    final workerFuture = ref.read(syncWorkerProvider);
    if (!identical(_currentWorkerFuture, workerFuture)) {
      _currentWorkerFuture = workerFuture;
      _currentWorkerFutureAccepted = false;
    }
    final futureState = _watchWorkerFuture(workerFuture);
    var accepted = false;
    try {
      final result = await Future.any<Object?>([
        workerFuture.then<Object?>((worker) => worker),
        cancelSignal.then((_) => const _SyncAcquireCancelled()),
        timeoutCompleter.future.then((_) => const _SyncAcquireTimedOut()),
      ]);
      if (result is SyncWorker) {
        if (!ref.mounted ||
            generation != _generation ||
            _isActiveScopeQuiesced()) {
          try {
            await closeSyncWorker(result);
          } catch (_) {}
          throw const _SyncAcquireCancelled();
        }
        accepted = true;
        _workerScopes[result] = (
          serverInstanceId: serverInstanceId,
          accountId: accountId,
        );
        return result;
      }
      if (result is _SyncAcquireTimedOut) {
        throw TimeoutException(
          'Timed out acquiring sync worker',
          acquireTimeout,
        );
      }
      throw const _SyncAcquireCancelled();
    } finally {
      timer.cancel();
      _releaseWorkerFuture(workerFuture, futureState, accepted: accepted);
    }
  }

  Future<void> _runPhase(SyncPhase phase) {
    if (!ref.mounted || _isActiveScopeQuiesced()) return Future<void>.value();
    final scopeAccountId = ref.read(activeLocalUserIdProvider);
    final scopeServerId = ref.read(activeServerInstanceIdProvider);
    late final Future<void> run;
    run = _runPhaseBody(phase).whenComplete(() {
      _inFlightPhaseRuns.remove(run);
    });
    _inFlightPhaseRuns[run] = (
      serverInstanceId: scopeServerId,
      accountId: scopeAccountId,
    );
    return run;
  }

  Future<void> _runPhaseBody(
    SyncPhase phase,
  ) async {
    if (!ref.mounted || _isActiveScopeQuiesced()) return;
    final generation = _generation;
    final scopeAccountId = ref.read(activeLocalUserIdProvider);
    final scopeServerId = ref.read(activeServerInstanceIdProvider);
    if (scopeAccountId == null || scopeServerId == null) return;
    final loggedIn = ref.read(loginStatusProvider) == LoginStatus.loggedIn;
    final hasConnection = ref.read(hasConnectionProvider).value ?? false;
    if (!loggedIn || !hasConnection || _runningPhases.contains(phase)) return;

    _runningPhases.add(phase);
    state = SyncState.syncing(phases: Set.unmodifiable(_runningPhases));

    var failed = false;
    SyncWorker? worker;
    try {
      final acquired = await _acquireSyncWorker(
        generation: generation,
        serverInstanceId: scopeServerId,
        accountId: scopeAccountId,
      );
      worker = acquired;
      if (generation != _generation || !ref.mounted) {
        unawaited(closeSyncWorker(acquired).catchError((_) {}));
        return;
      }
      _currentWorker = acquired;
      await acquired.runPhase(phase);
    } catch (e, stacktrace) {
      if (generation != _generation || !ref.mounted) return;
      if (e is _SyncAcquireCancelled) return;
      if (e is StateError &&
          (e.message == 'Closed' || e.message == 'SyncWorker exited')) {
        final failedWorker = worker;
        if (failedWorker != null) {
          _workerScopes.remove(failedWorker);
          if (identical(_currentWorker, failedWorker)) _currentWorker = null;
        }
        _requestProviderInvalidation();
      }
      failed = true;
      state = SyncState.error(phase: phase, error: e);
      log.error(
        'failed sync phase',
        error: e,
        stacktrace: stacktrace,
        attributes: {'phase': phase},
      );
    } finally {
      if (generation == _generation && ref.mounted) {
        _runningPhases.remove(phase);
        if (!failed) {
          state = _runningPhases.isEmpty
              ? const SyncState.idle()
              : SyncState.syncing(phases: Set.unmodifiable(_runningPhases));
        }
      }
    }
  }

  void _resetForScopeChange() {
    _cancelPendingAcquisitions();
    _generation++;
    _queuedPhases.clear();
    _runningPhases.clear();
    _currentWorker = null;
    _processAgain = false;
    if (ref.mounted) {
      _requestProviderInvalidation();
      state = const SyncState.idle();
    }
  }

  Future<void> _quiesceForRemoval({
    required int serverInstanceId,
    required Set<int> accountIds,
  }) async {
    if (accountIds.isEmpty) return;
    final activeAccountId = ref.read(activeLocalUserIdProvider);
    final activeTarget =
        activeAccountId != null && accountIds.contains(activeAccountId);

    final matchingWorkers = _workerScopes.entries
        .where((entry) => accountIds.contains(entry.value.accountId))
        .map((entry) => entry.key)
        .toSet();
    final matchingRuns = _inFlightPhaseRuns.entries
        .where((entry) {
          final scope = entry.value;
          return scope.accountId != null &&
              accountIds.contains(scope.accountId);
        })
        .map((entry) => entry.key)
        .toSet();
    if (!activeTarget && matchingWorkers.isEmpty && matchingRuns.isEmpty) {
      return;
    }

    final wasActive =
        activeTarget &&
        (_runningPhases.isNotEmpty ||
            _queuedPhases.isNotEmpty ||
            _inFlightPhaseRuns.isNotEmpty ||
            state is SyncingState);
    if (activeTarget) {
      _quiescing = true;
      _quiescedAccounts.addAll(accountIds);
      ref.read(syncQuiesceGateProvider).markQuiesced(accountIds);
      if (wasActive) _pausedActiveAccounts.add(activeAccountId);
    }

    final workersToClose = {...matchingWorkers};
    if (activeTarget && _currentWorker != null) {
      workersToClose.add(_currentWorker!);
    }
    final pending = activeTarget
        ? _inFlightPhaseRuns.keys.toList()
        : matchingRuns.toList();
    if (activeTarget) _resetForScopeChange();
    try {
      if (activeTarget) _requestProviderInvalidation();
      if (workersToClose.isNotEmpty) {
        final closeFutures = <SyncWorker, Future<void>>{
          for (final worker in workersToClose) worker: closeSyncWorker(worker),
        };
        Object? firstError;
        StackTrace? firstStack;
        for (final entry in closeFutures.entries) {
          try {
            await entry.value;
            _workerScopes.remove(entry.key);
            if (identical(_currentWorker, entry.key)) {
              _currentWorker = null;
            }
          } catch (error, stacktrace) {
            firstError ??= error;
            firstStack ??= stacktrace;
          }
        }
        if (firstError != null) {
          Error.throwWithStackTrace(firstError, firstStack!);
        }
      }
      if (pending.isNotEmpty) {
        await Future.wait(
          pending.map((run) async {
            try {
              await run;
            } catch (_) {}
          }),
        );
      }
    } finally {
      if (activeTarget) _quiescing = false;
    }
  }

  Future<void> _resumeAfterQuiesce({
    required int serverInstanceId,
    required Set<int> accountIds,
  }) async {
    final paused = Set<int>.of(_pausedActiveAccounts);
    final deferred = Set<int>.of(_deferredScopeSyncAccounts);
    _quiescedAccounts.removeAll(accountIds);
    _pausedActiveAccounts.removeAll(accountIds);
    _deferredScopeSyncAccounts.removeAll(accountIds);
    ref.read(syncQuiesceGateProvider).unmarkQuiesced(accountIds);
    if (!ref.mounted) return;
    final activeAccountId = ref.read(activeLocalUserIdProvider);
    if (activeAccountId == null || !accountIds.contains(activeAccountId)) {
      return;
    }
    _requestProviderInvalidation();
    final shouldResume =
        paused.contains(activeAccountId) || deferred.contains(activeAccountId);
    if (shouldResume && ref.read(loginStatusProvider) == LoginStatus.loggedIn) {
      await fullSync();
    }
  }

  Future<void> _forgetAccounts(Set<int> accountIds) async {
    _quiescedAccounts.removeAll(accountIds);
    _pausedActiveAccounts.removeAll(accountIds);
    _deferredScopeSyncAccounts.removeAll(accountIds);
    _workerScopes.removeWhere(
      (_, scope) => accountIds.contains(scope.accountId),
    );
    ref.read(syncQuiesceGateProvider).unmarkQuiesced(accountIds);
    final activeAccountId = ref.read(activeLocalUserIdProvider);
    if (activeAccountId == null ||
        !_quiescedAccounts.contains(activeAccountId)) {
      _quiescing = false;
    }
    if (activeAccountId != null && accountIds.contains(activeAccountId)) {
      _requestProviderInvalidation();
    }
  }

  void _handleScopeChanged() {
    if (!ref.mounted) return;
    final accountId = ref.read(activeLocalUserIdProvider);
    final serverId = ref.read(activeServerInstanceIdProvider);
    if (accountId == _scopeAccountId && serverId == _scopeServerId) return;
    final previousAccountId = _scopeAccountId;
    final previousServerId = _scopeServerId;
    _scopeAccountId = accountId;
    _scopeServerId = serverId;
    if (accountId != null && _quiescedAccounts.contains(accountId)) {
      _deferredScopeSyncAccounts.add(accountId);
    }
    _startClosingWorkers(
      _workersForScope(previousAccountId, previousServerId),
    );
    _quiescing = false;
    _resetForScopeChange();
    if (ref.read(loginStatusProvider) == LoginStatus.loggedIn &&
        !_isActiveScopeQuiesced()) {
      unawaited(fullSync());
    }
  }

  void _listenScope() {
    ref.listen<int?>(activeLocalUserIdProvider, (_, _) {
      _handleScopeChanged();
    });
    ref.listen<int?>(activeServerInstanceIdProvider, (_, _) {
      _handleScopeChanged();
    });
  }

  void _listenSession() {
    ref.listen(loginStatusProvider, (prev, next) async {
      if (next == LoginStatus.loggedIn && prev != LoginStatus.loggedIn) {
        await fullSync();
      }
    });
    ref.listen(activeCredentialProvider, (prev, next) async {
      if (prev == next) return;
      if (_isActiveScopeQuiesced()) return;
      final accountId = ref.read(activeLocalUserIdProvider);
      final serverId = ref.read(activeServerInstanceIdProvider);
      if (accountId != _scopeAccountId || serverId != _scopeServerId) {
        return;
      }
      _startClosingWorkers(_workersForScope(_scopeAccountId, _scopeServerId));
      _resetForScopeChange();
      if (ref.read(loginStatusProvider) == LoginStatus.loggedIn) {
        await fullSync();
      }
    });
  }

  void _listenConnectivity() {
    ref.listen(hasConnectionProvider, (prev, next) {
      next.whenData((good) async {
        // skip update on first event as we are syncing already
        if (prev != null && good && good != prev.value) {
          await fullSync();
        }
      });
    });
  }

  void _listenAppLifecycle() {
    final observer = LifecycleOnResumeObserver(onResume: fullSync);
    WidgetsBinding.instance.addObserver(observer);
    ref.onDispose(() => WidgetsBinding.instance.removeObserver(observer));
  }
}
