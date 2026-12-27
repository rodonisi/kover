import 'dart:async';

import 'package:chopper/chopper.dart';
import 'package:drift/drift.dart' hide CancellationException, Expression;
import 'package:html/parser.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/encoded_bytes.dart';
import 'package:kover/models/page_content.dart';
import 'package:kover/utils/cancellation_token.dart';
import 'package:kover/utils/epub_font_parser.dart';
import 'package:kover/utils/epub_resource_normalizer.dart';
import 'package:kover/utils/logging.dart';
import 'package:pool/pool.dart';

/// Deadline for a single network request or initial stream response headers.
const _requestTimeout = Duration(minutes: 1);

/// Maximum idle gap between streamed response body chunks.
const _streamStallTimeout = Duration(seconds: 30);

class const BookSyncOperations({
  required final Openapi _client,
  required final String _apiKey,
  required final int _serverInstanceId,
}) {
  /// Get the book chapter to page mapping (aka TOC) for [chapterId].
  Future<Iterable<BookChaptersTableCompanion>> getBookChapters(
    int chapterId,
  ) async {
    final res = await _client.apiBookChapterIdChaptersGet(
      chapterId: chapterId,
    );
    if (!res.isSuccessful || res.body == null) {
      throw Exception('Failed to load book chapters: ${res.error}');
    }
    return _flattenChapters(chapterId, res.body!, null);
  }

  /// Get image [page] for [chapterId]
  Future<Uint8List> getImagePage({
    required int chapterId,
    required int page,
  }) async {
    final res = await _client.apiReaderImageGet(
      chapterId: chapterId,
      page: page,
      apiKey: _apiKey,
    );

    if (!res.isSuccessful || res.bodyBytes.isEmpty) {
      throw Exception(
        'Failed to load reader image: ${res.error ?? 'empty response'}',
      );
    }

    return res.bodyBytes;
  }

  /// Streams image [page] bytes for [chapterId].
  Stream<List<int>> streamImagePage({
    required int chapterId,
    required int page,
    CancellationToken? cancellationToken,
  }) => _streamBytes(
    path: '/api/Reader/image',
    parameters: {
      'chapterId': chapterId,
      'page': page,
      'apiKey': _apiKey,
    },
    label: 'reader image',
    cancellationToken: cancellationToken,
  );

  /// Get PDF for [chapterId]
  Future<Uint8List> getPdf({required int chapterId}) async {
    final res = await _client.apiReaderPdfGet(
      chapterId: chapterId,
      apiKey: _apiKey,
    );

    if (!res.isSuccessful || res.bodyBytes.isEmpty) {
      throw Exception('Failed to load PDF: ${res.error ?? 'empty response'}');
    }

    return res.bodyBytes;
  }

  /// Streams PDF bytes for [chapterId].
  Stream<List<int>> streamPdf({
    required int chapterId,
    CancellationToken? cancellationToken,
  }) => _streamBytes(
    path: '/api/Reader/pdf',
    parameters: {
      'chapterId': chapterId,
      'apiKey': _apiKey,
    },
    label: 'PDF',
    cancellationToken: cancellationToken,
  );

  /// Fetches and normalizes EPUB spine [page] for [chapterId], resolving all
  /// chapter-local image resources referenced by the page.
  Future<PageContent> getPageContent({
    required int chapterId,
    required int page,
    CancellationToken? cancellationToken,
    bool failOnResourceError = false,
  }) async {
    cancellationToken?.throwIfCancelled();
    final html = await _awaitCancellable(
      _getRawBookPage(chapterId: chapterId, page: page),
      cancellationToken,
    );
    cancellationToken?.throwIfCancelled();

    final frag = EpubResourceNormalizer.normalize(parseFragment(html));
    final fonts = EpubFontParser.parse(frag.querySelectorAll('style'));
    final imageKeys = EpubResourceNormalizer.collectEpubImageKeys(frag);
    if (imageKeys.isEmpty) {
      return PageContent(root: frag, fonts: fonts);
    }

    final resources = <String, EncodedBytes>{};
    final pool = Pool(4);
    var failed = false;
    try {
      await Future.wait([
        for (final key in imageKeys)
          pool.withResource(() async {
            if (failed) return;
            try {
              final bytes = await getBookResource(
                chapterId: chapterId,
                file: key,
                cancellationToken: cancellationToken,
              );
              if (bytes != null) {
                resources[key] = EncodedBytes(bytes);
              }
            } on CancellationException {
              failed = true;
              rethrow;
            } catch (e, stacktrace) {
              if (failOnResourceError) {
                failed = true;
                rethrow;
              }
              log.error(
                'failed to fetch epub page image',
                error: e,
                stacktrace: stacktrace,
                attributes: {'chapter_id': chapterId, 'file': key},
              );
            }
          }),
      ]);
    } finally {
      await pool.close();
    }

    return PageContent(
      root: frag,
      fonts: fonts,
      resources: resources.isEmpty ? const {} : Map.unmodifiable(resources),
    );
  }

  /// Fetches raw EPUB resource [file] for [chapterId], returning `null` when
  /// the resource is missing (`400` or `404`) or empty.
  Future<Uint8List?> getBookResource({
    required int chapterId,
    required String file,
    CancellationToken? cancellationToken,
  }) async {
    cancellationToken?.throwIfCancelled();
    try {
      final bytes = await _awaitCancellable(
        _fetchBookResource(chapterId: chapterId, file: file),
        cancellationToken,
      );
      cancellationToken?.throwIfCancelled();
      return bytes;
    } catch (_) {
      cancellationToken?.throwIfCancelled();
      rethrow;
    }
  }

  static Future<T> _awaitCancellable<T>(
    Future<T> future,
    CancellationToken? cancellationToken,
  ) {
    cancellationToken?.throwIfCancelled();
    final timed = future.timeout(_requestTimeout);
    if (cancellationToken == null) return timed;
    final completer = Completer<T>();
    late void Function() removeCancel;
    removeCancel = cancellationToken.onCancel(() {
      if (!completer.isCompleted) {
        completer.completeError(CancellationException());
      }
    });
    unawaited(
      timed.then<void>(
        (value) {
          removeCancel();
          if (!completer.isCompleted) completer.complete(value);
        },
        onError: (Object error, StackTrace stacktrace) {
          removeCancel();
          if (!completer.isCompleted) {
            completer.completeError(error, stacktrace);
          }
        },
      ),
    );
    return completer.future;
  }

  Future<Uint8List?> _fetchBookResource({
    required int chapterId,
    required String file,
  }) async {
    final res = await _client.apiBookChapterIdBookResourcesGet(
      chapterId: chapterId,
      file: file,
    );
    if (res.isSuccessful) {
      return res.bodyBytes.isEmpty ? null : res.bodyBytes;
    }
    if (res.statusCode == 400 || res.statusCode == 404) {
      log.debug(
        'epub book resource not found',
        attributes: {
          'chapter_id': chapterId,
          'file': file,
          'status_code': res.statusCode,
        },
      );
      return null;
    }
    throw Exception('Failed to load book resource: ${res.statusCode}');
  }

  Stream<List<int>> _streamBytes({
    required String path,
    required Map<String, dynamic> parameters,
    required String label,
    CancellationToken? cancellationToken,
  }) {
    late final StreamController<List<int>> controller;
    final abort = Completer<void>();
    StreamSubscription<List<int>>? sub;
    void Function()? removeCancel;
    var hasBytes = false;
    var done = false;

    TimeoutException stalled() =>
        TimeoutException('Stream stalled loading $label', _streamStallTimeout);

    void finish() {
      if (done) return;
      done = true;
      removeCancel?.call();
      sub?.cancel().ignore();
    }

    void fail(Object error, [StackTrace? stackTrace]) {
      if (done) return;
      finish();
      final reported =
          cancellationToken != null && cancellationToken.isCancelled
          ? CancellationException()
          : error;
      if (!controller.isClosed) {
        controller.addError(reported, stackTrace);
        unawaited(controller.close());
      }
    }

    controller = StreamController<List<int>>(
      onListen: () async {
        removeCancel = cancellationToken?.onCancel(() {
          if (!abort.isCompleted) abort.complete();
          fail(CancellationException());
        });
        if (done) return;
        try {
          final body =
              await _sendStreamRequest(
                request: Request(
                  HttpMethod.Get,
                  Uri(path: path),
                  _client.client.baseUrl,
                  parameters: parameters,
                  abortTrigger: abort.future,
                ),
                label: label,
                isDone: () => done,
              ).timeout(
                _requestTimeout,
                onTimeout: () {
                  if (!abort.isCompleted) abort.complete();
                  throw TimeoutException(
                    'Timed out loading $label',
                    _requestTimeout,
                  );
                },
              );
          if (done) {
            body.listen(null).cancel().ignore();
            return;
          }
          sub = body
              .timeout(
                _streamStallTimeout,
                onTimeout: (_) {
                  if (!abort.isCompleted) abort.complete();
                  fail(stalled());
                },
              )
              .listen(
                (chunk) {
                  if (done || chunk.isEmpty) return;
                  hasBytes = true;
                  controller.add(chunk);
                },
                onError: fail,
                onDone: () {
                  if (done) return;
                  if (!hasBytes) {
                    fail(Exception('Failed to load $label: empty response'));
                    return;
                  }
                  finish();
                  unawaited(controller.close());
                },
                cancelOnError: true,
              );
          if (controller.isPaused) sub?.pause();
        } on Object catch (e, st) {
          fail(e, st);
        }
      },
      onPause: () => sub?.pause(),
      onResume: () => sub?.resume(),
      onCancel: () {
        if (!done && !abort.isCompleted) abort.complete();
        finish();
      },
    );
    return controller.stream;
  }

  Future<Stream<List<int>>> _sendStreamRequest({
    required Request request,
    required String label,
    required bool Function() isDone,
  }) async {
    final res = await _client.client.send<Stream<List<int>>, List<int>>(
      request,
      responseConverter: (r) => r as Response<Stream<List<int>>>,
    );
    if (!res.isSuccessful || res.body == null) {
      if (res.error case final Stream<List<int>> errorStream) {
        errorStream.listen(null).cancel().ignore();
      }
      throw Exception('Failed to load $label: ${res.statusCode}');
    }
    if (isDone()) {
      res.body!.listen(null).cancel().ignore();
      throw CancellationException();
    }
    return res.body!;
  }

  Iterable<BookChaptersTableCompanion> _flattenChapters(
    int chapterId,
    List<BookChapterItem> items,
    int? parentPage,
  ) sync* {
    for (final item in items) {
      yield BookChaptersTableCompanion.insert(
        serverInstanceId: _serverInstanceId,
        chapterId: chapterId,
        title: item.title!,
        page: item.page!,
        parentPage: Value(parentPage),
      );
      if (item.children != null && item.children!.isNotEmpty) {
        yield* _flattenChapters(chapterId, item.children!, item.page!);
      }
    }
  }

  Future<String> _getRawBookPage({
    required int chapterId,
    required int page,
  }) async {
    final res = await _client.apiBookChapterIdBookPageGet(
      chapterId: chapterId,
      page: page,
    );

    if (!res.isSuccessful || res.body == null || res.body!.isEmpty) {
      throw Exception('Failed to load book page: ${res.statusCode}');
    }

    return res.body!;
  }
}
