import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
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
      worker.cancel(1);
      async.flushMicrotasks();

      expect(tokens.single.isCancelled, isTrue);
      expect(completed, isFalse);

      engineDownload.complete();
      async.flushMicrotasks();

      expect(completed, isTrue);
    });
  });
}
