import 'dart:async';

import 'package:flutter_quill/flutter_quill.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/generated/l10n/app_localizations.dart';
import 'package:kover/riverpod/providers/local_log.dart';
import 'package:kover/riverpod/providers/package_info.dart';
import 'package:kover/riverpod/providers/router.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/settings/general_settings.dart';
import 'package:kover/riverpod/providers/settings/oneoffs.dart';
import 'package:kover/riverpod/providers/theme.dart';
import 'package:kover/riverpod/repository/sentry_repository.dart';
import 'package:kover/sync/background.dart';
import 'package:kover/utils/extensions/kover_theme_mode.dart';
import 'package:kover/utils/constants/layout_constants.dart';
import 'package:kover/utils/sentry.dart';
import 'package:kover/widgets/util/async_value.dart';
import 'package:kover/widgets/util/breakpoints.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

Future<void> main() async {
  await initializeSentry(
    appRunner: () async {
      SentryWidgetsFlutterBinding.ensureInitialized();
      await initializeBackgroundTask();
      runApp(
        ProviderScope(
          child: SentryWidget(
            child: const App(),
          ),
        ),
      );
    },
  );
}

class App extends ConsumerWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final locale = ref.watch(
      generalSettingsProvider.select(
        (t) => t.whenOrNull(data: (data) => data.locale),
      ),
    );
    final textDirection = ref.watch(
      generalSettingsProvider.select(
        (t) => t.whenOrNull(data: (data) => data.textDirection),
      ),
    );

    return EagerProviders(
      child: BreakpointsWatcher(
        child: Async(
          asyncValue: theme,
          data: (theme) => MaterialApp.router(
            title: 'Kover',
            debugShowCheckedModeBanner: false,
            theme: theme.lightTheme,
            darkTheme: theme.darkTheme,
            themeMode: theme.mode.toThemeMode(),
            routerConfig: ref.watch(routerProvider),
            localizationsDelegates: const [
              ...AppLocalizations.localizationsDelegates,
              ...GlobalMaterialLocalizations.delegates,
              FlutterQuillLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: locale,
            builder: (context, child) {
              final content = textDirection != null
                  ? Directionality(
                      textDirection: textDirection,
                      child: child!,
                    )
                  : child!;

              // TODO: Remove once dependencies are updated to the standalone UI packages.
              // Known incompatibilities: context_menu does not apply theme.
              // ignore: deprecated_member_use
              return MaterialUiCompatibilityBridge(child: content);
            },
          ),
          loading: () => const AppLoading(),
        ),
      ),
    );
  }
}

class AppLoading extends StatelessWidget {
  const new({
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final theme = const ThemeModel();

    return MaterialApp(
      title: 'Kover',
      debugShowCheckedModeBanner: false,
      theme: theme.lightTheme,
      darkTheme: theme.darkTheme,
      localizationsDelegates: const [
        ...AppLocalizations.localizationsDelegates,
        ...GlobalMaterialLocalizations.delegates,
        FlutterQuillLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: .min,
            mainAxisAlignment: .center,
            spacing: LayoutConstants.mediumPadding,
            children: [
              const CircularProgressIndicator(),
              Builder(
                builder: (context) {
                  final l = AppLocalizations.of(context);
                  return Text(l.startupLoadingMessage);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class EagerProviders extends ConsumerWidget {
  final Widget child;

  const EagerProviders({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(sentryRepositoryProvider);
    ref.watch(localLogProvider);
    ref.watch(serverRegistryProvider);
    ref.listen(packageInfoProvider, (_, next) {
      next.whenData((data) {
        ref
            .read(oneOffsProvider.notifier)
            .setLastAppVersion(
              version: data.version,
              buildNumber: data.buildNumber,
            );
      });
    });

    return child;
  }
}
