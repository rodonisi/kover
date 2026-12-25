import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_worker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('close rejects pending phase and sends shutdown', () async {
    final mainPort = ReceivePort();
    final remotePort = ReceivePort();
    addTearDown(mainPort.close);
    addTearDown(remotePort.close);
    final commands = remotePort.take(2).toList();
    final worker = IsolatedSyncWorker.fromPorts(mainPort, remotePort.sendPort);
    final pending = worker.runPhase(const .libraries());
    worker.close();

    await expectLater(pending, throwsStateError);
    await expectLater(worker.runPhase(const .libraries()), throwsStateError);
    expect(await commands, [const SyncPhase.libraries(), 'shutdown']);
  });

  test('isolate exit rejects pending phase and closes worker', () async {
    final mainPort = ReceivePort();
    final remotePort = ReceivePort();
    addTearDown(remotePort.close);
    final worker = IsolatedSyncWorker.fromPorts(mainPort, remotePort.sendPort);
    final pending = worker.runPhase(const .libraries());
    mainPort.sendPort.send(null);

    await expectLater(pending, throwsStateError);
    await expectLater(worker.runPhase(const .libraries()), throwsStateError);
  });

  test('spawn fails fast when remote isolate crashes on startup', () async {
    final err = await IsolatedSyncWorker.spawn(
      url: 'http://[::1',
      key: 'test-key',
    ).then<Object?>((_) => null, onError: (Object e) => e);
    expect(err, isA<RemoteError>());
    expect('$err', contains('FormatException'));
  });
}
