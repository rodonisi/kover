import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_engine.dart';
import 'package:kover/utils/logging.dart';
import 'package:kover/utils/storage/storage_adapter.dart';

const _syncWorkerShutdownCommand = 'shutdown';
const _syncWorkerShutdownAck = 'shutdown_ack';

class _WorkerCloseHandle {
  Future<void>? future;
}

final _syncWorkerCloseHandles = Expando<_WorkerCloseHandle>('syncWorkerClose');

/// Closes [worker] once while sharing an in-flight/successful close future.
/// Failed closes are cleared so a later retry can run again.
Future<void> closeSyncWorker(SyncWorker worker) {
  final handle = _syncWorkerCloseHandles[worker] ??= _WorkerCloseHandle();
  final existing = handle.future;
  if (existing != null) return existing;
  final future = Future<void>.sync(worker.close);
  handle.future = future;
  unawaited(
    future.catchError((_) {
      if (identical(handle.future, future)) handle.future = null;
    }),
  );
  return future;
}

class const SyncWorkerArgs({
  required final SendPort sendPort,
  required final RootIsolateToken rootIsolateToken,
  required final String url,
  required final String key,
  required final Map<String, String> customHeaders,
  required final bool ignoreCertificateValidation,
  required final int serverInstanceId,
  required final int userId,
  final String? storageNamespace,
});

/// A [SyncWorker] is responsible for running sync operations in a separate
/// context.
abstract class SyncWorker {
  /// Spawns a new [SyncWorker] instance. On web, it returns a [RootSyncWorker],
  /// while on other platforms it returns an [IsolatedSyncWorker].
  static Future<SyncWorker> spawn({
    required String url,
    required String key,
    Map<String, String> customHeaders = const {},
    bool ignoreCertificateValidation = false,
    required int serverInstanceId,
    required int userId,
    String? storageNamespace,
    Duration shutdownTimeout = const Duration(seconds: 5),
    Duration handshakeTimeout = const Duration(seconds: 5),
  }) async {
    if (kIsWeb) {
      return RootSyncWorker.fromCredentials(
        url: url,
        key: key,
        customHeaders: customHeaders,
        ignoreCertificateValidation: ignoreCertificateValidation,
        serverInstanceId: serverInstanceId,
        userId: userId,
        storageNamespace: storageNamespace,
      );
    }

    return await IsolatedSyncWorker.spawn(
      url: url,
      key: key,
      customHeaders: customHeaders,
      ignoreCertificateValidation: ignoreCertificateValidation,
      serverInstanceId: serverInstanceId,
      userId: userId,
      storageNamespace: storageNamespace,
      shutdownTimeout: shutdownTimeout,
      handshakeTimeout: handshakeTimeout,
    );
  }

  /// Runs the given [phase] in the worker context.
  Future<void> runPhase(SyncPhase phase);

  /// Closes the worker and releases any resources associated with it.
  ///
  /// Throws when shutdown cannot stop in-flight work cleanly.
  Future<void> close();
}

/// A [SyncWorker] that runs sync operations in the main isolate.
class RootSyncWorker implements SyncWorker {
  final SyncEngine _engine;
  final Set<Completer<void>> _pendingRuns = {};
  Future<void>? _closeFuture;
  bool _closed = false;

  new _(this._engine);

  @visibleForTesting
  factory RootSyncWorker.withEngine(SyncEngine engine) =>
      RootSyncWorker._(engine);

  factory fromCredentials({
    required String url,
    required String key,
    Map<String, String> customHeaders = const {},
    bool ignoreCertificateValidation = false,
    required int serverInstanceId,
    required int userId,
    String? storageNamespace,
    AppDatabase? database,
    StorageAdapter? baseStorage,
  }) {
    final engine = SyncEngine.fromCredentials(
      url: url,
      apiKey: key,
      customHeaders: customHeaders,
      ignoreCertificateValidation: ignoreCertificateValidation,
      serverInstanceId: serverInstanceId,
      userId: userId,
      storageNamespace: storageNamespace,
      database: database,
      baseStorage: baseStorage,
    );
    return RootSyncWorker._(engine);
  }

