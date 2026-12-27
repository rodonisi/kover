import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:html/dom.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/book_chapter_model.dart';
import 'package:kover/models/encoded_bytes.dart';
import 'package:kover/models/image_model.dart';
import 'package:kover/models/page_content.dart';
import 'package:kover/models/pdf_model.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/sync/book_sync_operations.dart';
import 'package:kover/utils/chunked_fetch.dart';
import 'package:kover/utils/epub_font_parser.dart';
import 'package:kover/utils/epub_resource_normalizer.dart';
import 'package:kover/utils/logging.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'book_repository.g.dart';

@Riverpod(keepAlive: true)
BookRepository bookRepository(Ref ref) {
  final db = ref.watch(databaseProvider);
  final storage = ref.watch(storageAdapterProvider);
  final restClient = ref.watch(restClientProvider);
  final apiKey = ref.watch(apiKeyProvider);
  final serverInstanceId = ref.watch(activeServerInstanceIdProvider);
  if (serverInstanceId == null) throw NoCredentialsException();

  final client = BookSyncOperations(
    client: restClient,
    apiKey: apiKey!,
    serverInstanceId: serverInstanceId,
  );
  return BookRepository(
    db: db,
    storage: storage,
    client: client,
    serverInstanceId: serverInstanceId,
  );
}

