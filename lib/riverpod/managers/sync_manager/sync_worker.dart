import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_engine.dart';
import 'package:kover/utils/logging.dart';

class const SyncWorkerArgs({
  required final SendPort sendPort,
  required final RootIsolateToken rootIsolateToken,
  required final String url,
  required final String key,
  required final Map<String, String> customHeaders,
  required final bool ignoreCertificateValidation,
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
  }) async {
    if (kIsWeb) {
      return RootSyncWorker.fromCredentials(
        url: url,
        key: key,
        customHeaders: customHeaders,
        ignoreCertificateValidation: ignoreCertificateValidation,
      );
    }

    return await IsolatedSyncWorker.spawn(
      url: url,
      key: key,
      customHeaders: customHeaders,
      ignoreCertificateValidation: ignoreCertificateValidation,
    );
  }

  /// Runs the given [phase] in the worker context.
  Future<void> runPhase(SyncPhase phase);

  /// Closes the worker and releases any resources associated with it.
  void close();
}

/// A [SyncWorker] that runs sync operations in the main isolate.
class RootSyncWorker implements SyncWorker {
  final SyncEngine _engine;

  new _(this._engine);

  factory fromCredentials({
    required String url,
    required String key,
    Map<String, String> customHeaders = const {},
    bool ignoreCertificateValidation = false,
  }) {
    final engine = SyncEngine.fromCredentials(
      url: url,
      apiKey: key,
      customHeaders: customHeaders,
      ignoreCertificateValidation: ignoreCertificateValidation,
    );
    return RootSyncWorker._(engine);
  }

  @override
  Future<void> runPhase(SyncPhase phase) => _engine.runPhase(phase);

  @override
  void close() {
    unawaited(_engine.close());
    log.debug('NativeSyncWorker closed');
  }
}

/// A [SyncWorker] that runs sync operations in a separate worker isolate.
class IsolatedSyncWorker implements SyncWorker {
  final SendPort _sendPort;
  final ReceivePort _receivePort;
  final Map<SyncPhase, Completer<void>> _runningPhases = {};
  bool _closed = false;

  new _(this._receivePort, this._sendPort) {
    _receivePort.listen(_handleFromIsolate);
  }

  @visibleForTesting
  factory fromPorts(ReceivePort receivePort, SendPort sendPort) =>
      IsolatedSyncWorker._(receivePort, sendPort);

  @override
  Future<void> runPhase(SyncPhase phase) async {
    if (_closed) throw StateError('Closed');

    if (_runningPhases.containsKey(phase)) return;

    final completer = Completer<void>();
    _runningPhases[phase] = completer;
    _sendPort.send(phase);
    return completer.future;
  }

  void _handleFromIsolate(Object? message) {
    switch (message) {
      case (final SyncPhase phase, final Object? response):
        final completer = _runningPhases.remove(phase);
        if (response is RemoteError) {
          completer?.completeError(response);
        } else {
          completer?.complete();
        }
      case [final Object? error, final Object? stackTrace]:
        final remoteError = RemoteError('$error', '${stackTrace ?? ''}');
        log.error('sync worker isolate crashed', error: remoteError);
        _failAndClose(remoteError);
      case null:
        final exitError = StateError('Sync worker isolate exited unexpectedly');
        log.error('sync worker isolate exited', error: exitError);
        _failAndClose(exitError);
    }
  }

  void _failAndClose(Object error) {
    if (_closed) return;
    _closed = true;
    final pending = _runningPhases.values.toList();
    _runningPhases.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) completer.completeError(error);
    }
    _receivePort.close();
  }

  @override
  void close() {
    if (_closed) return;
    _sendPort.send('shutdown');
    _failAndClose(StateError('Closed'));
    log.debug('SyncWorker closed');
  }

  static Future<SyncWorker> spawn({
    required String url,
    required String key,
    Map<String, String> customHeaders = const {},
    bool ignoreCertificateValidation = false,
  }) async {
    final token = RootIsolateToken.instance;
    if (token == null) {
      throw Exception('RootIsolateToken is not available');
    }

    final initPort = RawReceivePort();
    final connection = Completer<(ReceivePort, SendPort)>.sync();
    initPort.handler = (Object? initialMessage) {
      if (connection.isCompleted) return;
      switch (initialMessage) {
        case final SendPort port:
          connection.complete((
            ReceivePort.fromRawReceivePort(initPort),
            port,
          ));
        case [final Object? error, final Object? stackTrace]:
          initPort.close();
          connection.completeError(
            RemoteError('$error', '${stackTrace ?? ''}'),
          );
        default:
          initPort.close();
          connection.completeError(
            StateError('Sync worker isolate exited before initialization'),
          );
      }
    };

    try {
      final isolate = await Isolate.spawn(
        _startRemoteIsolate,
        SyncWorkerArgs(
          sendPort: initPort.sendPort,
          rootIsolateToken: token,
          url: url,
          key: key,
          customHeaders: customHeaders,
          ignoreCertificateValidation: ignoreCertificateValidation,
        ),
        paused: true,
        onError: initPort.sendPort,
        onExit: initPort.sendPort,
      );
      isolate.resume(isolate.pauseCapability!);
    } on Object {
      initPort.close();
      rethrow;
    }

    final (ReceivePort receivePort, SendPort sendPort) =
        await connection.future;

    return IsolatedSyncWorker._(receivePort, sendPort);
  }

  static void _startRemoteIsolate(SyncWorkerArgs args) {
    BackgroundIsolateBinaryMessenger.ensureInitialized(args.rootIsolateToken);
    final engine = SyncEngine.fromCredentials(
      url: args.url,
      apiKey: args.key,
      customHeaders: args.customHeaders,
      ignoreCertificateValidation: args.ignoreCertificateValidation,
    );
    final receivePort = ReceivePort();
    _handleCommandsToIsolate(receivePort, engine, args.sendPort);
    args.sendPort.send(receivePort.sendPort);
  }

  static void _handleCommandsToIsolate(
    ReceivePort receivePort,
    SyncEngine engine,
    SendPort sendPort,
  ) {
    receivePort.listen((message) async {
      if (message == 'shutdown') {
        try {
          await engine.close();
        } finally {
          receivePort.close();
        }
        return;
      }

      final phase = message as SyncPhase;
      try {
        await engine.runPhase(phase);
        sendPort.send((phase, null));
      } catch (e, stacktrace) {
        sendPort.send((
          phase,
          RemoteError(e.toString(), stacktrace.toString()),
        ));
      }
    });
  }
}
