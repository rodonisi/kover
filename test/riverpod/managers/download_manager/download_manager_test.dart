import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/experimental/persist.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/riverpod/managers/download_manager/download_manager.dart';
import 'package:kover/riverpod/managers/download_manager/download_worker.dart';
import 'package:kover/riverpod/providers/connectivity.dart';
import 'package:kover/riverpod/providers/settings/download_settings.dart';
import 'package:kover/riverpod/repository/download_repository.dart';
import 'package:kover/riverpod/repository/storage_repository.dart';
import 'package:kover/utils/cancellation_token.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

@GenerateNiceMocks([
  MockSpec<DownloadRepository>(),
  MockSpec<DownloadWorker>(),
])
import 'download_manager_test.mocks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;
  late DownloadManager manager;
  late MockDownloadWorker worker;
  late MockDownloadRepository repository;
  late Completer<void> workerStarted;
  late Completer<void> workerCompletion;
  late StreamController<bool> connectivity;

  setUp(() async {
    worker = MockDownloadWorker();
    repository = MockDownloadRepository();
    workerStarted = Completer<void>();
    workerCompletion = Completer<void>();
    connectivity = StreamController<bool>();
    addTearDown(connectivity.close);

    when(
      worker.downloadChapter(
        requestId: anyNamed('requestId'),
        chapterId: anyNamed('chapterId'),
      ),
    ).thenAnswer((_) {
      workerStarted.complete();
      return workerCompletion.future;
    });
    when(
      repository.deleteChapter(chapterId: anyNamed('chapterId')),
    ).thenAnswer((_) async {});

    container = ProviderContainer.test(
      overrides: [
        storageProvider.overrideWith(
          (ref) => Storage<String, String>.inMemory(),
        ),
        hasConnectionProvider.overrideWith((ref) => connectivity.stream),
        downloadSettingsProvider.overrideWithBuild(
          (_, _) => const DownloadSettingsState(),
        ),
        downloadWorkerProvider.overrideWith((ref) async => worker),
        downloadRepositoryProvider.overrideWithValue(repository),
      ],
    );
    manager = container.read(downloadManagerProvider.notifier);
    await container.read(downloadManagerProvider.future);
    final connectionSubscription = container.listen(
      hasConnectionProvider,
      (_, _) {},
    );
    addTearDown(connectionSubscription.close);
    connectivity.add(true);
    await container.pump();
  });

  test('deleteChapter waits for the active worker to finish', () async {
    await manager.enqueue(1);
    await workerStarted.future;

    var deletionCompleted = false;
    final deletion = manager.deleteChapter(1).then((_) {
      deletionCompleted = true;
    });

    await container.pump();
    await Future<void>.delayed(Duration.zero);

    verify(worker.cancel(any)).called(1);
    expect(deletionCompleted, isFalse);
    verifyNever(repository.deleteChapter(chapterId: anyNamed('chapterId')));

    workerCompletion.completeError(CancellationException());
    await deletion;

    verify(repository.deleteChapter(chapterId: 1)).called(1);
  });

  test('deleteChapter deletes immediately without an active worker', () async {
    await manager.deleteChapter(1);

    verify(repository.deleteChapter(chapterId: 1)).called(1);
    verifyNever(
      worker.downloadChapter(
        requestId: anyNamed('requestId'),
        chapterId: anyNamed('chapterId'),
      ),
    );
  });
}
