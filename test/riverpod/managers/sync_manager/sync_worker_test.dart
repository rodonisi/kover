import 'dart:async';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_engine.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_worker.dart';
import 'package:kover/riverpod/repository/annotation_repository.dart';
import 'package:kover/riverpod/repository/book_repository.dart';
import 'package:kover/riverpod/repository/bookmark_repository.dart';
import 'package:kover/riverpod/repository/chapters_repository.dart';
import 'package:kover/riverpod/repository/collections_repository.dart';
import 'package:kover/riverpod/repository/libraries_repository.dart';
import 'package:kover/riverpod/repository/reader_repository.dart';
import 'package:kover/riverpod/repository/reading_lists_repository.dart';
import 'package:kover/riverpod/repository/series_repository.dart';
import 'package:kover/riverpod/repository/server_fonts_repository.dart';
import 'package:kover/riverpod/repository/server_settings_repository.dart';
import 'package:kover/riverpod/repository/smart_filters_repository.dart';
import 'package:kover/riverpod/repository/volumes_repository.dart';
import 'package:kover/riverpod/repository/want_to_read_repository.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

@GenerateNiceMocks([
  MockSpec<SeriesRepository>(),
  MockSpec<BookRepository>(),
  MockSpec<BookmarkRepository>(),
  MockSpec<AnnotationRepository>(),
  MockSpec<LibrariesRepository>(),
  MockSpec<WantToReadRepository>(),
  MockSpec<ReaderRepository>(),
  MockSpec<VolumesRepository>(),
  MockSpec<ChaptersRepository>(),
  MockSpec<ServerSettingsRepository>(),
  MockSpec<ServerFontsRepository>(),
  MockSpec<CollectionsRepository>(),
  MockSpec<ReadingListsRepository>(),
  MockSpec<SmartFiltersRepository>(),
])
import 'sync_worker_test.mocks.dart';

void _fakeSyncIsolate((SendPort, String) args) {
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
        case 'ack_ok':
          parentPort.send(('shutdown_ack', true));
          receivePort.close();
        case 'ack_false':
          parentPort.send(('shutdown_ack', false));
          receivePort.close();
        case 'hang':
          break;
        default:
          break;
      }
      return;
    }
    if (mode == 'exit_on_phase') {
      Isolate.exit();
    }
    if (mode == 'hang') return;
    parentPort.send((message, null));
  });
}

Future<({IsolatedSyncWorker worker, Completer<void> exitCompleter})>
_spawnFakeIsolate(
  String mode, {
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
    _fakeSyncIsolate,
    (initPort.sendPort, mode),
  );
  final exitPort = RawReceivePort();
  final exitCompleter = Completer<void>();
  exitPort.handler = (_) {
    if (!exitCompleter.isCompleted) exitCompleter.complete();
  };
  isolate.addOnExitListener(exitPort.sendPort);
  final (receivePort, sendPort) = await connection.future;
  final worker = IsolatedSyncWorker.test(
    receivePort: receivePort,
    sendPort: sendPort,
    isolate: isolate,
    exitPort: exitPort,
    exitCompleter: exitCompleter,
    shutdownTimeout: shutdownTimeout,
  );
  return (worker: worker, exitCompleter: exitCompleter);
}

SyncEngine _engine({
  required Future<void> Function() refreshAllSeries,
  Duration closeTimeout = const Duration(milliseconds: 50),
  void Function()? disposeClient,
}) {
  final series = MockSeriesRepository();
  when(series.refreshAllSeries()).thenAnswer((_) => refreshAllSeries());
  return SyncEngine(
    seriesRepo: series,
    bookRepo: MockBookRepository(),
    bookmarkRepo: MockBookmarkRepository(),
    annotationRepo: MockAnnotationRepository(),
    librariesRepo: MockLibrariesRepository(),
    wantToReadRepo: MockWantToReadRepository(),
    readerRepo: MockReaderRepository(),
    volumesRepo: MockVolumesRepository(),
    chaptersRepo: MockChaptersRepository(),
    serverSettingsRepo: MockServerSettingsRepository(),
    serverFontsRepo: MockServerFontsRepository(),
    collectionsRepo: MockCollectionsRepository(),
    readingListsRepo: MockReadingListsRepository(),
    smartFiltersRepo: MockSmartFiltersRepository(),
    disposeClient: disposeClient,
    closeTimeout: closeTimeout,
  );
}

void _noHandshakeSyncIsolate(SendPort initPort) {
  final receivePort = ReceivePort();
  receivePort.listen((_) {});
}

