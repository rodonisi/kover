import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/riverpod/managers/download_manager/download_engine.dart';
import 'package:kover/utils/cancellation_token.dart';
import 'package:kover/utils/logging.dart';
import 'package:kover/utils/storage/storage_adapter.dart';

const _downloadWorkerShutdownCommand = 'shutdown';
const _downloadWorkerShutdownAck = 'shutdown_ack';
const _downloadWorkerShutdownTimeout = Duration(seconds: 4);

class _DownloadWorkerCloseHandle {
  Future<void>? future;
}

final _downloadWorkerCloseHandles = Expando<_DownloadWorkerCloseHandle>(
  'downloadWorkerClose',
);

/// Closes [worker] once while sharing an in-flight/successful close future.
/// Failed closes are cleared so a later retry can run again.
Future<void> closeDownloadWorker(DownloadWorker worker) {
  final handle = _downloadWorkerCloseHandles[worker] ??=
      _DownloadWorkerCloseHandle();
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

class const DownloadWorkerArgs({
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

/// A [DownloadWorker] is responsible for downloading chapter pages in a
/// separate context.
abstract class DownloadWorker {
  /// Spawns a new [DownloadWorker] instance. On web, it returns a
  /// [RootDownloadWorker], while on other platforms it returns an
  /// [IsolatedDownloadWorker].
  static Future<DownloadWorker> spawn({
    required String url,
    required String key,
    Map<String, String> customHeaders = const {},
    bool ignoreCertificateValidation = false,
    required int serverInstanceId,
    required int userId,
    String? storageNamespace,
    Duration handshakeTimeout = const Duration(seconds: 5),
    Duration shutdownTimeout = const Duration(seconds: 5),
  }) async {
    if (kIsWeb) {
      return RootDownloadWorker.fromCredentials(
        url: url,
        key: key,
        customHeaders: customHeaders,
        ignoreCertificateValidation: ignoreCertificateValidation,
        serverInstanceId: serverInstanceId,
        userId: userId,
        storageNamespace: storageNamespace,
      );
    }

    return await IsolatedDownloadWorker.spawn(
      url: url,
      key: key,
      customHeaders: customHeaders,
      ignoreCertificateValidation: ignoreCertificateValidation,
      serverInstanceId: serverInstanceId,
      userId: userId,
      storageNamespace: storageNamespace,
      handshakeTimeout: handshakeTimeout,
      shutdownTimeout: shutdownTimeout,
    );
  }

  /// Downloads every page of chapter [chapterId].
  ///
  /// [requestId] identifies this invocation so that late results or
  /// cancellations cannot affect a newer download of the same chapter.
  Future<void> downloadChapter({
    required int requestId,
    required int chapterId,
  });

  /// Cancels the in-flight download identified by [requestId], if any.
  Future<void> cancel(int requestId);

  /// Closes the worker and releases any resources associated with it.
  Future<void> close();
}

/// A [DownloadWorker] that runs downloads in the main isolate.
class RootDownloadWorker implements DownloadWorker {
  final DownloadEngine _engine;
  final Map<int, CancellationToken> _tokens = {};
  final Map<int, Completer<void>> _pending = {};
  Future<void>? _closeFuture;
  bool _closed = false;

  new _(this._engine);

  @visibleForTesting
  factory withEngine(DownloadEngine engine) => RootDownloadWorker._(engine);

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
    final engine = DownloadEngine.fromCredentials(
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
    return RootDownloadWorker._(engine);
  }

  @override
  Future<void> downloadChapter({
    required int requestId,
    required int chapterId,
  }) {
    if (_closed) return Future.error(StateError('Closed'));
    final token = CancellationToken();
    _tokens[requestId] = token;
    final completer = Completer<void>();
    _pending[requestId] = completer;
    unawaited(
      _engine
          .downloadChapter(chapterId: chapterId, cancellationToken: token)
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
            _tokens.remove(requestId);
            _pending.remove(requestId);
          }),
    );
    return completer.future;
  }

  @override
  Future<void> cancel(int requestId) {
    if (_closed) return Future.error(StateError('Closed'));
    _tokens.remove(requestId)?.cancel();
    return Future.value();
  }

  @override
  Future<void> close() {
    final existing = _closeFuture;
    if (existing != null) return existing;
    _closed = true;
    final pending = _pending.values.toList();
    _pending.clear();
    for (final token in _tokens.values) {
      token.cancel();
    }
    _tokens.clear();
    late final Future<void> future;
    future = _close(pending).catchError((Object error, StackTrace stacktrace) {
      if (identical(_closeFuture, future)) _closeFuture = null;
      Error.throwWithStackTrace(error, stacktrace);
    });
    _closeFuture = future;
    return future;
  }

  Future<void> _close(List<Completer<void>> pending) async {
    try {
      await _engine.close();
    } finally {
      for (final completer in pending) {
        if (!completer.isCompleted) {
          completer.completeError(CancellationException());
        }
      }
      log.debug('RootDownloadWorker closed');
    }
  }
}

/// A [DownloadWorker] that runs downloads in a separate worker isolate.
class IsolatedDownloadWorker implements DownloadWorker {
  final SendPort _sendPort;
  final ReceivePort _receivePort;
  final Isolate _isolate;
  final RawReceivePort _exitPort;
  final Completer<void> _exitCompleter;
  final Duration _shutdownTimeout;
  final Completer<bool> _shutdownResult = Completer<bool>();
  final Map<int, Completer<void>> _running = {};
  Future<void>? _closeFuture;
  bool _closed = false;
  bool _exited = false;

  IsolatedDownloadWorker._(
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
        final pending = _running.values.toList();
        _running.clear();
        for (final completer in pending) {
          if (!completer.isCompleted) {
            completer.completeError(StateError('DownloadWorker exited'));
          }
        }
      }),
    );
  }

  @visibleForTesting
  factory IsolatedDownloadWorker.test({
    required ReceivePort receivePort,
    required SendPort sendPort,
    required Isolate isolate,
    required RawReceivePort exitPort,
    required Completer<void> exitCompleter,
    Duration shutdownTimeout = const Duration(seconds: 5),
  }) => IsolatedDownloadWorker._(
    receivePort,
    sendPort,
    isolate,
    exitPort,
    exitCompleter,
    shutdownTimeout,
  );

  @override
  Future<void> downloadChapter({
    required int requestId,
    required int chapterId,
  }) {
    if (_closed || _exited || _exitCompleter.isCompleted) {
      return Future.error(StateError('Closed'));
    }
    if (_running.containsKey(requestId)) {
      return Future.error(StateError('Duplicate request'));
    }

    final completer = Completer<void>();
    _running[requestId] = completer;
    try {
      _sendPort.send((requestId, chapterId));
    } catch (error) {
      _running.remove(requestId);
      return Future.error(error);
    }
    return completer.future;
  }

  @override
  Future<void> cancel(int requestId) {
    if (_closed || _exited || _exitCompleter.isCompleted) {
      return Future.error(StateError('Closed'));
    }
    if (!_running.containsKey(requestId)) return Future.value();
    try {
      _sendPort.send((requestId, null));
    } catch (error) {
      return Future.error(error);
    }
    return Future.value();
  }

  void _handleFromIsolate(dynamic message) {
    if (message is (String, bool) && message.$1 == _downloadWorkerShutdownAck) {
      if (!_shutdownResult.isCompleted) {
        _shutdownResult.complete(message.$2);
      }
      return;
    }

    if (message is! (int, Object?)) return;
    final (int requestId, Object? response) = message;
    final completer = _running.remove(requestId);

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
    final pending = _running.values.toList();
    _running.clear();

    if (_exited || _exitCompleter.isCompleted) {
      _receivePort.close();
      _exitPort.close();
      _errorPending(pending);
      return;
    }

    var sendFailed = false;
    try {
      _sendPort.send(_downloadWorkerShutdownCommand);
    } catch (_) {
      sendFailed = true;
    }
    if (sendFailed) {
      _isolate.kill(priority: Isolate.immediate);
      _exited = true;
      _receivePort.close();
      _exitPort.close();
      _errorPending(pending);
      throw StateError('DownloadWorker shutdown failed');
    }

    final timeoutCompleter = Completer<void>();
    final timer = Timer(_shutdownTimeout, () {
      if (!timeoutCompleter.isCompleted) timeoutCompleter.complete();
    });
    var clean = false;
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
      log.debug('DownloadWorker closed');
      return;
    }
    _errorPending(pending);
    throw StateError('DownloadWorker shutdown failed or timed out');
  }

  void _errorPending(List<Completer<void>> pending) {
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.completeError(CancellationException());
      }
    }
  }

  static Future<DownloadWorker> spawn({
    required String url,
    required String key,
    Map<String, String> customHeaders = const {},
    bool ignoreCertificateValidation = false,
    required int serverInstanceId,
    required int userId,
    String? storageNamespace,
    Duration handshakeTimeout = const Duration(seconds: 5),
    Duration shutdownTimeout = const Duration(seconds: 5),
  }) async {
    final token = RootIsolateToken.instance;
    if (token == null) {
      throw Exception('RootIsolateToken is not available');
    }
    return _connectIsolate(
      spawnIsolate: (initPort) => Isolate.spawn(
        _startRemoteIsolate,
        DownloadWorkerArgs(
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
  static Future<IsolatedDownloadWorker> spawnTest({
    required Future<Isolate> Function(SendPort initPort) spawnIsolate,
    Duration handshakeTimeout = const Duration(seconds: 5),
    Duration shutdownTimeout = const Duration(seconds: 5),
  }) => _connectIsolate(
    spawnIsolate: spawnIsolate,
    handshakeTimeout: handshakeTimeout,
    shutdownTimeout: shutdownTimeout,
  );

  static Future<IsolatedDownloadWorker> _connectIsolate({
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
          StateError('DownloadWorker startup failed: $initialMessage'),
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
        connection.completeError(StateError('DownloadWorker isolate exited'));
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
          'DownloadWorker handshake timed out',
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
    return IsolatedDownloadWorker._(
      receivePort,
      sendPort,
      isolate,
      exitPort,
      exitCompleter,
      shutdownTimeout,
    );
  }

  static void _startRemoteIsolate(DownloadWorkerArgs args) {
    DownloadEngine? engine;
    try {
      BackgroundIsolateBinaryMessenger.ensureInitialized(args.rootIsolateToken);
      engine = DownloadEngine.fromCredentials(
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
    DownloadWorkerArgs args,
    DownloadEngine engine,
  ) {
    final tokens = <int, CancellationToken>{};
    final activeTasks = <Future<void>>{};

    receivePort.listen((message) async {
      if (message == _downloadWorkerShutdownCommand) {
        final pending = activeTasks.toList();
        for (final token in tokens.values) {
          token.cancel();
        }
        tokens.clear();
        var stopped = true;
        try {
          await engine.close();
        } catch (_) {
          stopped = false;
        }
        if (pending.isNotEmpty) {
          try {
            await Future.wait(
              pending.map((task) async {
                try {
                  await task;
                } catch (_) {}
              }),
            ).timeout(_downloadWorkerShutdownTimeout);
          } on TimeoutException {
            stopped = false;
          }
        }
        args.sendPort.send((_downloadWorkerShutdownAck, stopped));
        receivePort.close();
        return;
      }

      final (int requestId, int? chapterId) = message as (int, int?);

      if (chapterId == null) {
        tokens.remove(requestId)?.cancel();
        return;
      }

      final token = CancellationToken();
      tokens[requestId] = token;

      late final Future<void> task;
      task = () async {
        try {
          await engine.downloadChapter(
            chapterId: chapterId,
            cancellationToken: token,
          );
          args.sendPort.send((requestId, null));
        } catch (e, stacktrace) {
          args.sendPort.send((
            requestId,
            RemoteError(e.toString(), stacktrace.toString()),
          ));
        } finally {
          tokens.remove(requestId);
        }
      }();
      activeTasks.add(task);
      unawaited(task.whenComplete(() => activeTasks.remove(task)));
    });
  }
}
