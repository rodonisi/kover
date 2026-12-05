import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/experimental/persist.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/api/openapi.swagger.dart' show Openapi;
import 'package:kover/database/app_database.dart';
import 'package:kover/models/enums/font_provider.dart';
import 'package:kover/riverpod/managers/download_manager/download_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/connectivity.dart';
import 'package:kover/riverpod/providers/settings/credentials.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/riverpod/repository/storage_repository.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase database;
  late Directory appSupportDir;
  late Directory storageDir;
  late StorageAdapter storage;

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
    appSupportDir = await Directory.systemTemp.createTemp('kover_support_');
    storageDir = Directory(p.join(appSupportDir.path, 'storage'));
    await storageDir.create(recursive: true);
    storage = StorageAdapter(baseDir: storageDir.path);
    mockPathProvider(appSupportDir.path);
  });

  tearDown(() async {
    PaintingBinding.instance.imageCache.clear();
    clearPathProviderMock();
    await database.close();
    if (await appSupportDir.exists()) {
      await appSupportDir.delete(recursive: true);
    }
  });

  ProviderContainer buildContainer({
    CredentialsState credentials = const CredentialsState(
      url: 'https://kavita.example',
      apiKey: 'secret',
    ),
    bool stubRestClient = true,
  }) {
    return ProviderContainer.test(
      overrides: [
        databaseProvider.overrideWithValue(database),
        storageAdapterProvider.overrideWithValue(storage),
        storageProvider.overrideWith(
          (_) => Future.value(Storage<String, String>.inMemory()),
        ),
        credentialsProvider.overrideWithBuild((_, _) => credentials),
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
        .into(database.series)
        .insertOnConflictUpdate(
          SeriesCompanion.insert(
            id: Value(seriesId),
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
            id: Value(volumeId),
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
            id: Value(id),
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
      DownloadedPagesCompanion.insert(chapterId: id, page: 0, path: key),
    );
  }

  Future<void> seedAllBuckets() async {
    await seedDownloadedChapter(id: 1, volumeId: 1, seriesId: 1);
    await database.seriesDao.upsertSeriesCover(
      SeriesCoversCompanion.insert(
        seriesId: const Value(1),
        path: StorageAdapter.coverKey(.series, 1),
        updatedAt: 1,
      ),
    );
    await database.serverFontsDao.upsert([
      ServerFontsCompanion.insert(
        id: const Value(7),
        family: 'Inter',
        provider: FontProvider.system,
        path: StorageAdapter.serverFontKey(7),
      ),
    ]);
    await storage.writeBytes(
      StorageAdapter.coverKey(.series, 1),
      Uint8List.fromList([4, 5]),
    );
    await storage.writeBytes(
      StorageAdapter.serverFontKey(7),
      Uint8List.fromList([6]),
    );
  }

  Future<void> seedCachedPageImages(int chapterId) async {
    final path = (await storage.resolveFilePath(
      StorageAdapter.chapterPageKey(chapterId, 0),
    ))!;
    final base = FileImage(File(path));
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
      for (final creds in const [
        CredentialsState(),
        CredentialsState(apiKey: 'secret'),
        CredentialsState(url: 'http://[::1', apiKey: 'secret'),
      ]) {
        final unauthContainer = buildContainer(
          credentials: creds,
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
      final baseSize = await container.read(databaseSizeProvider.future);

      await seedDownloadedChapter(id: 5, volumeId: 1, seriesId: 1);
      await seedDownloadedChapter(id: 6, volumeId: 1, seriesId: 1);
      await seedDownloadedChapter(id: 7, volumeId: 2, seriesId: 1);
      container.invalidate(databaseSizeProvider);
      expect(await container.read(databaseSizeProvider.future), baseSize! + 12);

      await manager.deleteChapter(5);
      await pumpEventQueue();
      expect(await container.read(databaseSizeProvider.future), baseSize + 8);

      await manager.deleteVolume(1);
      await pumpEventQueue();
      expect(await container.read(databaseSizeProvider.future), baseSize + 4);

      await manager.deleteSeries(1);
      await pumpEventQueue();
      expect(await container.read(databaseSizeProvider.future), baseSize);
    },
  );

  test('evicts cached file and resized images on deletes', () async {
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

  test('includes WAL sidecars in database size', () async {
    final dbPath = p.join(appSupportDir.path, '${AppDatabase.dbName}.sqlite');
    await File(dbPath).writeAsBytes(Uint8List(100));
    await File('$dbPath-wal').writeAsBytes(Uint8List(40));
    await File('$dbPath-shm').writeAsBytes(Uint8List(16));

    final container = buildContainer();
    final sizeSub = container.listen(databaseSizeProvider, (_, _) {});
    addTearDown(sizeSub.close);

    expect(await container.read(databaseSizeProvider.future), 156);
  });

  test('checkpoints and truncates WAL on vacuum', () async {
    final dbFile = File(
      p.join(appSupportDir.path, '${AppDatabase.dbName}.sqlite'),
    );
    final walDb = AppDatabase(
      DatabaseConnection(
        NativeDatabase(
          dbFile,
          setup: (rawDb) => rawDb.execute('pragma journal_mode = WAL;'),
        ),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(walDb.close);

    final payload = 'x' * 8192;
    await walDb.batch((batch) {
      batch.insertAll(walDb.riverpodStorage, [
        for (var i = 0; i < 64; i++)
          RiverpodStorageCompanion.insert(key: 'k_$i', data: payload),
      ]);
    });
    await walDb.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
    final grownDbBytes = await dbFile.length();
    expect(grownDbBytes, greaterThan(256 * 1024));

    await walDb.delete(walDb.riverpodStorage).go();
    await walDb.vacuum();

    expect(await dbFile.length(), lessThan(grownDbBytes ~/ 2));
    expect(await File('${dbFile.path}-wal').length(), 0);
  });
}
