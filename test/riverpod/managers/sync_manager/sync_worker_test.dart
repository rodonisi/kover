import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_worker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  (ReceivePort, ReceivePort, IsolatedSyncWorker) createWorker() {
    final mainPort = ReceivePort();
    final remotePort = ReceivePort();
    addTearDown(mainPort.close);
    addTearDown(remotePort.close);
    return (
      mainPort,
      remotePort,
      IsolatedSyncWorker.fromPorts(mainPort, remotePort.sendPort),
    );
  }

  test('close rejects pending phase and sends shutdown', () async {
    final (_, remotePort, worker) = createWorker();
    final commands = remotePort.take(2).toList();
    final pending = worker.runPhase(const .libraries());
    worker.close();

    await expectLater(pending, throwsStateError);
    await expectLater(worker.runPhase(const .libraries()), throwsStateError);
    expect(await commands, [const SyncPhase.libraries(), 'shutdown']);
  });

  test('isolate exit rejects pending phase and closes worker', () async {
    final (mainPort, _, worker) = createWorker();
    final pending = worker.runPhase(const .libraries());
    mainPort.sendPort.send(null);

    await expectLater(pending, throwsStateError);
    await expectLater(worker.runPhase(const .libraries()), throwsStateError);
  });

  test('spawn fails fast when remote isolate crashes on startup', () async {
    await expectLater(
      IsolatedSyncWorker.spawn(url: 'http://[::1', key: 'test-key'),
      throwsA(
        isA<RemoteError>().having(
          (e) => e.toString(),
          'message',
          contains('FormatException'),
        ),
      ),
    );
  });
}
