import 'dart:async';

import 'package:chopper/chopper.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/repository/annotation_repository.dart';
import 'package:kover/riverpod/repository/book_repository.dart';
import 'package:kover/riverpod/repository/bookmark_repository.dart';
import 'package:kover/riverpod/repository/chapters_repository.dart';
import 'package:kover/riverpod/repository/collections_repository.dart';
import 'package:kover/riverpod/repository/libraries_repository.dart';
import 'package:kover/riverpod/repository/reader_repository.dart';
import 'package:kover/riverpod/repository/reading_lists_repository.dart';
import 'package:kover/riverpod/repository/series_repository.dart';
import 'package:kover/riverpod/repository/server_fonts_repository.dart';
import 'package:kover/riverpod/repository/server_settings_repository.dart';
import 'package:kover/riverpod/repository/smart_filters_repository.dart';
import 'package:kover/riverpod/repository/volumes_repository.dart';
import 'package:kover/riverpod/repository/want_to_read_repository.dart';
import 'package:kover/sync/annotation_sync_operations.dart';
import 'package:kover/sync/book_sync_operations.dart';
import 'package:kover/sync/bookmark_sync_operations.dart';
import 'package:kover/sync/chapter_sync_operations.dart';
import 'package:kover/sync/collection_sync_operations.dart';
import 'package:kover/sync/font_sync_operations.dart';
import 'package:kover/sync/libraries_sync_operations.dart';
import 'package:kover/sync/reader_sync_operations.dart';
import 'package:kover/sync/reading_list_sync_operations.dart';
import 'package:kover/sync/series_sync_operations.dart';
import 'package:kover/sync/server_settings_sync_operations.dart';
import 'package:kover/sync/smart_filters_sync_operations.dart';
import 'package:kover/sync/volume_sync_operations.dart';
import 'package:kover/sync/want_to_read_sync_operations.dart';
import 'package:kover/utils/http_client/chopper_client.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:pool/pool.dart';