  @override
  Future<void> runPhase(SyncPhase phase) {
    if (_closed) return Future.error(StateError('Closed'));
    final completer = Completer<void>();
    _pendingRuns.add(completer);
    unawaited(
      _engine
          .runPhase(phase)
          .then<void>(
            (_) {
              if (!completer.isCompleted) completer.complete();
            },
            onError: (Object error, StackTrace stacktrace) {
              if (!completer.isCompleted) {
                completer.completeError(error, stacktrace);
              }
            },
          )
          .whenComplete(() {
            _pendingRuns.remove(completer);
          }),
    );
    return completer.future;
  }

  @override
  Future<void> close() {
    final existing = _closeFuture;
    if (existing != null) return existing;
    _closed = true;
    late final Future<void> future;
    future = _close().catchError((Object error, StackTrace stacktrace) {
      if (identical(_closeFuture, future)) _closeFuture = null;
      Error.throwWithStackTrace(error, stacktrace);
    });
    _closeFuture = future;
    return future;
  }

  Future<void> _close() async {
    final pending = _pendingRuns.toList();
    final stopped = await _engine.close();
    if (stopped) {
      await Future<void>.microtask(() {});
    }
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('SyncWorker closed'));
      }
    }
    if (!stopped) {
      throw StateError('SyncWorker shutdown timed out');
    }
    log.debug('NativeSyncWorker closed');
  }
}

/// A [SyncWorker] that runs sync operations in a separate worker isolate.
class IsolatedSyncWorker implements SyncWorker {
  final SendPort _sendPort;
  final ReceivePort _receivePort;
  final Isolate _isolate;
  final RawReceivePort _exitPort;
  final Completer<void> _exitCompleter;
  final Completer<bool> _shutdownResult = Completer<bool>();
  final Duration _shutdownTimeout;
  final Map<SyncPhase, Completer<void>> _runningPhases = {};
  Future<void>? _closeFuture;
  bool _closed = false;
  bool _exited = false;

  IsolatedSyncWorker._(
    this._receivePort,
    this._sendPort,
    this._isolate,
    this._exitPort,
    this._exitCompleter,
    this._shutdownTimeout,
  ) {
    _receivePort.listen(_handleFromIsolate);
    unawaited(
      _exitCompleter.future.then((_) {
        _exited = true;
        _closed = true;
        final pending = _runningPhases.values.toList();
        _runningPhases.clear();
        for (final completer in pending) {
          if (!completer.isCompleted) {
            completer.completeError(StateError('SyncWorker exited'));
          }
        }
      }),
    );
  }

  @visibleForTesting
  factory IsolatedSyncWorker.test({
    required ReceivePort receivePort,
    required SendPort sendPort,
    required Isolate isolate,
    required RawReceivePort exitPort,
    required Completer<void> exitCompleter,
    Duration shutdownTimeout = const Duration(seconds: 5),
  }) => IsolatedSyncWorker._(
    receivePort,
    sendPort,
    isolate,
    exitPort,
    exitCompleter,
    shutdownTimeout,
  );

  @override
  Future<void> runPhase(SyncPhase phase) {
    if (_closed || _exited || _exitCompleter.isCompleted) {
      return Future.error(StateError('Closed'));
    }

    if (_runningPhases.containsKey(phase)) return Future.value();

    final completer = Completer<void>();
    _runningPhases[phase] = completer;
    try {
      _sendPort.send(phase);
    } catch (error) {
      _runningPhases.remove(phase);
      return Future.error(error);
    }
    return completer.future;
  }

