import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/experimental/persist.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/api/openapi.swagger.dart' show Openapi;
import 'package:kover/database/app_database.dart';
import 'package:kover/models/credential_model.dart';
import 'package:kover/models/enums/font_provider.dart';
import 'package:kover/models/enums/library_type.dart';
import 'package:kover/riverpod/managers/download_manager/download_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/connectivity.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/riverpod/repository/download_queue_repository.dart';
import 'package:kover/riverpod/repository/secure_storage.dart';
import 'package:kover/riverpod/repository/storage_repository.dart';
import 'package:kover/utils/storage/storage_adapter.dart';

import '../../helpers/database_scope.dart';
import '../../utils/storage/memory_storage_adapter.dart';

void main() {
  const server = 1;
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase database;
  late MemoryStorageAdapter storage;

  void mockPathProvider(String path) {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMessageHandler(
      'plugins.flutter.io/path_provider',
      (_) async => const StandardMethodCodec().encodeSuccessEnvelope(path),
    );
    messenger.setMockMessageHandler(
      'dev.flutter.pigeon.path_provider_foundation.PathProviderApi.getDirectoryPath',
      (_) async => const StandardMessageCodec().encodeMessage(<Object?>[path]),
    );
  }

  void clearPathProviderMock() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMessageHandler('plugins.flutter.io/path_provider', null);
    messenger.setMockMessageHandler(
      'dev.flutter.pigeon.path_provider_foundation.PathProviderApi.getDirectoryPath',
      null,
    );
  }

  setUp(() async {
    database = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await seedScope(database);
    storage = MemoryStorageAdapter();
    mockPathProvider('/nonexistent_support_dir');
  });

  tearDown(() async {
    PaintingBinding.instance.imageCache.clear();
    clearPathProviderMock();
    await database.close();
  });

  ProviderContainer buildContainer({
    CredentialModel? credential = const CredentialModel(
      url: 'https://kavita.example',
      apiKey: 'secret',
    ),
    bool stubRestClient = true,
    MemoryStorageAdapter? baseStorage,
    int serverId = server,
    int accountId = 1,
  }) {
    return ProviderContainer.test(
      overrides: [
        databaseProvider.overrideWithValue(database),
        secureStorageProvider.overrideWithValue(
          Storage<String, String>.inMemory(),
        ),
        if (baseStorage != null)
          baseStorageAdapterProvider.overrideWithValue(baseStorage)
        else
          storageAdapterProvider.overrideWithValue(storage),
        storageProvider.overrideWith(
          (_) => Future.value(Storage<String, String>.inMemory()),
        ),
        activeCredentialProvider.overrideWithValue(credential),
        activeServerInstanceIdProvider.overrideWithValue(serverId),
        activeLocalUserIdProvider.overrideWithValue(accountId),
        apiKeyProvider.overrideWithValue('secret'),
        if (stubRestClient)
          restClientProvider.overrideWithValue(Openapi.create()),
        hasConnectionProvider.overrideWith((_) => Stream.value(false)),
        syncManagerProvider.overrideWithBuild((_, _) => const SyncState.idle()),
      ],
    );
  }

  Future<DownloadManager> initManager(ProviderContainer container) async {
    final connSub = container.listen(hasConnectionProvider, (_, _) {});
    final mgrSub = container.listen(downloadManagerProvider, (_, _) {});
    addTearDown(connSub.close);
    addTearDown(mgrSub.close);
    await container.read(hasConnectionProvider.future);
    await container.read(downloadManagerProvider.future);
    return container.read(downloadManagerProvider.notifier);
  }

  Future<void> seedDownloadedChapter({
    required int id,
    required int volumeId,
    required int seriesId,
  }) async {
    final now = DateTime.utc(2026);
    await database
        .into(database.libraries)
        .insert(
          LibrariesCompanion.insert(
            serverInstanceId: server,
            id: 1,
            name: 'L',
            type: LibraryType.manga,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await database
        .into(database.series)
        .insertOnConflictUpdate(
          SeriesCompanion.insert(
            serverInstanceId: server,
            id: seriesId,
            libraryId: 1,
            name: 'Series $seriesId',
            format: .image,
            created: now,
          ),
        );
    await database
        .into(database.volumes)
        .insertOnConflictUpdate(
          VolumesCompanion.insert(
            serverInstanceId: server,
            id: volumeId,
            seriesId: seriesId,
            minNumber: 1,
            maxNumber: 1,
            pages: 1,
            created: now,
            lastModified: now,
          ),
        );
    await database
        .into(database.chapters)
        .insert(
          ChaptersCompanion.insert(
            serverInstanceId: server,
            id: id,
            volumeId: volumeId,
            seriesId: seriesId,
            format: .image,
            minNumber: 1,
            maxNumber: 1,
            sortOrder: 1,
            ageRating: .unknown,
            publicationStatus: .unknown,
            wordCount: 0,
            releaseDate: now,
            created: now,
            lastModified: now,
            pages: 1,
          ),
        );
    final key = StorageAdapter.chapterPageKey(id, 0);
    await storage.writeBytes(key, Uint8List.fromList([1, 2, 3, 4]));
    await database.downloadDao.insertPage(
      DownloadedPagesCompanion.insert(
        serverInstanceId: server,
        chapterId: id,
        page: 0,
        path: key,
      ),
      serverInstanceId: server,
    );
  }

  Future<void> seedAllBuckets() async {
    await seedDownloadedChapter(id: 1, volumeId: 1, seriesId: 1);
    await database.seriesDao.upsertSeriesCover(
      serverInstanceId: server,
      SeriesCoversCompanion.insert(
        serverInstanceId: server,
        seriesId: 1,
        path: StorageAdapter.coverKey(.series, 1),
        lastModified: DateTime.utc(2026),
      ),
    );
    await database.serverFontsDao.upsert(
      [
        ServerFontsCompanion.insert(
          serverInstanceId: server,
          id: 7,
          family: 'Inter',
          provider: FontProvider.system,
          path: StorageAdapter.serverFontKey(7),
        ),
      ],
      serverInstanceId: server,
    );
    await storage.writeBytes(
      StorageAdapter.coverKey(.series, 1),
      Uint8List.fromList([4, 5]),
    );
    await storage.writeBytes(
      StorageAdapter.serverFontKey(7),
      Uint8List.fromList([6]),
    );
  }

  Future<void> seedServerBuckets({
    required int serverInstanceId,
    required int userId,
    required MemoryStorageAdapter base,
  }) async {
    final now = DateTime.utc(2026);
    final scoped = StorageAdapter.scoped(
      base: base,
      serverInstanceId: serverInstanceId,
    );
    await seedScope(
      database,
      serverInstanceId: serverInstanceId,
      userId: userId,
      remoteUserId: 42,
      username: 'user-$userId',
    );
    await database
        .into(database.libraries)
        .insert(
          LibrariesCompanion.insert(
            serverInstanceId: serverInstanceId,
            id: 1,
            name: 'Library',
            type: LibraryType.manga,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await database
        .into(database.series)
        .insert(
          SeriesCompanion.insert(
            serverInstanceId: serverInstanceId,
            id: 1,
            libraryId: 1,
            name: 'Series',
            format: .image,
            created: now,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await database
        .into(database.volumes)
        .insert(
          VolumesCompanion.insert(
            serverInstanceId: serverInstanceId,
            id: 1,
            seriesId: 1,
            minNumber: 1,
            maxNumber: 1,
            pages: 1,
            created: now,
            lastModified: now,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await database
        .into(database.chapters)
        .insert(
          ChaptersCompanion.insert(
            serverInstanceId: serverInstanceId,
            id: 1,
            volumeId: 1,
            seriesId: 1,
            format: .image,
            minNumber: 1,
            maxNumber: 1,
            sortOrder: 1,
            ageRating: .unknown,
            publicationStatus: .unknown,
            wordCount: 0,
            releaseDate: now,
            created: now,
            lastModified: now,
            pages: 1,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await database
        .into(database.readingProgress)
        .insert(
          ReadingProgressCompanion.insert(
            userId: userId,
            serverInstanceId: serverInstanceId,
            chapterId: 1,
            volumeId: 1,
            seriesId: 1,
            libraryId: 1,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    await database
        .into(database.userSettings)
        .insert(
          UserSettingsCompanion.insert(userId: Value(userId)),
          mode: InsertMode.insertOrIgnore,
        );
    await database
        .into(database.highlightSlots)
        .insert(
          HighlightSlotsCompanion.insert(userId: userId, slotNumber: 1),
          mode: InsertMode.insertOrIgnore,
        );
    final pageKey = StorageAdapter.chapterPageKey(1, 0);
    final coverKey = StorageAdapter.coverKey(.series, 1);
    final fontKey = StorageAdapter.serverFontKey(7);
    await scoped.writeBytes(pageKey, Uint8List.fromList([1, 2]));
    await scoped.writeBytes(coverKey, Uint8List.fromList([3, 4]));
    await scoped.writeBytes(fontKey, Uint8List.fromList([5]));
    await database.downloadDao.insertPage(
      DownloadedPagesCompanion.insert(
        serverInstanceId: serverInstanceId,
        chapterId: 1,
        page: 0,
        path: pageKey,
      ),
      serverInstanceId: serverInstanceId,
    );
    await database.seriesDao.upsertSeriesCover(
      serverInstanceId: serverInstanceId,
      SeriesCoversCompanion.insert(
        serverInstanceId: serverInstanceId,
        seriesId: 1,
        path: coverKey,
        lastModified: now,
      ),
    );
    await database.serverFontsDao.upsert(
      [
        ServerFontsCompanion.insert(
          serverInstanceId: serverInstanceId,
          id: 7,
          family: 'Inter',
          provider: FontProvider.system,
          path: fontKey,
        ),
      ],
      serverInstanceId: serverInstanceId,
    );
  }

  Future<void> seedCachedPageImages(int chapterId) async {
    final bytes = (await storage.readBytes(
      StorageAdapter.chapterPageKey(chapterId, 0),
    ))!;
    final base = MemoryImage(bytes);
    final resized = ResizeImage(base, width: 200);
    final image = await createTestImage();
    addTearDown(image.dispose);
    for (final provider in <ImageProvider<Object>>[base, resized]) {
      final key = await provider.obtainKey(ImageConfiguration.empty);
      PaintingBinding.instance.imageCache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(
          Future.value(ImageInfo(image: image.clone())),
        ),
      );
    }
    await pumpEventQueue();
    expect(PaintingBinding.instance.imageCache.currentSize, 2);
  }

  test(
    'includes storage files in database size and refreshes on deletes',
    () async {
      for (final credential in const <CredentialModel?>[
        null,
        CredentialModel(url: '', apiKey: 'secret'),
        CredentialModel(url: 'http://[::1', apiKey: 'secret'),
      ]) {
        final unauthContainer = buildContainer(
          credential: credential,
          stubRestClient: false,
        );
        final unauthSub = unauthContainer.listen(
          databaseSizeProvider,
          (_, _) {},
        );
        addTearDown(unauthSub.close);
        expect(await unauthContainer.read(databaseSizeProvider.future), 0);
      }

      final container = buildContainer();
      final manager = await initManager(container);
      final sizeSub = container.listen(databaseSizeProvider, (_, _) {});
      addTearDown(sizeSub.close);
      expect(await container.read(databaseSizeProvider.future), 0);

      await seedDownloadedChapter(id: 5, volumeId: 1, seriesId: 1);
      await seedDownloadedChapter(id: 6, volumeId: 1, seriesId: 1);
      await seedDownloadedChapter(id: 7, volumeId: 2, seriesId: 1);
      container.invalidate(databaseSizeProvider);
      expect(await container.read(databaseSizeProvider.future), 12);

      await manager.deleteChapter(5);
      await pumpEventQueue();
      expect(await container.read(databaseSizeProvider.future), 8);

      await manager.deleteVolume(1);
      await pumpEventQueue();
      expect(await container.read(databaseSizeProvider.future), 4);

      await manager.deleteSeries(1);
      await pumpEventQueue();
      expect(await container.read(databaseSizeProvider.future), 0);
    },
  );

  test('evicts cached page and resized images on deletes', () async {
    final container = buildContainer();
    final manager = await initManager(container);
    await seedDownloadedChapter(id: 5, volumeId: 1, seriesId: 1);
    await seedDownloadedChapter(id: 6, volumeId: 1, seriesId: 1);
    await seedDownloadedChapter(id: 7, volumeId: 2, seriesId: 1);

    await seedCachedPageImages(5);
    await manager.deleteChapter(5);
    expect(PaintingBinding.instance.imageCache.currentSize, 0);

    await seedCachedPageImages(6);
    await manager.deleteVolume(1);
    expect(PaintingBinding.instance.imageCache.currentSize, 0);

    await seedCachedPageImages(7);
    await manager.deleteSeries(1);
    expect(PaintingBinding.instance.imageCache.currentSize, 0);
  });

  test('clears downloads, covers, and database storage', () async {
    await seedAllBuckets();
    final container = buildContainer();
    await initManager(container);
    final coversSub = container.listen(clearCoversProvider, (_, _) {});
    final downloadsSub = container.listen(clearDownloadsProvider, (_, _) {});
    final dbSub = container.listen(clearDatabaseProvider, (_, _) {});
    addTearDown(coversSub.close);
    addTearDown(downloadsSub.close);
    addTearDown(dbSub.close);

    await container.read(clearCoversProvider.notifier).clearCovers();
    expect(await storage.exists(StorageAdapter.coverKey(.series, 1)), isFalse);
    expect(await storage.exists(StorageAdapter.chapterPageKey(1, 0)), isTrue);
    expect(await storage.exists(StorageAdapter.serverFontKey(7)), isTrue);

    await storage.writeBytes(
      StorageAdapter.coverKey(.series, 1),
      Uint8List.fromList([4, 5]),
    );
    await container.read(clearDownloadsProvider.notifier).clearDownloads();
    expect(await storage.exists(StorageAdapter.chapterPageKey(1, 0)), isFalse);
    expect(await storage.exists(StorageAdapter.coverKey(.series, 1)), isTrue);
    expect(await storage.exists(StorageAdapter.serverFontKey(7)), isTrue);

    await container.read(clearDatabaseProvider.notifier).clearDatabase();
    expect(await storage.exists(StorageAdapter.coverKey(.series, 1)), isFalse);
    expect(await storage.exists(StorageAdapter.serverFontKey(7)), isFalse);
    expect(await storage.totalSizeBytes(), 0);
  });

  test(
    'clear database only clears the active server rows and storage namespace',
    () async {
      final base = MemoryStorageAdapter();
      await seedServerBuckets(
        serverInstanceId: 1,
        userId: 1,
        base: base,
      );
      await seedServerBuckets(
        serverInstanceId: 2,
        userId: 2,
        base: base,
      );
      await database.storageDao.write(
        RiverpodStorageCompanion.insert(
          key: 'device_setting',
          data: '{"dark":true}',
        ),
      );

      final container = buildContainer(baseStorage: base);
      await initManager(container);
      final coversSub = container.listen(clearCoversProvider, (_, _) {});
      final downloadsSub = container.listen(clearDownloadsProvider, (_, _) {});
      final dbSub = container.listen(clearDatabaseProvider, (_, _) {});
      addTearDown(coversSub.close);
      addTearDown(downloadsSub.close);
      addTearDown(dbSub.close);

      await container.read(clearDatabaseProvider.notifier).clearDatabase();

      expect(await database.select(database.servers).get(), hasLength(2));
      expect(await database.select(database.users).get(), hasLength(2));
      expect(
        await database.storageDao.read('device_setting'),
        isNotNull,
      );

      expect(
        await database
            .select(database.libraries)
            .get()
            .then(
              (rows) => rows.map((r) => r.serverInstanceId),
            ),
        [2],
      );
      expect(
        await database
            .select(database.series)
            .get()
            .then(
              (rows) => rows.map((r) => r.serverInstanceId),
            ),
        [2],
      );
      expect(
        await database
            .select(database.chapters)
            .get()
            .then(
              (rows) => rows.map((r) => r.serverInstanceId),
            ),
        [2],
      );
      expect(
        await database
            .select(database.readingProgress)
            .get()
            .then(
              (rows) => rows.map((r) => r.userId),
            ),
        [2],
      );
      expect(
        await database
            .select(database.userSettings)
            .get()
            .then(
              (rows) => rows.map((r) => r.userId),
            ),
        [2],
      );
      expect(
        await database
            .select(database.highlightSlots)
            .get()
            .then(
              (rows) => rows.map((r) => r.userId),
            ),
        [2],
      );
      expect(
        await database
            .select(database.downloadedPages)
            .get()
            .then(
              (rows) => rows.map((r) => r.serverInstanceId),
            ),
        [2],
      );
      expect(
        await database
            .select(database.serverFonts)
            .get()
            .then(
              (rows) => rows.map((r) => r.serverInstanceId),
            ),
        [2],
      );

      expect(
        await base.exists('servers/1/chapters/1/0'),
        isFalse,
      );
      expect(
        await base.exists('servers/1/covers/series/1'),
        isFalse,
      );
      expect(
        await base.exists('servers/1/fonts/server/7'),
        isFalse,
      );
      expect(await base.exists('servers/2/chapters/1/0'), isTrue);
      expect(await base.exists('servers/2/covers/series/1'), isTrue);
      expect(await base.exists('servers/2/fonts/server/7'), isTrue);
    },
  );

  test('clear downloads only clears the active server downloads', () async {
    final base = MemoryStorageAdapter();
    await seedServerBuckets(serverInstanceId: 1, userId: 1, base: base);
    await seedServerBuckets(serverInstanceId: 2, userId: 2, base: base);

    final container = buildContainer(baseStorage: base);
    await initManager(container);
    final downloadsSub = container.listen(clearDownloadsProvider, (_, _) {});
    addTearDown(downloadsSub.close);

    await container.read(clearDownloadsProvider.notifier).clearDownloads();

    expect(
      await database
          .select(database.downloadedPages)
          .get()
          .then(
            (rows) => rows.map((r) => r.serverInstanceId),
          ),
      [2],
    );
    expect(await base.exists('servers/1/chapters/1/0'), isFalse);
    expect(await base.exists('servers/1/covers/series/1'), isTrue);
    expect(await base.exists('servers/1/fonts/server/7'), isTrue);
    expect(await base.exists('servers/2/chapters/1/0'), isTrue);
    expect(await base.exists('servers/2/covers/series/1'), isTrue);
    expect(await base.exists('servers/2/fonts/server/7'), isTrue);
  });

  test(
    'clear downloads clears queues for all active server accounts',
    () async {
      await seedScope(
        database,
        serverInstanceId: 1,
        userId: 2,
        remoteUserId: 11,
        username: 'bob',
      );
      await seedScope(
        database,
        serverInstanceId: 2,
        userId: 3,
        remoteUserId: 20,
        username: 'carol',
      );
      final base = MemoryStorageAdapter();
      final container = buildContainer(baseStorage: base);
      await initManager(container);
      final queueRepository = await container.read(
        downloadQueueRepositoryProvider.future,
      );
      await queueRepository.writeQueue(1, {1});
      await queueRepository.writeQueue(2, {2});
      await queueRepository.writeQueue(3, {3});
      final downloadsSub = container.listen(
        clearDownloadsProvider,
        (_, _) {},
      );
      addTearDown(downloadsSub.close);

      await container.read(clearDownloadsProvider.notifier).clearDownloads();

      expect(await queueRepository.readQueues(), {
        3: {3},
      });
    },
  );

  test('clear covers only clears the active server covers', () async {
    final base = MemoryStorageAdapter();
    await seedServerBuckets(serverInstanceId: 1, userId: 1, base: base);
    await seedServerBuckets(serverInstanceId: 2, userId: 2, base: base);

    final container = buildContainer(baseStorage: base);
    await initManager(container);
    final coversSub = container.listen(clearCoversProvider, (_, _) {});
    addTearDown(coversSub.close);

    await container.read(clearCoversProvider.notifier).clearCovers();

    expect(
      await database
          .select(database.seriesCovers)
          .get()
          .then(
            (rows) => rows.map((r) => r.serverInstanceId),
          ),
      [2],
    );
    expect(await base.exists('servers/1/covers/series/1'), isFalse);
    expect(await base.exists('servers/1/chapters/1/0'), isTrue);
    expect(await base.exists('servers/1/fonts/server/7'), isTrue);
    expect(await base.exists('servers/2/covers/series/1'), isTrue);
    expect(await base.exists('servers/2/chapters/1/0'), isTrue);
    expect(await base.exists('servers/2/fonts/server/7'), isTrue);
  });

  test(
    'database size reports only the active server storage namespace',
    () async {
      final base = MemoryStorageAdapter();
      final scoped1 = StorageAdapter.scoped(base: base, serverInstanceId: 1);
      final scoped2 = StorageAdapter.scoped(base: base, serverInstanceId: 2);
      await scoped1.writeBytes(
        StorageAdapter.chapterPageKey(1, 0),
        Uint8List.fromList([1, 2, 3]),
      );
      await scoped2.writeBytes(
        StorageAdapter.chapterPageKey(1, 0),
        Uint8List.fromList([4, 5]),
      );

      final container1 = buildContainer(baseStorage: base, serverId: 1);
      final sizeSub1 = container1.listen(databaseSizeProvider, (_, _) {});
      addTearDown(sizeSub1.close);
      expect(await container1.read(databaseSizeProvider.future), 3);

      final container2 = buildContainer(
        baseStorage: base,
        serverId: 2,
        accountId: 2,
      );
      final sizeSub2 = container2.listen(databaseSizeProvider, (_, _) {});
      addTearDown(sizeSub2.close);
      expect(await container2.read(databaseSizeProvider.future), 2);
    },
  );

  test('clear operation error state allows retrying', () async {
    final container = buildContainer();
    await initManager(container);
    final coversSub = container.listen(clearCoversProvider, (_, _) {});
    addTearDown(coversSub.close);

    await container
        .read(clearOperationProvider.notifier)
        .performOperation(
          type: .clearCovers,
          operation: () async => throw StateError('boom'),
        );
    await pumpEventQueue();
    expect(
      await container.read(clearCoversProvider.future),
      ClearOperationStatus.error,
    );

    await container.read(clearCoversProvider.notifier).clearCovers();
    await pumpEventQueue();
    expect(
      await container.read(clearCoversProvider.future),
      ClearOperationStatus.idle,
    );
    expect(
      (await container.read(clearOperationProvider.future)).status,
      ClearOperationStatus.idle,
    );
  });
}
