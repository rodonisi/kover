import 'dart:convert';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/generated/l10n/app_localizations.dart';
import 'package:kover/riverpod/providers/settings/general_settings.dart';
import 'package:kover/riverpod/providers/settings/oneoffs.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/widgets/util/downloads_cleared_popup.dart';
import 'package:kover/widgets/util/monitoring_opt_out_popup.dart';
import 'package:kover/widgets/util/navigator_container.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late AppDatabase database;

  setUp(() {
    database = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
  });

  tearDown(() async {
    await database.close();
  });

  Future<ProviderContainer> seedAndBuildContainer({
    required bool optOutShown,
    required bool showCleared,
  }) async {
    await database.storageDao.write(
      RiverpodStorageCompanion.insert(
        key: OneOffs().key,
        data: jsonEncode({
          'monitoringOptOutPopupShown': optOutShown,
          'showDownloadsClearedPopup': showCleared,
        }),
      ),
    );
    return ProviderContainer.test(
      overrides: [databaseProvider.overrideWithValue(database)],
    );
  }

  GoRouter buildShellRouter() {
    final paths = [
      '/',
      '/want-to-read',
      '/libraries',
      '/collections',
      '/reading-lists',
      '/bookmarks',
      '/menu',
    ];
    return GoRouter(
      initialLocation: '/',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, navigationShell) =>
              NavigatorContainer(navigationShell: navigationShell),
          branches: [
            for (final path in paths)
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: path,
                    builder: (_, _) => const Scaffold(body: SizedBox.shrink()),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }

  Widget buildApp(ProviderContainer container, GoRouter router) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    );
  }

  testWidgets('shows startup popups sequentially without duplicates', (
    tester,
  ) async {
    final container = await seedAndBuildContainer(
      optOutShown: false,
      showCleared: true,
    );
    final router = buildShellRouter();
    addTearDown(router.dispose);

    await tester.pumpWidget(buildApp(container, router));
    await tester.pumpAndSettle();
    expect(find.byType(MonitoringOptOutPopup), findsOneWidget);
    expect(find.byType(DownloadsClearedPopup), findsNothing);

    await container
        .read(oneOffsProvider.notifier)
        .setLastAppVersion(version: '0.9.0', buildNumber: '42');
    await tester.pumpAndSettle();
    expect(find.byType(MonitoringOptOutPopup), findsOneWidget);

    await tester.tap(
      find
          .descendant(
            of: find.byType(MonitoringOptOutPopup),
            matching: find.byType(FilledButton),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.byType(MonitoringOptOutPopup), findsNothing);
    expect(find.byType(DownloadsClearedPopup), findsOneWidget);

    await container
        .read(generalSettingsProvider.notifier)
        .setNavbarDestinations([.home, .collections]);
    await tester.pumpAndSettle();
    expect(find.byType(DownloadsClearedPopup), findsOneWidget);

    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.byType(DownloadsClearedPopup), findsNothing);
    expect(
      await container.read(oneOffsProvider.future),
      const OneOffsState(
        monitoringOptOutPopupShown: true,
        showDownloadsClearedPopup: false,
        lastAppVersion: '0.9.0',
        lastBuildNumber: '42',
      ),
    );
  });

  testWidgets('stops popup sequence cleanly when unmounted mid-dialog', (
    tester,
  ) async {
    final container = await seedAndBuildContainer(
      optOutShown: false,
      showCleared: true,
    );
    final router = buildShellRouter();
    addTearDown(router.dispose);

    await tester.pumpWidget(buildApp(container, router));
    await tester.pumpAndSettle();
    expect(find.byType(MonitoringOptOutPopup), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      await container.read(oneOffsProvider.future),
      const OneOffsState(
        monitoringOptOutPopupShown: false,
        showDownloadsClearedPopup: true,
      ),
    );
  });
}