  void _handleFromIsolate(dynamic message) {
    if (message is (String, bool) && message.$1 == _syncWorkerShutdownAck) {
      if (!_shutdownResult.isCompleted) {
        _shutdownResult.complete(message.$2);
      }
      return;
    }

    if (message is! (SyncPhase, Object?)) return;
    final (phase, response) = message;
    final completer = _runningPhases.remove(phase);

    if (response is RemoteError) {
      completer?.completeError(response);
    } else {
      completer?.complete();
    }
  }

  @override
  Future<void> close() {
    final existing = _closeFuture;
    if (existing != null) return existing;
    late final Future<void> future;
    future = _close().catchError((Object error, StackTrace stacktrace) {
      if (identical(_closeFuture, future)) _closeFuture = null;
      Error.throwWithStackTrace(error, stacktrace);
    });
    _closeFuture = future;
    return future;
  }

  Future<void> _close() async {
    _closed = true;
    final pending = _runningPhases.values.toList();
    _runningPhases.clear();

    if (_exited || _exitCompleter.isCompleted) {
      _receivePort.close();
      _exitPort.close();
      _errorPending(pending);
      return;
    }

    var sendFailed = false;
    try {
      _sendPort.send(_syncWorkerShutdownCommand);
    } catch (_) {
      sendFailed = true;
    }

    if (sendFailed) {
      _exited = true;
      _isolate.kill(priority: Isolate.immediate);
      _receivePort.close();
      _exitPort.close();
      _errorPending(pending);
      throw StateError('SyncWorker shutdown failed');
    }

    final timeoutCompleter = Completer<void>();
    final timer = Timer(_shutdownTimeout, () {
      if (!timeoutCompleter.isCompleted) timeoutCompleter.complete();
    });
    bool clean = false;
    try {
      final outcome = await Future.any<int>([
        _shutdownResult.future.then((ok) => ok ? 0 : 1),
        timeoutCompleter.future.then((_) => 2),
      ]);
      if (outcome == 0) {
        clean = true;
      } else {
        if (!_exited) {
          _exited = true;
          _isolate.kill(priority: Isolate.immediate);
        }
      }
    } finally {
      timer.cancel();
    }

    _receivePort.close();
    _exitPort.close();
    if (clean) {
      await Future<void>.microtask(() {});
      _errorPending(pending);
      log.debug('SyncWorker closed');
      return;
    }
    _errorPending(pending);
    throw StateError('SyncWorker shutdown failed or timed out');
  }

