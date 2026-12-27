import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/experimental/persist.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/main.dart';
import 'package:kover/pages/reader/overlay/reader_controls.dart';
import 'package:kover/pages/reader/overlay/reader_overlay.dart';
import 'package:kover/riverpod/managers/download_manager/download_manager.dart';
import 'package:kover/riverpod/managers/download_manager/download_worker.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_worker.dart';
import 'package:kover/riverpod/providers/auth.dart';
import 'package:kover/riverpod/providers/book.dart';
import 'package:kover/riverpod/providers/reader.dart';
import 'package:kover/riverpod/providers/reader/epub_reader.dart';
import 'package:kover/riverpod/providers/reader/reader.dart';
import 'package:kover/riverpod/providers/reader/reader_navigation.dart';
import 'package:kover/riverpod/providers/router.dart';
import 'package:kover/riverpod/providers/series.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/settings/common_reader_settings.dart';
import 'package:kover/riverpod/providers/settings/image_reader_settings.dart';
import 'package:kover/riverpod/providers/settings/oneoffs.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/riverpod/providers/theme.dart';
import 'package:kover/riverpod/repository/database_provider.dart';
import 'package:kover/riverpod/repository/secure_storage.dart';
import 'package:kover/utils/logging.dart';
import 'package:kover/utils/server_url.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('dark mode screenshots', () {
    setUp(() {
      binding.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    });
    tearDown(() {
      binding.platformDispatcher.clearPlatformBrightnessTestValue();
    });

    testWidgets("page screenshots", (WidgetTester tester) async {
      final container = await initializeApp(tester);

      await takePageScreenshot(
        "home",
        route: const HomeRoute().location,
        tester: tester,
        container: container,
        binding: binding,
      );

      await takePageScreenshot(
        "want_to_read",
        route: const WantToReadRoute().location,
        tester: tester,
        container: container,
        binding: binding,
      );

      await takePageScreenshot(
        "menu",
        route: const MenuRoute().location,
        tester: tester,
        container: container,
        binding: binding,
      );

      await takePageScreenshot(
        "settings",
        route: const SettingsRoute().location,
        tester: tester,
        container: container,
        binding: binding,
      );

      await takePageScreenshot(
        'all_series',
        route: const AllSeriesRoute().location,
        tester: tester,
        container: container,
        binding: binding,
      );

      await takePageScreenshot(
        'collections',
        route: const CollectionsRoute().location,
        tester: tester,
        container: container,
        binding: binding,
      );

      await takePageScreenshot(
        'reading_lists',
        route: const ReadingListsRoute().location,
        tester: tester,
        container: container,
        binding: binding,
      );

      await takePageScreenshot(
        'series_details',
        route: const SeriesDetailRoute(seriesId: 10).location,
        tester: tester,
        container: container,
        binding: binding,
      );
    });

    testWidgets('image reader screenshot', (tester) async {
      final targetSeries = 13;
      final targetChapter = 21;
      final targetPage = 0;

      final container = await initializeApp(tester);

      container.listen(seriesProvider(seriesId: targetSeries), (_, _) {});
      container.listen(
        continuePointProvider(seriesId: targetSeries),
        (_, _) {},
      );
      container.listen(
        readerProvider(
          seriesId: targetSeries,
          chapterId: targetChapter,
          readingListId: null,
        ),
        (_, _) {},
      );
      container.listen(
        readerNavigationProvider(
          seriesId: targetSeries,
          chapterId: targetChapter,
          readingListId: null,
        ),
        (_, _) {},
      );
      container.listen(
        commonReaderSettingsProvider(seriesId: targetSeries),
        (_, _) {},
      );
      container.listen(
        imageReaderSettingsProvider(seriesId: targetSeries),
        (_, _) {},
      );
      container.listen(
        imagePageProvider(chapterId: targetChapter, page: targetPage),
        (_, _) {},
      );

      container
          .read(routerProvider)
          .go(
            ReaderRoute(
              seriesId: targetSeries,
              chapterId: targetChapter,
              readingListId: null,
            ).location,
          );

      await tester.pumpAndSettle();

      await container
          .read(
            readerNavigationProvider(
              seriesId: targetSeries,
              chapterId: targetChapter,
              readingListId: null,
            ).notifier,
          )
          .jumpToPage(targetPage);

      await tester.pumpAndSettle();

      await binding.screenshot(tester, 'image_reader');

      final center = tester.getCenter(find.byType(ReaderOverlay));
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      await binding.screenshot(tester, 'image_reader_overlay');

      while (find.byType(ReaderSettingsButton).evaluate().isEmpty) {
        await tester.pump();
      }
      await tester.tap(find.byType(ReaderSettingsButton));
      await tester.pumpAndSettle();
      await binding.screenshot(tester, 'image_reader_settings');
    });
  });

  group('light mode screenshots', () {
    setUp(() {
      binding.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    });
    tearDown(() {
      binding.platformDispatcher.clearPlatformBrightnessTestValue();
    });

    testWidgets('epub reader screenshot', (tester) async {
      final targetSeries = 1;
      final targetChapter = 38;
      final targetPage = 10;

      final container = await initializeApp(tester);
      container.listen(seriesProvider(seriesId: targetSeries), (_, _) {});
      container.listen(
        continuePointProvider(seriesId: targetSeries),
        (_, _) {},
      );
      container.listen(
        readerProvider(
          seriesId: targetSeries,
          chapterId: targetChapter,
          readingListId: null,
        ),
        (_, _) {},
      );
      container.listen(
        readerNavigationProvider(
          seriesId: targetSeries,
          chapterId: targetChapter,
          readingListId: null,
        ),
        (_, _) {},
      );

      final sub = container.listen(
        epubNavigationProvider(
          seriesId: targetSeries,
          chapterId: targetChapter,
          readingListId: null,
        ),
        (_, _) {},
      );

      container
          .read(routerProvider)
          .go(
            ReaderRoute(
              seriesId: targetSeries,
              chapterId: targetChapter,
              readingListId: null,
            ).location,
          );
      await tester.pumpAndSettle();

      var chapterReady = false;
      var targetPageReady = false;
      var spinner = find.byType(CircularProgressIndicator);

      var counter = 0;
      while (!chapterReady || spinner.evaluate().isNotEmpty) {
        if (++counter % 1000 == 0) {
          log.debug('waiting for chapter to be ready');
        }
        await tester.pumpAndSettle();
        final state = sub.read();
        chapterReady = state.value?.ready ?? false;
      }
      await tester.pumpAndSettle();

      if (sub.read().value?.page != targetPage) {
        log.debug('jumping to target page $targetPage');
        await container
            .read(
              epubNavigationProvider(
                seriesId: targetSeries,
                chapterId: targetChapter,
                readingListId: null,
              ).notifier,
            )
            .jumpToPage(targetPage);

        while (!targetPageReady || spinner.evaluate().isNotEmpty) {
          if (++counter % 1000 == 0) {
            log.debug('waiting for target page to be ready');
          }
          await tester.pumpAndSettle();
          final state = sub.read();
          targetPageReady =
              state.value?.page == targetPage && (state.value?.ready ?? false);
        }
        await tester.pumpAndSettle();
      }

      if (sub.read().value?.subpage != 0) {
        log.debug('jumping to subpage 0');
        container
            .read(
              epubNavigationProvider(
                seriesId: targetSeries,
                chapterId: targetChapter,
                readingListId: null,
              ).notifier,
            )
            .updateSubpagePosition(page: targetPage, subpage: 0);
        await tester.pumpAndSettle();
      }

      await binding.screenshot(tester, 'epub_reader');

      final center = tester.getCenter(find.byType(ReaderOverlay));
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      await binding.screenshot(tester, 'epub_reader_overlay');

      await tester.tap(find.byType(ReaderSettingsButton));
      await tester.pumpAndSettle();
      await binding.screenshot(tester, 'epub_reader_settings');
    });
  });

  group('theme modes screenshots', () {
    testWidgets('light mode screenshot', (tester) async {
      await initializeApp(
        tester,
        additionalOverrides: [
          themeProvider.overrideWithBuild(
            (_, _) => const ThemeModel(mode: .light),
          ),
        ],
      );
      await binding.screenshot(tester, 'light_mode');
    });

    testWidgets('outlined theme screenshot', (tester) async {
      await initializeApp(
        tester,
        additionalOverrides: [
          themeProvider.overrideWithBuild(
            (_, _) => const ThemeModel(mode: .dark, outlined: true),
          ),
        ],
      );
      await binding.screenshot(tester, 'outlined_mode');
    });
  });
}