class const BookRepository({
  required final AppDatabase _db,
  required final StorageAdapter _storage,
  required final BookSyncOperations _client,
  required final int _serverInstanceId,
}) {
  /// Watch TOC for [chapterId]
  Stream<List<BookChapterModel>> watchBookChapters(int chapterId) {
    return _db.bookDao
        .watchToc(
          serverInstanceId: _serverInstanceId,
          chapterId: chapterId,
        )
        .map(_buildTree);
  }

  /// Get [page] of [chapterId] as an epub page. Returns the stored page if
  /// [chapterId] is downloaded, otherwise fetches it from the server. Font
  /// bytes are not resolved here; the font manager loads them on demand.
  Future<PageContent> getEpubPage({
    required int chapterId,
    required int page,
    bool allowFetch = true,
  }) async {
    final path = await _downloadedPagePath(chapterId, page);
    if (path == null) {
      return _fetchEpubPage(
        chapterId: chapterId,
        page: page,
        allowFetch: allowFetch,
      );
    }

    log.debug(
      'using downloaded page for chapter',
      attributes: {'chapter_id': chapterId, 'page': page},
    );
    final root = await _readStoredEpubFragment(chapterId, page, path);
    if (root == null) {
      return _fetchEpubPage(
        chapterId: chapterId,
        page: page,
        allowFetch: allowFetch,
      );
    }

    final fonts = EpubFontParser.parse(root.querySelectorAll('style'));
    final imageKeys = EpubResourceNormalizer.collectEpubImageKeys(root);
    final resources = <String, EncodedBytes>{};
    for (final key in imageKeys) {
      final resourceKey = StorageAdapter.chapterResourceKey(
        chapterId,
        sha256.convert(utf8.encode(key)).toString(),
      );
      final resourceBytes = await _storage.readBytes(resourceKey);
      if (resourceBytes != null && resourceBytes.isNotEmpty) {
        resources[key] = EncodedBytes(resourceBytes);
      }
    }

    return PageContent(
      root: root,
      fonts: fonts,
      resources: resources.isEmpty ? const {} : Map.unmodifiable(resources),
    );
  }

  Future<PageContent> _fetchEpubPage({
    required int chapterId,
    required int page,
    required bool allowFetch,
  }) async {
    if (!allowFetch) {
      throw Exception('EPUB page is unavailable offline');
    }
    return _client.getPageContent(chapterId: chapterId, page: page);
  }

  /// Get [page] of [chapterId] as an image page. Returns the stored page if [chapterId] is
  /// downloaded, otherwise fetches it from the server.
  Future<ImageModel> getImagePage({
    required int chapterId,
    required int page,
  }) => _readStoredOrRemote(
    chapterId: chapterId,
    page: page,
    fetch: () => _client.getImagePage(chapterId: chapterId, page: page),
    fromFile: (path) => ImageModel.file(path: path),
    fromBytes: (bytes) => ImageModel(data: EncodedBytes(bytes)),
  );

  Future<PdfModel> getPdf({required int chapterId}) => _readStoredOrRemote(
    chapterId: chapterId,
    page: 0,
    fetch: () => _client.getPdf(chapterId: chapterId),
    fromFile: (path) => PdfModel.file(path: path),
    fromBytes: (bytes) => PdfModel(data: EncodedBytes(bytes)),
  );

  Future<T> _readStoredOrRemote<T>({
    required int chapterId,
    required int page,
    required Future<Uint8List> Function() fetch,
    required T Function(String path) fromFile,
    required T Function(Uint8List bytes) fromBytes,
  }) async {
    final path = await _downloadedPagePath(chapterId, page);
    if (path == null) {
      return fromBytes(await fetch());
    }

    log.debug(
      'using downloaded page for chapter',
      attributes: {'chapter_id': chapterId, 'page': page},
    );
    if (await _storage.resolveFilePath(path) case final filePath?) {
      return fromFile(filePath);
    }
    final bytes = await _storage.readBytes(path);
    if (bytes != null && bytes.isNotEmpty) {
      return fromBytes(bytes);
    }

    return fromBytes(await fetch());
  }

  Future<String?> _downloadedPagePath(int chapterId, int page) async {
    if (!await _db.downloadDao
        .isChapterDownloaded(
          serverInstanceId: _serverInstanceId,
          chapterId: chapterId,
        )
        .getSingle()) {
      return null;
    }
    final row = await _db.downloadDao
        .getPage(
          serverInstanceId: _serverInstanceId,
          chapterId: chapterId,
          page: page,
        )
        .getSingleOrNull();
    return row?.path;
  }

  Future<DocumentFragment?> _readStoredEpubFragment(
    int chapterId,
    int page,
    String path,
  ) async {
    try {
      final bytes = await _storage.readBytes(path);
      if (bytes == null || bytes.isEmpty) return null;
      return DocumentFragment.html(utf8.decode(bytes));
    } on FormatException catch (e) {
      log.warning(
        'failed to read local epub page',
        attributes: {'chapter_id': chapterId, 'page': page, 'error': e},
      );
      return null;
    }
  }

  /// Refresh the table of contents for [chapterId] by fetching it from the
  /// server and updating the local database.
  Future<void> refreshChapterToc({required int chapterId}) async {
    final entries = await _client.getBookChapters(chapterId);
    await _db.bookDao.upsertTocBatch(
      entries,
      serverInstanceId: _serverInstanceId,
    );
  }

  /// Fetch the table of contents for all chapters that are missing it.
  Future<void> fetchMissingChaptersTocs() async {
    final chapters = await _db.bookDao.getMissingTocChapterIds(
      serverInstanceId: _serverInstanceId,
    );

    await chunkedFetch(
      items: chapters,
      fetchCallback: (id) => _client.getBookChapters(id),
      upsertCallback: (batch) async {
        final flat = batch.expand((e) => e).toList();
        return _db.bookDao.upsertTocBatch(
          flat,
          serverInstanceId: _serverInstanceId,
        );
      },
    );
  }

  static List<BookChapterModel> _buildTree(
    List<BookChaptersTableData> rows,
  ) {
    List<BookChapterModel> build(int? parentPage) {
      return rows
          .where(
            (r) => r.parentPage == parentPage && r.page != parentPage,
          )
          .map(
            (r) => BookChapterModel(
              title: r.title,
              page: r.page,
              children: build(r.page),
            ),
          )
          .toList();
    }

    return build(null);
  }
}