void _exitingSyncIsolate(SendPort initPort) {
  initPort.send('startup_error: failed');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('root worker close times out and fails pending phase future', () async {
    final pending = Completer<void>();
    var disposed = 0;
    final engine = _engine(
      refreshAllSeries: () => pending.future,
      disposeClient: () => disposed++,
    );
    final worker = RootSyncWorker.withEngine(engine);
    final phase = worker.runPhase(const SyncPhase.allSeries());
    final phaseExpectation = expectLater(phase, throwsStateError);
    await pumpEventQueue();

    await expectLater(worker.close(), throwsStateError);
    await phaseExpectation;
    expect(disposed, 1);

    await expectLater(worker.close(), throwsStateError);
    expect(disposed, 1);
  });

  test('root worker close retries after timed out phase completes', () async {
    final pending = Completer<void>();
    var disposed = 0;
    final engine = _engine(
      refreshAllSeries: () => pending.future,
      disposeClient: () => disposed++,
    );
    final worker = RootSyncWorker.withEngine(engine);
    final phase = worker.runPhase(const SyncPhase.allSeries());
    final phaseExpectation = expectLater(phase, throwsStateError);
    await pumpEventQueue();

    await expectLater(worker.close(), throwsStateError);
    await phaseExpectation;
    expect(disposed, 1);

    pending.complete();
    await pumpEventQueue();
    await worker.close();
    expect(disposed, 1);
    await worker.close();
    expect(disposed, 1);
  });

  test(
    'engine close retries after timeout without double-disposing client',
    () async {
      final pending = Completer<void>();
      var disposed = 0;
      final engine = _engine(
        refreshAllSeries: () => pending.future,
        disposeClient: () => disposed++,
      );
      final run = engine.runPhase(const SyncPhase.allSeries());
      final runExpectation = expectLater(run, completes);
      await pumpEventQueue();

      expect(await engine.close(), isFalse);
      expect(disposed, 1);

      pending.complete();
      await runExpectation;
      expect(await engine.close(), isTrue);
      expect(await engine.close(), isTrue);
      expect(disposed, 1);
    },
  );

  test('root worker close completes pending phase and is idempotent', () async {
    final pending = Completer<void>();
    var disposed = 0;
    final engine = _engine(
      refreshAllSeries: () => pending.future,
      closeTimeout: const Duration(seconds: 1),
      disposeClient: () => disposed++,
    );
    final worker = RootSyncWorker.withEngine(engine);
    final phase = worker.runPhase(const SyncPhase.allSeries());
    final phaseExpectation = expectLater(phase, completes);
    await pumpEventQueue();

    final closing = worker.close();
    pending.complete();
    await closing;
    await phaseExpectation;
    expect(disposed, 1);
    await worker.close();
    expect(disposed, 1);
    await expectLater(
      worker.runPhase(const SyncPhase.allSeries()),
      throwsStateError,
    );
  });

  test('isolated worker waits for acknowledgement then closes', () async {
    final spawned = await _spawnFakeIsolate('ack_ok');
    final worker = spawned.worker;

    await worker.runPhase(const SyncPhase.libraries());
    await worker.close();
    await worker.close();
    await expectLater(
      worker.runPhase(const SyncPhase.libraries()),
      throwsStateError,
    );
  });

  test('isolated worker fails close on non-ok acknowledgement', () async {
    final spawned = await _spawnFakeIsolate('ack_false');
    final worker = spawned.worker;

    await expectLater(worker.close(), throwsStateError);
    await worker.close();
  });

  test('isolated worker times out close and kills isolate', () async {
    final spawned = await _spawnFakeIsolate(
      'hang',
      shutdownTimeout: const Duration(milliseconds: 50),
    );
    final worker = spawned.worker;
    final phase = worker.runPhase(const SyncPhase.libraries());
    final phaseExpectation = expectLater(phase, throwsStateError);

    await expectLater(
      worker.close().timeout(const Duration(seconds: 1)),
      throwsStateError,
    );
    await phaseExpectation;
    await worker.close();
  });

  test('isolated worker errors calls after unexpected isolate exit', () async {
    final spawned = await _spawnFakeIsolate('exit_after_connect');
    final worker = spawned.worker;
    await spawned.exitCompleter.future.timeout(const Duration(seconds: 1));
    await pumpEventQueue();

    await expectLater(
      worker.runPhase(const SyncPhase.libraries()),
      throwsStateError,
    );
    await worker.close();
  });

  test('isolated worker errors pending phase when isolate exits', () async {
    final spawned = await _spawnFakeIsolate('exit_on_phase');
    final worker = spawned.worker;
    final phase = worker.runPhase(const SyncPhase.libraries());
    final phaseExpectation = expectLater(phase, throwsStateError);

    await spawned.exitCompleter.future.timeout(const Duration(seconds: 1));
    await phaseExpectation;
    await worker.close();
  });

  test(
    'isolated worker spawn times out silent handshake and kills isolate',
    () async {
      await expectLater(
        IsolatedSyncWorker.spawnTest(
          spawnIsolate: (initPort) =>
              Isolate.spawn(_noHandshakeSyncIsolate, initPort),
          handshakeTimeout: const Duration(milliseconds: 50),
        ).timeout(const Duration(seconds: 1)),
        throwsA(isA<TimeoutException>()),
      );
    },
  );

  test(
    'isolated worker spawn fails when isolate exits before handshake',
    () async {
      await expectLater(
        IsolatedSyncWorker.spawnTest(
          spawnIsolate: (initPort) =>
              Isolate.spawn(_exitingSyncIsolate, initPort),
          handshakeTimeout: const Duration(seconds: 1),
        ).timeout(const Duration(seconds: 1)),
        throwsA(isA<StateError>()),
      );
    },
  );
}
