import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:chopper/chopper.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/models/encoded_bytes.dart';
import 'package:kover/sync/book_sync_operations.dart';
import 'package:kover/utils/cancellation_token.dart';

void main() {
  BookSyncOperations buildOps(
    Future<http.StreamedResponse> Function(http.BaseRequest request) handler,
  ) {
    final chopper = ChopperClient(
      baseUrl: Uri.parse('https://kavita.example'),
      client: MockClient.streaming((request, _) => handler(request)),
      interceptors: const [
        HeadersInterceptor({'x-api-key': 'secret'}),
      ],
      converter: $JsonSerializableConverter(),
    );
    return BookSyncOperations(
      client: Openapi.create(client: chopper),
      apiKey: 'secret',
      serverInstanceId: 1,
    );
  }

  Object? Function() captureStreamError(Stream<List<int>> stream) {
    Object? caught;
    unawaited(
      stream.toList().then<void>((_) {}, onError: (Object e) => caught = e),
    );
    return () => caught;
  }

  test('streams pdf and image chunks', () async {
    final uris = <Uri>[];
    final ops = buildOps((request) async {
      uris.add(request.url);
      return http.StreamedResponse(
        Stream<List<int>>.fromIterable(const [
          [1, 2],
          [3, 4, 5],
        ]),
        200,
      );
    });
    final token = CancellationToken();

    final pdfBytes = await ops
        .streamPdf(chapterId: 7, cancellationToken: token)
        .expand((c) => c)
        .toList();
    final imageBytes = await ops
        .streamImagePage(chapterId: 7, page: 2, cancellationToken: token)
        .expand((c) => c)
        .toList();

    expect(pdfBytes, [1, 2, 3, 4, 5]);
    expect(imageBytes, [1, 2, 3, 4, 5]);
    expect(uris.first.path, '/api/Reader/pdf');
    expect(uris.first.queryParameters['apiKey'], 'secret');
    expect(uris.last.queryParameters['page'], '2');
  });

  test('cancels error stream on failed response', () {
    fakeAsync((async) {
      var errorCancelled = false;
      final ops = buildOps((_) async {
        final controller = StreamController<List<int>>(
          onCancel: () => errorCancelled = true,
        );
        controller.add(const [69, 82, 82]);
        return http.StreamedResponse(controller.stream, 404);
      });

      final caught = captureStreamError(ops.streamPdf(chapterId: 9));
      async.flushMicrotasks();

      expect(caught(), isA<Exception>());
      expect(errorCancelled, isTrue);
    });
  });

  test('waits for slow headers and aborts on cancel', () {
    fakeAsync((async) {
      final token = CancellationToken();
      var aborted = false;
      final delayedHeaders = Completer<http.StreamedResponse>();
      final ops = buildOps((request) {
        if (request case http.Abortable(:final abortTrigger?)) {
          unawaited(abortTrigger.then((_) => aborted = true));
        }
        return delayedHeaders.future;
      });

      final caught = captureStreamError(
        ops.streamPdf(chapterId: 1, cancellationToken: token),
      );
      async.elapse(const Duration(seconds: 45));
      expect(caught(), isNull);

      token.cancel();
      async.flushMicrotasks();
      delayedHeaders.completeError(StateError('late'));
      async.flushMicrotasks();

      expect(caught(), isA<CancellationException>());
      expect(aborted, isTrue);
    });
  });

  test('times out when book page or stream headers stall', () {
    fakeAsync((async) {
      var streamAborted = false;
      final ops = buildOps((request) {
        if (request case http.Abortable(:final abortTrigger?)) {
          unawaited(abortTrigger.then((_) => streamAborted = true));
        }
        return Completer<http.StreamedResponse>().future;
      });

      Object? pageError;
      unawaited(
        ops
            .getPageContent(chapterId: 1, page: 0)
            .then<void>((_) {}, onError: (Object e) => pageError = e),
      );
      final streamError = captureStreamError(ops.streamPdf(chapterId: 1));

      async.elapse(const Duration(seconds: 59));
      expect(pageError, isNull);
      expect(streamError(), isNull);

      async.elapse(const Duration(seconds: 1));

      expect(pageError, isA<TimeoutException>());
      expect(streamError(), isA<TimeoutException>());
      expect(streamAborted, isTrue);
    });
  });

  test('cancels pending epub page fetch promptly', () async {
    final token = CancellationToken();
    final pending = Completer<http.StreamedResponse>();
    final ops = buildOps((_) => pending.future);

    final future = ops.getPageContent(
      chapterId: 5,
      page: 0,
      cancellationToken: token,
    );
    await pumpEventQueue();
    token.cancel();

    await expectLater(
      future.timeout(const Duration(seconds: 1)),
      throwsA(isA<CancellationException>()),
    );
    pending.complete(http.StreamedResponse(const Stream.empty(), 200));
  });

  test('allows slow online pdf responses past one minute', () {
    fakeAsync((async) {
      final response = Completer<http.StreamedResponse>();
      final ops = buildOps((_) => response.future);

      Uint8List? bytes;
      Object? error;
      unawaited(
        ops
            .getPdf(chapterId: 1)
            .then((value) => bytes = value, onError: (Object e) => error = e),
      );

      async.elapse(const Duration(minutes: 2));
      expect(bytes, isNull);
      expect(error, isNull);

      response.complete(
        http.StreamedResponse(Stream.value(const [1, 2, 3]), 200),
      );
      async.flushMicrotasks();

      expect(error, isNull);
      expect(bytes, [1, 2, 3]);
    });
  });

  test('times out when response chunks stall', () {
    fakeAsync((async) {
      var aborted = false;
      final stalledBody = StreamController<List<int>>();
      final ops = buildOps((request) async {
        if (request case http.Abortable(:final abortTrigger?)) {
          unawaited(abortTrigger.then((_) => aborted = true));
        }
        stalledBody.add(const [1, 2, 3]);
        return http.StreamedResponse(stalledBody.stream, 200);
      });

      final caught = captureStreamError(
        ops.streamImagePage(chapterId: 3, page: 1),
      );
      async.flushMicrotasks();
      async.elapse(Duration.zero);
      async.elapse(const Duration(seconds: 29));
      expect(caught(), isNull);
      async.elapse(const Duration(seconds: 1));
      async.elapse(Duration.zero);

      expect(caught(), isA<TimeoutException>());
      expect(aborted, isTrue);
      unawaited(stalledBody.close());
    });
  });

  test('aborts active stream when cancelled', () {
    fakeAsync((async) {
      final token = CancellationToken();
      var bodyCancelled = false;
      final stalled = StreamController<List<int>>(
        onCancel: () => bodyCancelled = true,
      );
      final ops = buildOps((_) async {
        stalled.add(const [10, 20]);
        return http.StreamedResponse(stalled.stream, 200);
      });

      final caught = captureStreamError(
        ops.streamPdf(chapterId: 4, cancellationToken: token),
      );
      async.flushMicrotasks();
      async.elapse(Duration.zero);

      token.cancel();
      async.flushMicrotasks();
      async.elapse(Duration.zero);

      expect(caught(), isA<CancellationException>());
      expect(bodyCancelled, isTrue);
      unawaited(stalled.close());
    });
  });

  test('cancels response body when subscription closes early', () {
    fakeAsync((async) {
      var bodyCancelled = false;
      final body = StreamController<List<int>>(
        onCancel: () => bodyCancelled = true,
      );
      late StreamSubscription<List<int>> sub;
      final ops = buildOps((_) async {
        scheduleMicrotask(
          () => scheduleMicrotask(() => unawaited(sub.cancel())),
        );
        return http.StreamedResponse(body.stream, 200);
      });

      sub = ops.streamPdf(chapterId: 2).listen((_) {});
      async.flushMicrotasks();
      async.elapse(Duration.zero);

      expect(bodyCancelled, isTrue);
      unawaited(body.close());
    });
  });

  test('rejects empty reader responses', () async {
    final ops = buildOps((request) async {
      if (request.url.path == '/api/Reader/pdf') {
        return http.StreamedResponse(
          Stream<List<int>>.fromIterable(const [[]]),
          200,
        );
      }
      return http.StreamedResponse(const Stream.empty(), 204);
    });

    final throwsEmptyResponse = throwsA(
      isA<Exception>().having(
        (e) => '$e',
        'message',
        contains('empty response'),
      ),
    );

    await expectLater(
      ops.streamPdf(chapterId: 6).toList(),
      throwsEmptyResponse,
    );
    await expectLater(
      ops.streamImagePage(chapterId: 6, page: 0).toList(),
      throwsEmptyResponse,
    );
    await expectLater(ops.getPdf(chapterId: 6), throwsEmptyResponse);
    await expectLater(
      ops.getImagePage(chapterId: 6, page: 0),
      throwsEmptyResponse,
    );
  });

  test('normalizes epub html and deduplicates local images', () async {
    final requestedFiles = <String>[];
    const pageHtml =
        '<style>@font-face { font-family: "Body"; src: url("https://kavita.example/api/Book/12/book-resources?file=fonts%2FBody.ttf"); }</style>'
        '<div><svg><image href="//kavita.example/api/Book/12/book-resources?file=img%2Fa.png"/></svg></div>'
        '<p><img src="https://kavita.example/api/Book/12/book-resources?file=img%2Fa.png"/>'
        '<img src="https://kavita.example/api/Book/12/book-resources?file=img%2Fmissing.png"/>'
        '<img src="https://cdn.example/external.png"/></p>';

    Future<http.StreamedResponse> handleEpub(http.BaseRequest request) async {
      if (request.url.path == '/api/Book/12/book-page') {
        return http.StreamedResponse(
          Stream.value(pageHtml.codeUnits),
          200,
          headers: const {'content-type': 'text/html; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/Book/12/book-resources') {
        final file = request.url.queryParameters['file']!;
        requestedFiles.add(file);
        if (file == 'img/a.png') {
          return http.StreamedResponse(
            Stream.value(const [1, 2, 3, 4]),
            200,
          );
        }
      }
      return http.StreamedResponse(const Stream.empty(), 404);
    }

    final ops = buildOps(handleEpub);
    final token = CancellationToken();

    final content = await ops.getPageContent(
      chapterId: 12,
      page: 0,
      cancellationToken: token,
    );

    expect(content.fonts.map((f) => f.url).toList(), ['fonts/Body.ttf']);
    expect(requestedFiles.toSet(), {'img/a.png', 'img/missing.png'});
    expect(requestedFiles.where((f) => f == 'img/a.png'), hasLength(1));
    expect(content.resources.keys.toList(), ['img/a.png']);
    expect(content.resources['img/a.png']?.bytes, [1, 2, 3, 4]);
    expect(
      () => content.resources['x'] = EncodedBytes(Uint8List(0)),
      throwsUnsupportedError,
    );
  });

  test('cancels epub page load during resource fetch', () async {
    final token = CancellationToken();
    final ops = buildOps((request) async {
      if (request.url.path == '/api/Book/5/book-page') {
        return http.StreamedResponse(
          Stream.value(
            '<img src="api/Book/5/book-resources?file=p1.png"/>'.codeUnits,
          ),
          200,
        );
      }
      token.cancel();
      return http.StreamedResponse(Stream.value(const [1, 2]), 200);
    });

    await expectLater(
      ops.getPageContent(chapterId: 5, page: 0, cancellationToken: token),
      throwsA(isA<CancellationException>()),
    );
  });

  test('stops queued resource fetches after an error', () async {
    final requestedFiles = <String>[];
    final html = List.generate(
      6,
      (i) => '<img src="api/Book/5/book-resources?file=p$i.png"/>',
    ).join();
    final ops = buildOps((request) async {
      if (request.url.path == '/api/Book/5/book-page') {
        return http.StreamedResponse(Stream.value(html.codeUnits), 200);
      }
      final file = request.url.queryParameters['file']!;
      requestedFiles.add(file);
      if (file == 'p0.png') {
        return http.StreamedResponse(const Stream.empty(), 503);
      }
      return http.StreamedResponse(Stream.value(const [1, 2]), 200);
    });

    await expectLater(
      ops.getPageContent(chapterId: 5, page: 0, failOnResourceError: true),
      throwsA(isA<Exception>()),
    );
    expect(requestedFiles, hasLength(4));
  });

  test('skips failed images during online epub page load', () async {
    const html =
        '<p><img src="api/Book/5/book-resources?file=broken.png"/>'
        '<img src="api/Book/5/book-resources?file=offline.png"/>'
        '<img src="api/Book/5/book-resources?file=ok.png"/></p>';
    final ops = buildOps((request) async {
      if (request.url.path == '/api/Book/5/book-page') {
        return http.StreamedResponse(Stream.value(html.codeUnits), 200);
      }
      return switch (request.url.queryParameters['file']) {
        'broken.png' => http.StreamedResponse(const Stream.empty(), 503),
        'offline.png' => throw const SocketException('reset'),
        _ => http.StreamedResponse(Stream.value(const [9, 8]), 200),
      };
    });

    final content = await ops.getPageContent(chapterId: 5, page: 0);

    expect(content.resources.keys.toList(), ['ok.png']);
    expect(content.resources['ok.png']?.bytes, [9, 8]);
  });

  test('returns null for missing or empty resources', () async {
    final ops = buildOps((request) async {
      return switch (request.url.queryParameters['file']) {
        'bad.png' => http.StreamedResponse(const Stream.empty(), 400),
        'missing.png' => http.StreamedResponse(const Stream.empty(), 404),
        _ => http.StreamedResponse(const Stream.empty(), 200),
      };
    });

    expect(await ops.getBookResource(chapterId: 8, file: 'bad.png'), isNull);
    expect(
      await ops.getBookResource(chapterId: 8, file: 'missing.png'),
      isNull,
    );
    expect(await ops.getBookResource(chapterId: 8, file: 'empty.png'), isNull);
  });

  test('throws on transient, auth, and cancelled resource fetches', () async {
    final cancelInFlight = CancellationToken();
    final ops = buildOps((request) async {
      final file = request.url.queryParameters['file'];
      return switch (file) {
        '503.png' || '401.png' || '429.png' => http.StreamedResponse(
          const Stream.empty(),
          int.parse(file!.substring(0, 3)),
        ),
        'cancelled-offline.png' => () {
          cancelInFlight.cancel();
          throw const SocketException('aborted');
        }(),
        _ => throw const SocketException('offline'),
      };
    });

    for (final status in [503, 401, 429]) {
      await expectLater(
        ops.getBookResource(chapterId: 8, file: '$status.png'),
        throwsA(isA<Exception>()),
      );
    }
    await expectLater(
      ops.getBookResource(chapterId: 8, file: 'socket.png'),
      throwsA(isA<SocketException>()),
    );
    await expectLater(
      ops.getBookResource(
        chapterId: 8,
        file: 'cancelled-offline.png',
        cancellationToken: cancelInFlight,
      ),
      throwsA(isA<CancellationException>()),
    );
  });

  test('throws on failed or empty book page and stream responses', () async {
    final ops404 = buildOps(
      (_) async => http.StreamedResponse(const Stream.empty(), 404),
    );
    final ops503 = buildOps(
      (_) async => http.StreamedResponse(const Stream.empty(), 503),
    );
    final opsEmpty = buildOps(
      (_) async => http.StreamedResponse(const Stream.empty(), 200),
    );

    await expectLater(
      ops404.getPageContent(chapterId: 60, page: 0),
      throwsA(isA<Exception>()),
    );
    await expectLater(
      ops404.streamImagePage(chapterId: 60, page: 0).toList(),
      throwsA(isA<Exception>()),
    );
    await expectLater(
      ops503.streamPdf(chapterId: 60).toList(),
      throwsA(isA<Exception>()),
    );
    await expectLater(
      opsEmpty.getPageContent(chapterId: 60, page: 0),
      throwsA(isA<Exception>()),
    );
  });
}
