import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/chapters_dao.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/chapter_model.dart';
import 'package:kover/models/encoded_bytes.dart';
import 'package:kover/models/enums/order_by_option.dart';
import 'package:kover/models/enums/sort_direction.dart';
import 'package:kover/models/image_model.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/sync/chapter_sync_operations.dart';
import 'package:kover/utils/chunked_fetch.dart';
import 'package:kover/utils/logging.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:rxdart/rxdart.dart';

part 'chapters_repository.g.dart';

@Riverpod(keepAlive: true)
ChaptersRepository chaptersRepository(Ref ref) {
  final db = ref.watch(databaseProvider);
  final storage = ref.watch(storageAdapterProvider);
  final restClient = ref.watch(restClientProvider);
  final serverInstanceId = ref.watch(activeServerInstanceIdProvider);
  final userId = ref.watch(activeLocalUserIdProvider);
  if (serverInstanceId == null || userId == null) {
    throw NoCredentialsException();
  }
  final client = ChapterSyncOperations(client: restClient);

  return ChaptersRepository(
    db: db,
    storage: storage,
    client: client,
    serverInstanceId: serverInstanceId,
    userId: userId,
  );
}

class const ChaptersRepository({
  required final AppDatabase _db,
  required final StorageAdapter _storage,
  required final ChapterSyncOperations _client,
  required final int _serverInstanceId,
  required final int _userId,
}) {
  /// Get chapter by [chapterId]
  Future<ChapterModel> getChapter({required int chapterId}) async {
    final chapter = await _db.chaptersDao
        .chapter(
          chapterId,
          serverInstanceId: _serverInstanceId,
          userId: _userId,
        )
        .getSingle();
    return ChapterModel.fromDatabaseModel(chapter);
  }

  /// Watch [chapterId]
  Stream<ChapterModel> watchChapter({
    required int chapterId,
  }) {
    return _db.chaptersDao
        .chapter(
          chapterId,
          serverInstanceId: _serverInstanceId,
          userId: _userId,
        )
        .watchSingleOrNull()
        .whereNotNull()
        .map(ChapterModel.fromDatabaseModel);
  }

  /// Watch [chapterId] combined with its relations (tags, genres, people)
  Stream<ChapterModel> watchChapterWithMetadata({
    required int chapterId,
  }) {
    final chapter = _db.chaptersDao
        .chapter(
          chapterId,
          serverInstanceId: _serverInstanceId,
          userId: _userId,
        )
        .watchSingleOrNull()
        .whereNotNull();
    final relations = _db.chaptersDao.watchChapterRelations(
      serverInstanceId: _serverInstanceId,
      userId: _userId,
      chapterId: chapterId,
    );

    return Rx.combineLatest2(chapter, relations, (c, r) {
      return ChapterModel.fromRelations(
        ChapterModel.fromDatabaseModel(c),
        r,
      );
    });
  }

  /// Search chapters by [query]. Optionally filter by [volumeId] and/or [seriesId]
  Future<List<ChapterModel>> searchChapters(
    String query, {
    int? volumeId,
    int? seriesId,
  }) async {
    if (query.isEmpty) return [];

    final results = await _db.chaptersDao.searchChapters(
      query,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
      volumeId: volumeId,
      seriesId: seriesId,
    );

    return results.map(ChapterModel.fromDatabaseModel).toList();
  }

  /// Watch chapters for series [seriesId], sliced by [kind], optionally
  /// restricted to [volumeId], filtered by [query], and excluding fully read
  /// chapters when [hideRead] is true.
  Stream<List<ChapterModel>> watchFilteredChapters({
    required int seriesId,
    int? volumeId,
    ChapterKind kind = .chapters,
    String query = '',
    OrderedSortOption orderBy = .sortOrder,
    SortDirection direction = .ascending,
    bool hideRead = false,
    bool downloadedOnly = false,
  }) {
    return _db.chaptersDao
        .watchFilteredChapters(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          seriesId: seriesId,
          volumeId: volumeId,
          kind: kind,
          query: query,
          orderBy: orderBy,
          direction: direction,
          hideRead: hideRead,
          downloadedOnly: downloadedOnly,
        )
        .watch()
        .map(
          (chapters) => chapters.map(ChapterModel.fromDatabaseModel).toList(),
        );
  }

  /// Watch the number of pages read for [chapterId]
  Stream<int> watchPagesRead({required int chapterId}) {
    return _db.chaptersDao
        .watchPagesRead(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
          chapterId: chapterId,
        )
        .map((n) => n ?? 0);
  }

  /// Watch the chapter cover for [chapterId]
  Stream<ImageModel?> watchChapterCover(int chapterId) {
    return _db.chaptersDao
        .chapterCover(
          serverInstanceId: _serverInstanceId,
          chapterId: chapterId,
        )
        .watchSingleOrNull()
        .distinct()
        .asyncMap((
          cover,
        ) async {
          if (cover != null) {
            final bytes = await _storage.readBytes(cover.path);
            if (bytes != null && bytes.isNotEmpty) {
              return ImageModel(data: EncodedBytes(bytes));
            }
          }
          try {
            final remoteCover = await _client.getChapterCover(chapterId);
            if (remoteCover != null) {
              return ImageModel(data: EncodedBytes(remoteCover));
            }
          } catch (e, stacktrace) {
            log.error(
              'failed to fetch series cover for chapter',
              error: e,
              stacktrace: stacktrace,
              attributes: {'chapter_id': chapterId},
            );
          }

          return null;
        });
  }

  /// Fetch all missing chapter covers
  Future<void> fetchMissingCovers() async {
    final missing = await _db.chaptersDao.getMissingCovers(
      serverInstanceId: _serverInstanceId,
    );
    await chunkedFetch(
      items: missing,
      fetchCallback: (id) async {
        final bytes = await _client.getChapterCover(id);
        if (bytes == null) return null;
        final path = StorageAdapter.coverKey(.chapters, id);
        await _storage.writeBytes(path, bytes);
        return ChapterCoversCompanion.insert(
          serverInstanceId: _serverInstanceId,
          chapterId: id,
          path: path,
          lastModified: DateTime.timestamp(),
        );
      },
      upsertCallback: (batch) => _db.chaptersDao.upsertChapterCoversBatch(
        batch.whereType(),
        serverInstanceId: _serverInstanceId,
      ),
    );
  }
}
