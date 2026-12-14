import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/experimental/persist.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/riverpod/managers/download_manager/download_manager.dart';
import 'package:kover/riverpod/managers/download_manager/download_worker.dart';
import 'package:kover/riverpod/providers/connectivity.dart';
import 'package:kover/riverpod/providers/settings/download_settings.dart';
import 'package:kover/riverpod/repository/download_repository.dart';
import 'package:kover/riverpod/repository/series_repository.dart';
import 'package:kover/riverpod/repository/storage_repository.dart';
import 'package:kover/riverpod/repository/volumes_repository.dart';
import 'package:kover/utils/cancellation_token.dart';
import 'package:kover/utils/logging.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

@GenerateNiceMocks([
  MockSpec<DownloadRepository>(),
  MockSpec<DownloadWorker>(),
  MockSpec<SeriesRepository>(),
  MockSpec<VolumesRepository>(),
])
import 'download_manager_test.mocks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;
  late DownloadManager manager;
  late MockDownloadWorker worker;
  late MockDownloadRepository repository;
  late MockSeriesRepository seriesRepository;
  late MockVolumesRepository volumesRepository;
  late Completer<void> workerStarted;
  late Completer<void> workerCompletion;
  late StreamController<bool> connectivity;

  setUp(() {
    worker = MockDownloadWorker();
    repository = MockDownloadRepository();
    seriesRepository = MockSeriesRepository();
    volumesRepository = MockVolumesRepository();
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
    when(repository.deleteVolume(any)).thenAnswer((_) async {});
    when(
      repository.deleteSeries(seriesId: anyNamed('seriesId')),
    ).thenAnswer((_) async {});
    when(
      volumesRepository.getChapterIds(volumeId: anyNamed('volumeId')),
    ).thenAnswer((_) async => [1]);
    when(
      seriesRepository.allChapterIds(seriesId: anyNamed('seriesId')),
    ).thenAnswer((_) async => [1]);
  });

  void createContainer({
    DownloadSettingsState settings = const DownloadSettingsState(),
  }) {
    workerStarted = Completer<void>();
    workerCompletion = Completer<void>();
    container = ProviderContainer.test(
      overrides: [
        storageProvider.overrideWith(
          (ref) => Storage<String, String>.inMemory(),
        ),
        hasConnectionProvider.overrideWith((ref) => connectivity.stream),
        downloadSettingsProvider.overrideWithBuild((_, _) => settings),
        downloadWorkerProvider.overrideWith((ref) async => worker),
        downloadRepositoryProvider.overrideWithValue(repository),
        seriesRepositoryProvider.overrideWithValue(seriesRepository),
        volumesRepositoryProvider.overrideWithValue(volumesRepository),
      ],
    );
    manager = container.read(downloadManagerProvider.notifier);
    final connectionSubscription = container.listen(
      hasConnectionProvider,
      (_, _) {},
    );
    addTearDown(connectionSubscription.close);
    connectivity.add(true);
  }

  test('deleteChapter waits for the active worker to finish', () {
    fakeAsync((async) {
      createContainer();
      async.flushTimers();
      expect(container.read(hasConnectionProvider).value, isTrue);

      manager.enqueue(1);
      async.flushTimers();
      expect(workerStarted.isCompleted, isTrue);

      var deletionCompleted = false;
      manager.deleteChapter(1).then((_) {
        deletionCompleted = true;
      });

      async.flushTimers();

      verify(worker.cancel(any)).called(1);
      expect(deletionCompleted, isFalse);
      verifyNever(repository.deleteChapter(chapterId: anyNamed('chapterId')));

      workerCompletion.completeError(CancellationException());
      async.flushTimers();

      expect(deletionCompleted, isTrue);
      verify(repository.deleteChapter(chapterId: 1)).called(1);
    });
  });

  test('concurrent deleteChapter calls share the same cancellation', () {
    fakeAsync((async) {
      createContainer();
      async.flushTimers();

      manager.enqueue(1);
      async.flushTimers();

      var firstCompleted = false;
      var secondCompleted = false;
      manager.deleteChapter(1).then((_) {
        firstCompleted = true;
      });
      manager.deleteChapter(1).then((_) {
        secondCompleted = true;
      });

      async.flushTimers();

      expect(firstCompleted, isFalse);
      expect(secondCompleted, isFalse);
      verify(worker.cancel(any)).called(1);
      verifyNever(repository.deleteChapter(chapterId: anyNamed('chapterId')));

      workerCompletion.completeError(CancellationException());
      async.flushTimers();
      async.flushMicrotasks();

      expect(firstCompleted, isTrue);
      expect(secondCompleted, isTrue);
      verify(repository.deleteChapter(chapterId: 1)).called(2);
    });
  });

  test('deleteChapter waits for an in-progress cancelAll', () {
    fakeAsync((async) {
      createContainer();
      async.flushTimers();

      manager.enqueue(1);
      async.flushTimers();

      var cancellationCompleted = false;
      manager.cancelAll().then((_) {
        cancellationCompleted = true;
      });
      async.flushTimers();

      var deletionCompleted = false;
      manager.deleteChapter(1).then((_) {
        deletionCompleted = true;
      });

      async.flushTimers();

      expect(deletionCompleted, isFalse);
      verifyNever(repository.deleteChapter(chapterId: anyNamed('chapterId')));

      workerCompletion.completeError(CancellationException());
      async.flushTimers();
      async.flushMicrotasks();

      expect(cancellationCompleted, isTrue);
      expect(deletionCompleted, isTrue);
      verify(worker.cancel(any)).called(1);
      verify(repository.deleteChapter(chapterId: 1)).called(1);
    });
  });

  test('cancel keeps chapters enqueued while the task cancels', () {
    fakeAsync((async) {
      createContainer();
      async.flushTimers();

      manager.enqueue(1);
      async.flushTimers();

      final secondCompletion = Completer<void>();
      when(
        worker.downloadChapter(requestId: anyNamed('requestId'), chapterId: 2),
      ).thenAnswer((_) => secondCompletion.future);

      var cancellationCompleted = false;
      manager.cancel(1).then((_) {
        cancellationCompleted = true;
      });
      async.flushTimers();

      manager.enqueue(2);
      async.flushTimers();

      workerCompletion.completeError(CancellationException());
      async.flushTimers();

      expect(cancellationCompleted, isTrue);
      expect(
        container.read(downloadManagerProvider).value?.downloadQueue,
        {2},
      );
    });
  });

  test('cancel starts the next queued download when one slot is free', () {
    fakeAsync((async) {
      createContainer(
        settings: const DownloadSettingsState(concurrentDownloads: 1),
      );
      async.flushTimers();

      manager.enqueue(1);
      async.flushTimers();
      manager.enqueue(2);
      async.flushTimers();

      verify(
        worker.downloadChapter(requestId: anyNamed('requestId'), chapterId: 1),
      ).called(1);
      verifyNever(
        worker.downloadChapter(requestId: anyNamed('requestId'), chapterId: 2),
      );

      final secondDownload = Completer<void>();
      when(
        worker.downloadChapter(requestId: anyNamed('requestId'), chapterId: 2),
      ).thenAnswer((_) => secondDownload.future);

      manager.cancel(1);
      async.flushTimers();
      verify(worker.cancel(any)).called(1);

      workerCompletion.completeError(CancellationException());
      async.flushTimers();

      verify(
        worker.downloadChapter(requestId: anyNamed('requestId'), chapterId: 2),
      ).called(1);

      secondDownload.complete();
      async.flushTimers();
    });
  });

  test('cancelAll keeps chapters enqueued while tasks cancel', () {
    fakeAsync((async) {
      createContainer();
      async.flushTimers();

      manager.enqueue(1);
      async.flushTimers();

      final secondCompletion = Completer<void>();
      when(
        worker.downloadChapter(requestId: anyNamed('requestId'), chapterId: 2),
      ).thenAnswer((_) => secondCompletion.future);

      var cancellationCompleted = false;
      manager.cancelAll().then((_) {
        cancellationCompleted = true;
      });
      async.flushTimers();

      manager.enqueue(2);
      async.flushTimers();

      workerCompletion.completeError(CancellationException());
      async.flushTimers();

      expect(cancellationCompleted, isTrue);
      expect(
        container.read(downloadManagerProvider).value?.downloadQueue,
        {2},
      );
    });
  });

  test('deleteChapter deletes immediately without an active worker', () async {
    createContainer();
    await container.read(downloadManagerProvider.future);
    await container.pump();

    await manager.deleteChapter(1);

    verify(repository.deleteChapter(chapterId: 1)).called(1);
    verifyNever(
      worker.downloadChapter(
        requestId: anyNamed('requestId'),
        chapterId: anyNamed('chapterId'),
      ),
    );
  });

  test('deleteSeries clears the queue before awaiting cancellation', () {
    fakeAsync((async) {
      createContainer();
      async.flushTimers();

      manager.enqueue(1);
      async.flushTimers();
      expect(workerStarted.isCompleted, isTrue);

      var deletionCompleted = false;
      manager.deleteSeries(1).then((_) {
        deletionCompleted = true;
      });
      async.flushTimers();

      expect(
        container.read(downloadManagerProvider).value?.downloadQueue,
        isEmpty,
      );
      expect(deletionCompleted, isFalse);
      verifyNever(repository.deleteSeries(seriesId: anyNamed('seriesId')));

      workerCompletion.completeError(CancellationException());
      async.flushTimers();

      expect(deletionCompleted, isTrue);
      verify(repository.deleteSeries(seriesId: 1)).called(1);
    });
  });

  test('overlapping deletes keep chapters blocked until all complete', () {
    fakeAsync((async) {
      createContainer();
      async.flushTimers();

      final seriesDeletion = Completer<void>();
      final volumeDeletion = Completer<void>();
      when(
        repository.deleteSeries(seriesId: anyNamed('seriesId')),
      ).thenAnswer((_) => seriesDeletion.future);
      when(repository.deleteVolume(any)).thenAnswer((_) {
        return volumeDeletion.future;
      });

      var seriesCompleted = false;
      var volumeCompleted = false;
      manager.deleteSeries(1).then((_) {
        seriesCompleted = true;
      });
      async.flushTimers();
      manager.deleteVolume(1).then((_) {
        volumeCompleted = true;
      });
      async.flushTimers();

      seriesDeletion.complete();
      async.flushTimers();
      expect(seriesCompleted, isTrue);

      manager.enqueue(1);
      async.flushTimers();
      verifyNever(
        worker.downloadChapter(
          requestId: anyNamed('requestId'),
          chapterId: anyNamed('chapterId'),
        ),
      );

      volumeDeletion.complete();
      async.flushTimers();

      expect(volumeCompleted, isTrue);
      expect(workerStarted.isCompleted, isTrue);
      verify(
        worker.downloadChapter(requestId: anyNamed('requestId'), chapterId: 1),
      ).called(1);
    });
  });

  test('deleteChapter does not restart chapter enqueued while deleting', () {
    fakeAsync((async) {
      createContainer();
      async.flushTimers();

      final deletionCompletion = Completer<void>();
      when(
        repository.deleteChapter(chapterId: anyNamed('chapterId')),
      ).thenAnswer((_) => deletionCompletion.future);

      var deletionCompleted = false;
      manager.deleteChapter(1).then((_) {
        deletionCompleted = true;
      });
      async.flushTimers();

      manager.enqueue(1);
      async.flushTimers();

      expect(deletionCompleted, isFalse);
      verifyNever(
        worker.downloadChapter(
          requestId: anyNamed('requestId'),
          chapterId: anyNamed('chapterId'),
        ),
      );

      deletionCompletion.complete();
      async.flushTimers();

      expect(deletionCompleted, isTrue);
      expect(workerStarted.isCompleted, isTrue);
      verify(
        worker.downloadChapter(requestId: anyNamed('requestId'), chapterId: 1),
      ).called(1);
    });
  });

  test('deleteVolume does not restart chapters enqueued while deleting', () {
    fakeAsync((async) {
      createContainer();
      async.flushTimers();

      final deletionCompletion = Completer<void>();
      when(repository.deleteVolume(any)).thenAnswer((_) {
        return deletionCompletion.future;
      });

      var deletionCompleted = false;
      manager.deleteVolume(1).then((_) {
        deletionCompleted = true;
      });
      async.flushTimers();

      manager.enqueue(1);
      async.flushTimers();

      expect(deletionCompleted, isFalse);
      verifyNever(
        worker.downloadChapter(
          requestId: anyNamed('requestId'),
          chapterId: anyNamed('chapterId'),
        ),
      );

      deletionCompletion.complete();
      async.flushTimers();

      expect(deletionCompleted, isTrue);
      expect(workerStarted.isCompleted, isTrue);
      verify(
        worker.downloadChapter(requestId: anyNamed('requestId'), chapterId: 1),
      ).called(1);
    });
  });

  test('failed download skips completion log', () {
    fakeAsync((async) {
      final messages = <String>[];
      log.sink = (e) => messages.add(e.message);
      addTearDown(() => log.sink = null);
      createContainer();
      async.flushTimers();
      manager.enqueue(1);
      async.flushTimers();
      workerCompletion.completeError(Exception('boom'));
      async.flushTimers();
      expect(messages, isNot(contains('download completed for chapter')));
    });
  });
}