class EpubReaderPage {}

Future<ProviderContainer> initializeApp(
  WidgetTester tester, {
  List<Override> additionalOverrides = const [],
}) async {
  const url = String.fromEnvironment('TEST_URL');
  const apiKey = String.fromEnvironment('TEST_API_KEY');
  if (url.isEmpty || apiKey.isEmpty) {
    throw StateError(
      'TEST_URL and TEST_API_KEY must both be provided via '
      '--dart-define=TEST_URL=... --dart-define=TEST_API_KEY=....',
    );
  }

  final db = AppDatabase(
    DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ),
  );
  final tempDir = Directory.systemTemp.createTempSync('kover_screenshots_');
  final baseStorage = StorageAdapter(baseDir: tempDir.path);
  final secureStorage = Storage<String, String>.inMemory();
  final workerClosers = <Future<void> Function()>[];
  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      secureStorageProvider.overrideWithValue(secureStorage),
      baseStorageAdapterProvider.overrideWithValue(baseStorage),
      syncWorkerProvider.overrideWith((ref) {
        final account = ref.watch(activeAccountProvider);
        final credential = ref.watch(activeCredentialProvider);
        if (account == null ||
            credential == null ||
            credential.apiKey.isEmpty) {
          return Future.error(NoCredentialsException());
        }
        final worker = RootSyncWorker.fromCredentials(
          url: credential.url,
          key: credential.apiKey,
          customHeaders: credential.customHeaders,
          ignoreCertificateValidation: credential.ignoreCertificateValidation,
          serverInstanceId: account.serverInstanceId,
          userId: account.id,
          storageNamespace: StorageAdapter.serverNamespace(
            account.serverInstanceId,
          ),
          database: db,
          baseStorage: baseStorage,
        );
        workerClosers.add(() => closeSyncWorker(worker));
        ref.onDispose(() {
          unawaited(closeSyncWorker(worker));
        });
        return Future<SyncWorker>.value(worker);
      }),
      downloadWorkerProvider.overrideWith((ref) {
        final account = ref.watch(activeAccountProvider);
        final credential = ref.watch(activeCredentialProvider);
        if (account == null ||
            credential == null ||
            credential.apiKey.isEmpty) {
          return Future.error(NoCredentialsException());
        }
        final worker = RootDownloadWorker.fromCredentials(
          url: credential.url,
          key: credential.apiKey,
          customHeaders: credential.customHeaders,
          ignoreCertificateValidation: credential.ignoreCertificateValidation,
          serverInstanceId: account.serverInstanceId,
          userId: account.id,
          storageNamespace: StorageAdapter.serverNamespace(
            account.serverInstanceId,
          ),
          database: db,
          baseStorage: baseStorage,
        );
        workerClosers.add(() => closeDownloadWorker(worker));
        ref.onDispose(() {
          unawaited(closeDownloadWorker(worker));
        });
        return Future<DownloadWorker>.value(worker);
      }),
      oneOffsProvider.overrideWithBuild(
        (_, _) => const OneOffsState(monitoringOptOutPopupShown: true),
      ),
      ...additionalOverrides,
    ],
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await Future.wait(workerClosers.map((close) => close()));
    await db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  await container.read(serverRegistryProvider.future);
  final account = await container
      .read(serverRegistryProvider.notifier)
      .addServer(url: url, apiKey: apiKey);
  final state = container.read(serverRegistryProvider).requireValue;
  final activeAccount = container.read(activeAccountProvider);
  final activeServer = container.read(activeServerProvider);
  if (state.servers.length != 1 ||
      state.accounts.length != 1 ||
      activeAccount?.id != account.id ||
      activeServer?.id != account.serverInstanceId ||
      activeServer?.url != normalizeServerUrl(url)) {
    throw StateError(
      'Test server account was not isolated and selected as expected.',
    );
  }

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const App(),
    ),
  );
  var fetching = true;
  container.listen(syncManagerProvider, (previous, next) {
    if (next is IdleState) {
      fetching = false;
    }
  });

  var count = 0;
  while (fetching) {
    await tester.pump();
    if (++count % 100 == 0) {
      log.debug('waiting for sync to finish');
    }
  }

  if (container.read(loginStatusProvider) != LoginStatus.loggedIn) {
    throw StateError('Test account did not reach logged in state.');
  }
  return container;
}

Future<void> takePageScreenshot(
  String screenshotName, {
  required String route,
  required WidgetTester tester,
  required ProviderContainer container,
  required IntegrationTestWidgetsFlutterBinding binding,
}) async {
  container.read(routerProvider).go(route);
  await tester.pumpAndSettle();
  await binding.screenshot(
    tester,
    screenshotName,
  );
}

extension on IntegrationTestWidgetsFlutterBinding {
  Future<void> screenshot(WidgetTester tester, String screenshotName) async {
    if (Platform.isAndroid) {
      try {
        await convertFlutterSurfaceToImage();
      } catch (_) {}
      await tester.pump();
    }

    await takeScreenshot(screenshotName);
  }
}
