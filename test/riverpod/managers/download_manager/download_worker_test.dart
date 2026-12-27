import 'dart:async';
import 'dart:isolate';

import 'package:drift/native.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/riverpod/managers/download_manager/download_engine.dart';
import 'package:kover/riverpod/managers/download_manager/download_worker.dart';
import 'package:kover/riverpod/repository/download_repository.dart';
import 'package:kover/utils/cancellation_token.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

@GenerateNiceMocks([MockSpec<DownloadRepository>()])
import 'download_worker_test.mocks.dart';

void main() {
  test('keeps slow downloads alive and awaits explicit cancel', () {
    fakeAsync((async) {
      final repository = MockDownloadRepository();
      final engineDownload = Completer<void>();
      final tokens = <CancellationToken>[];

      when(
        repository.downloadChapter(
          chapterId: anyNamed('chapterId'),
          cancellationToken: anyNamed('cancellationToken'),
        ),
      ).thenAnswer((invocation) {
        tokens.add(
          invocation.namedArguments[#cancellationToken] as CancellationToken,
        );
        return engineDownload.future;
      });

      final worker = RootDownloadWorker.withEngine(
        DownloadEngine(downloadRepo: repository),
      );

      var completed = false;
      unawaited(
        worker.downloadChapter(requestId: 1, chapterId: 42).then((_) {
          completed = true;
        }),
      );

      async.elapse(const Duration(minutes: 6));
      expect(tokens.single.isCancelled, isFalse);
      unawaited(worker.cancel(1));
      async.flushMicrotasks();

      expect(tokens.single.isCancelled, isTrue);
      expect(completed, isFalse);

      engineDownload.complete();
      async.flushMicrotasks();

      expect(completed, isTrue);
    });
  });

  test(
    'close disposes client and leaves injected shared database open',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final repository = MockDownloadRepository();
      final database = AppDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      await database.customSelect('SELECT 1').get();
      var disposed = 0;
      final worker = RootDownloadWorker.withEngine(
        DownloadEngine(
          downloadRepo: repository,
          database: database,
          disposeClient: () => disposed++,
        ),
      );

      await worker.close();

      expect(disposed, 1);
      verify(repository.dispose()).called(1);
      expect(await database.customSelect('SELECT 1').get(), isNotEmpty);

      await worker.close();
      expect(disposed, 1);
    },
  );

  test('root close cancels pending download promptly', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final repository = MockDownloadRepository();
    final engineDownload = Completer<void>();
    when(
      repository.downloadChapter(
        chapterId: anyNamed('chapterId'),
        cancellationToken: anyNamed('cancellationToken'),
      ),
    ).thenAnswer((_) => engineDownload.future);
    final worker = RootDownloadWorker.withEngine(
      DownloadEngine(downloadRepo: repository),
    );
    final pending = worker.downloadChapter(requestId: 1, chapterId: 42);
    final pendingExpectation = expectLater(
      pending,
      throwsA(isA<CancellationException>()),
    );
    await pumpEventQueue();

    await worker.close();
    await pendingExpectation;
    await worker.close();
    await expectLater(worker.cancel(1), throwsStateError);
  });

  test(
    'isolated download worker acknowledges close and is idempotent',
    () async {
      final spawned = await spawnDownloadFakeIsolate('delayed_shutdown');
      final worker = spawned.worker;

      await worker.downloadChapter(requestId: 1, chapterId: 2);
      await worker.close();
      await worker.close();
      await expectLater(
        worker.downloadChapter(requestId: 2, chapterId: 3),
        throwsStateError,
      );
      await expectLater(worker.cancel(1), throwsStateError);
    },
  );

  test(
    'isolated download worker errors pending download on isolate exit',
    () async {
      final spawned = await spawnDownloadFakeIsolate('exit_on_request');
      final worker = spawned.worker;
      final pending = worker.downloadChapter(requestId: 1, chapterId: 2);
      final pendingExpectation = expectLater(pending, throwsStateError);

      await spawned.exitCompleter.future.timeout(const Duration(seconds: 1));
      await pendingExpectation;
      await expectLater(worker.cancel(1), throwsStateError);
      await worker.close();
    },
  );

  test(
    'isolated download worker fails close on non-ok ack or timeout',
    () async {
      final falseAck = await spawnDownloadFakeIsolate('ack_false');
      await expectLater(falseAck.worker.close(), throwsStateError);
      await falseAck.worker.close();

      final hang = await spawnDownloadFakeIsolate(
        'hang_shutdown',
        shutdownTimeout: const Duration(milliseconds: 50),
      );
      await expectLater(
        hang.worker.close().timeout(const Duration(seconds: 1)),
        throwsStateError,
      );
      await hang.worker.close();
    },
  );

  test('isolated download worker reports spawn startup failure', () async {
    await expectLater(
      IsolatedDownloadWorker.spawnTest(
        spawnIsolate: (initPort) =>
            Isolate.spawn(_downloadStartupFailureIsolate, initPort),
        handshakeTimeout: const Duration(seconds: 1),
      ).timeout(const Duration(seconds: 1)),
      throwsA(isA<StateError>()),
    );
  });

  test('isolated download worker handshake times out', () async {
    await expectLater(
      IsolatedDownloadWorker.spawnTest(
        spawnIsolate: (initPort) =>
            Isolate.spawn(_downloadNoHandshakeIsolate, initPort),
        handshakeTimeout: const Duration(milliseconds: 50),
      ).timeout(const Duration(seconds: 1)),
      throwsA(isA<TimeoutException>()),
    );
  });
}