class SyncEngine({
  required final SeriesRepository seriesRepo,
  required final BookRepository bookRepo,
  required final BookmarkRepository bookmarkRepo,
  required final AnnotationRepository annotationRepo,
  required final LibrariesRepository librariesRepo,
  required final WantToReadRepository wantToReadRepo,
  required final ReaderRepository readerRepo,
  required final VolumesRepository volumesRepo,
  required final ChaptersRepository chaptersRepo,
  required final ServerSettingsRepository serverSettingsRepo,
  required final ServerFontsRepository serverFontsRepo,
  required final CollectionsRepository collectionsRepo,
  required final ReadingListsRepository readingListsRepo,
  required final SmartFiltersRepository smartFiltersRepo,
  final AppDatabase? database,
  final bool ownsDatabase = false,
  final void Function()? disposeClient,
  final Duration closeTimeout = const Duration(seconds: 5),
}) {
  final _pool = Pool(8);
  final Set<Future<void>> _activePhases = {};
  Future<bool>? _closeFuture;
  Future<void>? _databaseCloseFuture;
  bool _closed = false;
  bool _clientDisposed = false;
  bool _databaseClosed = false;

  factory fromCredentials({
    required String url,
    required String apiKey,
    Map<String, String> customHeaders = const {},
    bool ignoreCertificateValidation = false,
    required int serverInstanceId,
    required int userId,
    String? storageNamespace,
    AppDatabase? database,
    StorageAdapter? baseStorage,
    Duration closeTimeout = const Duration(seconds: 5),
  }) {
    final ownsDatabase = database == null;
    final db = database ?? AppDatabase.open();
    try {
      final storage = StorageAdapter.scoped(
        base: baseStorage ?? StorageAdapter(),
        serverInstanceId: serverInstanceId,
        namespace: storageNamespace,
      );
      final chopper = getChopperClient(
        Uri.parse(url),
        apiKey,
        customHeaders: customHeaders,
        ignoreCertificateValidation: ignoreCertificateValidation,
      );
      try {
        return _buildSyncEngine(
          db: db,
          ownsDatabase: ownsDatabase,
          storage: storage,
          chopper: chopper,
          apiKey: apiKey,
          serverInstanceId: serverInstanceId,
          userId: userId,
          closeTimeout: closeTimeout,
        );
      } catch (_) {
        chopper.dispose();
        chopper.httpClient.close();
        rethrow;
      }
    } catch (_) {
      if (ownsDatabase) {
        unawaited(db.close());
      }
      rethrow;
    }
  }

  static SyncEngine _buildSyncEngine({
    required AppDatabase db,
    required bool ownsDatabase,
    required StorageAdapter storage,
    required ChopperClient chopper,
    required String apiKey,
    required int serverInstanceId,
    required int userId,
    required Duration closeTimeout,
  }) {
    final client = Openapi.create(client: chopper);

    final seriesRepo = SeriesRepository(
      db: db,
      storage: storage,
      client: SeriesSyncOperations(
        client: client,
        serverInstanceId: serverInstanceId,
        userId: userId,
      ),
      volumeClient: VolumeSyncOperations(client: client),
      chapterClient: ChapterSyncOperations(client: client),
      serverInstanceId: serverInstanceId,
      userId: userId,
    );
    final bookRepo = BookRepository(
      db: db,
      storage: storage,
      client: BookSyncOperations(
        client: client,
        apiKey: apiKey,
        serverInstanceId: serverInstanceId,
      ),
      serverInstanceId: serverInstanceId,
    );
    final bookmarkRepo = BookmarkRepository(
      db,
      BookmarkSyncOperations(client),
      serverInstanceId: serverInstanceId,
      userId: userId,
    );
    final annotationRepo = AnnotationRepository(
      db,
      AnnotationSyncOperations(client),
      serverInstanceId: serverInstanceId,
      userId: userId,
    );
    final librariesRepo = LibrariesRepository(
      db: db,
      client: LibrariesSyncOperations(
        client,
        serverInstanceId: serverInstanceId,
        userId: userId,
      ),
      serverInstanceId: serverInstanceId,
      userId: userId,
    );
    final wantToReadRepo = WantToReadRepository(
      db,
      WantToReadSyncOperations(
        client: client,
        serverInstanceId: serverInstanceId,
      ),
      serverInstanceId: serverInstanceId,
      userId: userId,
    );
    final readerRepo = ReaderRepository(
      db: db,
      readerClient: ReaderSyncOperations(
        client: client,
        serverInstanceId: serverInstanceId,
        userId: userId,
      ),
      serverInstanceId: serverInstanceId,
      userId: userId,
    );
    final volumesRepo = VolumesRepository(
      db: db,
      storage: storage,
      client: VolumeSyncOperations(client: client),
      serverInstanceId: serverInstanceId,
      userId: userId,
    );
    final chaptersRepo = ChaptersRepository(
      db: db,
      storage: storage,
      client: ChapterSyncOperations(client: client),
      serverInstanceId: serverInstanceId,
      userId: userId,
    );
    final serverSettingsRepo = ServerSettingsRepository(
      db: db,
      client: ServerSettingsSyncOperations(
        client: client,
        userId: userId,
      ),
      userId: userId,
    );
    final serverFontsRepo = ServerFontsRepository(
      db: db,
      storage: storage,
      client: FontSyncOperations(
        client: client,
        serverInstanceId: serverInstanceId,
      ),
      serverInstanceId: serverInstanceId,
    );
    final collectionsRepo = CollectionsRepository(
      db: db,
      storage: storage,
      client: CollectionSyncOperations(
        client: client,
        serverInstanceId: serverInstanceId,
      ),
      serverInstanceId: serverInstanceId,
      userId: userId,
    );
    final readingListsRepo = ReadingListsRepository(
      db: db,
      storage: storage,
      client: ReadingListSyncOperations(
        client: client,
        serverInstanceId: serverInstanceId,
      ),
      serverInstanceId: serverInstanceId,
      userId: userId,
    );
    final smartFiltersRepo = SmartFiltersRepository(
      db: db,
      client: SmartFiltersSyncOperations(
        client: client,
        serverInstanceId: serverInstanceId,
        userId: userId,
      ),
      serverInstanceId: serverInstanceId,
      userId: userId,
    );

    return SyncEngine(
      seriesRepo: seriesRepo,
      bookRepo: bookRepo,
      bookmarkRepo: bookmarkRepo,
      annotationRepo: annotationRepo,
      librariesRepo: librariesRepo,
      wantToReadRepo: wantToReadRepo,
      readerRepo: readerRepo,
      volumesRepo: volumesRepo,
      chaptersRepo: chaptersRepo,
      serverSettingsRepo: serverSettingsRepo,
      serverFontsRepo: serverFontsRepo,
      collectionsRepo: collectionsRepo,
      readingListsRepo: readingListsRepo,
      smartFiltersRepo: smartFiltersRepo,
      database: db,
      ownsDatabase: ownsDatabase,
      disposeClient: () {
        chopper.dispose();
        chopper.httpClient.close();
      },
      closeTimeout: closeTimeout,
    );
  }

  /// Closes client/DB resources and reports whether all active phases stopped
  /// within [closeTimeout].
  Future<bool> close() {
    final existing = _closeFuture;
    if (existing != null) return existing;
    _closed = true;
    late final Future<bool> future;
    future = _close().then(
      (stopped) {
        if (!stopped && identical(_closeFuture, future)) {
          _closeFuture = null;
        }
        return stopped;
      },
      onError: (Object error, StackTrace stacktrace) {
        if (identical(_closeFuture, future)) _closeFuture = null;
        Error.throwWithStackTrace(error, stacktrace);
      },
    );
    _closeFuture = future;
    return future;
  }

  Future<bool> _close() async {
    var stopped = true;
    if (!_clientDisposed) {
      try {
        disposeClient?.call();
        _clientDisposed = true;
      } catch (_) {
        stopped = false;
      }
    }

    final pending = _activePhases.toList();
    if (pending.isNotEmpty) {
      try {
        await Future.wait(
          pending.map((run) async {
            try {
              await run;
            } catch (_) {}
          }),
        ).then<void>((_) {}).timeout(closeTimeout);
      } on TimeoutException {
        stopped = false;
      }
    }

    if (ownsDatabase && !_databaseClosed) {
      var timedOut = false;
      try {
        final future = _databaseCloseFuture ??=
            database?.close() ?? Future<void>.value();
        await future.timeout(
          closeTimeout,
          onTimeout: () {
            timedOut = true;
            stopped = false;
          },
        );
        if (!timedOut) _databaseClosed = true;
      } catch (_) {
        _databaseCloseFuture = null;
        stopped = false;
      }
    }
    return stopped;
  }

  Future<void> runPhase(SyncPhase phase) {
    if (_closed) return Future.error(StateError('SyncEngine closed'));
    late final Future<void> run;
    run = _runPhase(phase).whenComplete(() {
      _activePhases.remove(run);
    });
    _activePhases.add(run);
    return run;
  }

  Future<void> _runPhase(SyncPhase phase) async {
    final callback = phase.when(
      allSeries: () =>
          () async => await syncAllSeries(),
      metadata: () =>
          () async => await syncMetadata(),
      tocs: () =>
          () async => await syncTocs(),
      onDeck: () =>
          () async => await syncOnDeck(),
      recentlyAdded: () =>
          () async => await syncRecentlyAdded(),
      recentlyUpdated: () =>
          () async => await syncRecentlyUpdated(),
      libraries: () =>
          () async => await syncLibraries(),
      progress: () =>
          () async => await syncProgress(),
      covers: () =>
          () async => await syncCovers(),
      wantToRead: () =>
          () async => await syncWantToRead(),
      bookmarks: () =>
          () async => await syncBookmarks(),
      annotations: () =>
          () async => await syncAnnotations(),
      collections: () =>
          () async => await syncCollections(),
      readingLists: () =>
          () async => await syncReadingLists(),
      smartFilters: () =>
          () async => await syncSmartFilters(),
      sidenav: () =>
          () async => await syncSidenav(),
      dashboard: () =>
          () async => await syncDashboard(),
      refreshServerSettings: () =>
          () async => await refreshServerSettings(),
      refreshServerFonts: () =>
          () async => await refreshServerFonts(),
      refreshMetadata: (seriesId) =>
          () async => await refreshMetadataAndDetails(seriesId: seriesId),
      refreshCovers: (seriesId) =>
          () async => await refreshCovers(seriesId: seriesId),
      refreshToc: (chapterId) =>
          () async => await refreshToc(chapterId: chapterId),
      refreshChapterProgress: (chapterId) =>
          () async => await refreshChapterProgress(chapterId: chapterId),
      refreshChapterAnnotations: (chapterId) =>
          () async => await refreshChapterAnnotations(chapterId: chapterId),
      ensureDetailsAndProgress: (seriesId) =>
          () async => await ensureDetailsAndProgress(seriesId: seriesId),
      seriesDetails: () =>
          () async => await syncSeriesDetails(),
    );

    await callback();
  }

  Future<void> syncAllSeries() async {
    await _pool.withResource(seriesRepo.refreshAllSeries);
  }

  Future<void> syncMetadata() async {
    await _pool.withResource(seriesRepo.fetchMissingMetadata);
  }

  Future<void> syncSeriesDetails() async {
    await _pool.withResource(seriesRepo.refreshOutdatedDetails);
  }

  Future<void> syncTocs() async {
    await _pool.withResource(bookRepo.fetchMissingChaptersTocs);
  }

  Future<void> syncLibraries() async {
    await _pool.withResource(librariesRepo.refreshLibraries);
  }

  Future<void> syncOnDeck() async {
    await _pool.withResource(seriesRepo.syncOnDeck);
  }

  Future<void> syncRecentlyUpdated() async {
    await _pool.withResource(seriesRepo.refreshRecentlyUpdated);
  }

  Future<void> syncRecentlyAdded() async {
    await _pool.withResource(seriesRepo.refreshRecentlyAdded);
  }

  Future<void> syncProgress() async {
    await _pool.withResource(readerRepo.refreshOutdatedProgress);
    await _pool.withResource(readerRepo.mergeProgress);
  }

  Future<void> syncWantToRead() async {
    await _pool.withResource(wantToReadRepo.mergeWantToRead);
    await _pool.withResource(wantToReadRepo.refreshWantToRead);
  }

  Future<void> syncBookmarks() async {
    await _pool.withResource(bookmarkRepo.mergeBookmarks);
    await _pool.withResource(bookmarkRepo.refreshAllBookmarks);
  }

  Future<void> syncAnnotations() async {
    await _pool.withResource(annotationRepo.mergeAnnotations);
    await _pool.withResource(annotationRepo.refreshAllAnnotations);
  }

  Future<void> syncCollections() async {
    await _pool.withResource(collectionsRepo.refreshCollections);
  }

  Future<void> syncReadingLists() async {
    await _pool.withResource(readingListsRepo.refreshReadingLists);
  }

  Future<void> syncCovers() async {
    await Future.wait([
      _pool.withResource(seriesRepo.fetchMissingCovers),
      _pool.withResource(volumesRepo.fetchMissingCovers),
      _pool.withResource(chaptersRepo.fetchMissingCovers),
      _pool.withResource(collectionsRepo.fetchMissingCovers),
      _pool.withResource(readingListsRepo.fetchMissingCovers),
    ]);
  }

  Future<void> syncSidenav() async {
    await _pool.withResource(librariesRepo.refreshSidenav);
  }

  Future<void> syncSmartFilters() async {
    await _pool.withResource(smartFiltersRepo.syncSmartFilters);
  }

  Future<void> syncDashboard() async {
    await _pool.withResource(librariesRepo.refreshDashboard);
  }

  Future<void> refreshMetadataAndDetails({required int seriesId}) async {
    await _pool.withResource(
      () => seriesRepo.refreshMetadataAndDetails(seriesId: seriesId),
    );
  }

  Future<void> ensureDetailsAndProgress({required int seriesId}) async {
    await _pool.withResource(
      () => seriesRepo.refreshMetadataAndDetails(seriesId: seriesId),
    );
    await _pool.withResource(
      () => readerRepo.ensureSeriesProgress(seriesId: seriesId),
    );
  }

  Future<void> refreshCovers({required int seriesId}) async {
    await _pool.withResource(
      () => seriesRepo.refreshCovers(seriesId: seriesId),
    );
  }

  Future<void> refreshToc({required int chapterId}) async {
    await _pool.withResource(
      () => bookRepo.refreshChapterToc(chapterId: chapterId),
    );
  }

  Future<void> refreshChapterProgress({required int chapterId}) async {
    await _pool.withResource(
      () => readerRepo.refreshChapterProgress(chapterId: chapterId),
    );
  }

  Future<void> refreshChapterAnnotations({required int chapterId}) async {
    await _pool.withResource(
      () => annotationRepo.refreshChapterAnnotations(chapterId: chapterId),
    );
  }

  Future<void> refreshServerSettings() async {
    await _pool.withResource(serverSettingsRepo.refreshServerSettings);
  }

  Future<void> refreshServerFonts() async {
    await _pool.withResource(serverFontsRepo.refreshServerFonts);
  }
}
