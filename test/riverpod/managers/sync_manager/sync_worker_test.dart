import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_worker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('close and isolate exit reject pending phases', () async {
    final main = ReceivePort();
    final remote = ReceivePort();
    addTearDown(remote.close);
    final commands = remote.take(2).toList();
    final worker = IsolatedSyncWorker.fromPorts(main, remote.sendPort);
    final pending = worker.runPhase(const .libraries());
    worker.close();

    await expectLater(pending, throwsStateError);
    await expectLater(worker.runPhase(const .libraries()), throwsStateError);
    expect(await commands, [const SyncPhase.libraries(), 'shutdown']);

    final exitMain = ReceivePort();
    final exitRemote = ReceivePort();
    addTearDown(exitRemote.close);
    final dead = IsolatedSyncWorker.fromPorts(exitMain, exitRemote.sendPort);
    final inflight = dead.runPhase(const .libraries());
    exitMain.sendPort.send(null);

    await expectLater(inflight, throwsStateError);
    await expectLater(dead.runPhase(const .libraries()), throwsStateError);
  });

  test('spawn fails fast when remote isolate crashes on startup', () async {
    await expectLater(
      IsolatedSyncWorker.spawn(url: 'http://[::1', key: 'test-key'),
      throwsA(
        isA<RemoteError>().having(
          (e) => '$e',
          'message',
          contains('FormatException'),
        ),
      ),
    );
  });
}