void _downloadStartupFailureIsolate(SendPort initPort) {
  initPort.send('startup_error: failed');
}

void _downloadNoHandshakeIsolate(SendPort initPort) {
  final receivePort = ReceivePort();
  receivePort.listen((_) {});
}

void _fakeDownloadIsolate((SendPort, String) args) {
  final (parentPort, mode) = args;
  final receivePort = ReceivePort();
  parentPort.send(receivePort.sendPort);
  if (mode == 'exit_after_connect') {
    Future<void>.delayed(const Duration(milliseconds: 20), receivePort.close);
    return;
  }
  receivePort.listen((message) {
    if (message == 'shutdown') {
      switch (mode) {
        case 'delayed_shutdown':
          Future<void>.delayed(const Duration(milliseconds: 20), () {
            parentPort.send(('shutdown_ack', true));
            receivePort.close();
          });
        case 'ack_false':
          parentPort.send(('shutdown_ack', false));
          receivePort.close();
        case 'hang_shutdown':
          break;
        default:
          parentPort.send(('shutdown_ack', true));
          receivePort.close();
      }
      return;
    }

    if (mode == 'exit_on_request') {
      Isolate.exit();
    }
    if (mode == 'hang_download') return;
    final (int requestId, int? chapterId) = message as (int, int?);
    if (chapterId == null) return;
    parentPort.send((requestId, null));
  });
}

Future<({IsolatedDownloadWorker worker, Completer<void> exitCompleter})>
spawnDownloadFakeIsolate(
  String mode, {
  Duration handshakeTimeout = const Duration(seconds: 1),
  Duration shutdownTimeout = const Duration(milliseconds: 100),
}) async {
  final initPort = RawReceivePort();
  final connection = Completer<(ReceivePort, SendPort)>();
  initPort.handler = (initialMessage) {
    if (connection.isCompleted) return;
    final port = initialMessage as SendPort;
    connection.complete((
      ReceivePort.fromRawReceivePort(initPort),
      port,
    ));
  };
  final isolate = await Isolate.spawn(
    _fakeDownloadIsolate,
    (initPort.sendPort, mode),
  );
  final exitPort = RawReceivePort();
  final exitCompleter = Completer<void>();
  exitPort.handler = (_) {
    if (!exitCompleter.isCompleted) exitCompleter.complete();
  };
  isolate.addOnExitListener(exitPort.sendPort);
  final (receivePort, sendPort) = await connection.future.timeout(
    handshakeTimeout,
  );
  final worker = IsolatedDownloadWorker.test(
    receivePort: receivePort,
    sendPort: sendPort,
    isolate: isolate,
    exitPort: exitPort,
    exitCompleter: exitCompleter,
    shutdownTimeout: shutdownTimeout,
  );
  return (worker: worker, exitCompleter: exitCompleter);
}