  void _errorPending(List<Completer<void>> pending) {
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('Closed'));
      }
    }
  }

  static Future<SyncWorker> spawn({
    required String url,
    required String key,
    Map<String, String> customHeaders = const {},
    bool ignoreCertificateValidation = false,
    required int serverInstanceId,
    required int userId,
    String? storageNamespace,
    Duration shutdownTimeout = const Duration(seconds: 5),
    Duration handshakeTimeout = const Duration(seconds: 5),
  }) async {
    final token = RootIsolateToken.instance;
    if (token == null) {
      throw Exception('RootIsolateToken is not available');
    }

    return _connectIsolate(
      spawnIsolate: (initPort) => Isolate.spawn(
        _startRemoteIsolate,
        SyncWorkerArgs(
          sendPort: initPort,
          rootIsolateToken: token,
          url: url,
          key: key,
          customHeaders: customHeaders,
          ignoreCertificateValidation: ignoreCertificateValidation,
          serverInstanceId: serverInstanceId,
          userId: userId,
          storageNamespace: storageNamespace,
        ),
      ),
      handshakeTimeout: handshakeTimeout,
      shutdownTimeout: shutdownTimeout,
    );
  }

  @visibleForTesting
  static Future<IsolatedSyncWorker> spawnTest({
    required Future<Isolate> Function(SendPort initPort) spawnIsolate,
    Duration handshakeTimeout = const Duration(seconds: 5),
    Duration shutdownTimeout = const Duration(seconds: 5),
  }) => _connectIsolate(
    spawnIsolate: spawnIsolate,
    handshakeTimeout: handshakeTimeout,
    shutdownTimeout: shutdownTimeout,
  );

  static Future<IsolatedSyncWorker> _connectIsolate({
    required Future<Isolate> Function(SendPort initPort) spawnIsolate,
    required Duration handshakeTimeout,
    required Duration shutdownTimeout,
  }) async {
    final initPort = RawReceivePort();
    final connection = Completer<(ReceivePort, SendPort)>();
    initPort.handler = (initialMessage) {
      if (connection.isCompleted) return;
      if (initialMessage is SendPort) {
        connection.complete((
          ReceivePort.fromRawReceivePort(initPort),
          initialMessage,
        ));
      } else {
        connection.completeError(
          StateError('SyncWorker startup failed: $initialMessage'),
        );
      }
    };

    late final Isolate isolate;
    try {
      isolate = await spawnIsolate(initPort.sendPort);
    } on Object {
      initPort.close();
      rethrow;
    }

    final exitPort = RawReceivePort();
    final exitCompleter = Completer<void>();
    exitPort.handler = (_) {
      if (!exitCompleter.isCompleted) exitCompleter.complete();
      if (!connection.isCompleted) {
        connection.completeError(StateError('SyncWorker isolate exited'));
      }
    };
    isolate.addOnExitListener(exitPort.sendPort);

    final timeoutCompleter = Completer<void>();
    final timer = Timer(handshakeTimeout, () {
      if (!timeoutCompleter.isCompleted) timeoutCompleter.complete();
    });
    (ReceivePort, SendPort)? connectionResult;
    try {
      final outcome = await Future.any<int>([
        connection.future.then((result) {
          connectionResult = result;
          return 0;
        }),
        timeoutCompleter.future.then((_) => 1),
      ]);
      if (outcome != 0 || connectionResult == null) {
        isolate.kill(priority: Isolate.immediate);
        throw TimeoutException(
          'SyncWorker handshake timed out',
          handshakeTimeout,
        );
      }
    } on Object {
      initPort.close();
      exitPort.close();
      isolate.kill(priority: Isolate.immediate);
      rethrow;
    } finally {
      timer.cancel();
    }

    final (receivePort, sendPort) = connectionResult!;
    return IsolatedSyncWorker._(
      receivePort,
      sendPort,
      isolate,
      exitPort,
      exitCompleter,
      shutdownTimeout,
    );
  }

  static void _startRemoteIsolate(SyncWorkerArgs args) {
    SyncEngine? engine;
    try {
      BackgroundIsolateBinaryMessenger.ensureInitialized(args.rootIsolateToken);
      engine = SyncEngine.fromCredentials(
        url: args.url,
        apiKey: args.key,
        customHeaders: args.customHeaders,
        ignoreCertificateValidation: args.ignoreCertificateValidation,
        serverInstanceId: args.serverInstanceId,
        userId: args.userId,
        storageNamespace: args.storageNamespace,
      );
      final receivePort = ReceivePort();
      args.sendPort.send(receivePort.sendPort);
      _handleCommandsToIsolate(receivePort, args, engine);
    } catch (error) {
      args.sendPort.send('startup_error: $error');
      final createdEngine = engine;
      if (createdEngine != null) unawaited(createdEngine.close());
    }
  }

  static void _handleCommandsToIsolate(
    ReceivePort receivePort,
    SyncWorkerArgs args,
    SyncEngine engine,
  ) {
    receivePort.listen((message) async {
      if (message == _syncWorkerShutdownCommand) {
        var stopped = false;
        try {
          stopped = await engine.close();
        } catch (_) {
          stopped = false;
        }
        args.sendPort.send((_syncWorkerShutdownAck, stopped));
        receivePort.close();
        return;
      }

      final phase = message as SyncPhase;
      try {
        await engine.runPhase(phase);
        args.sendPort.send((phase, null));
      } catch (e, stacktrace) {
        args.sendPort.send((
          phase,
          RemoteError(e.toString(), stacktrace.toString()),
        ));
      }
    });
  }
}
