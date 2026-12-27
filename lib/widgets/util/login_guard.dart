import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/generated/l10n/app_localizations.dart';
import 'package:kover/pages/settings/server_dialogs.dart';
import 'package:kover/riverpod/providers/auth.dart';
import 'package:kover/riverpod/providers/router.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/utils/constants/kover_icons.dart';
import 'package:kover/utils/constants/layout_constants.dart';
import 'package:material_ui/material_ui.dart';

void _retry(WidgetRef ref) {
  ref.invalidate(serverRegistryProvider);
  ref.invalidate(activeSessionProvider);
}

Widget _registryErrorBody(
  BuildContext context,
  WidgetRef ref,
  AppLocalizations l,
) {
  final error = ref.read(serverRegistryProvider).error;
  return Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            KoverIcons.server,
            size: LayoutConstants.largerIcon,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(height: LayoutConstants.smallPadding),
          Text(
            registryErrorTitle(l, error),
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: LayoutConstants.smallerPadding),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: LayoutConstants.mediumPadding,
            ),
            child: Text(
              registryErrorDescription(l, error),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: LayoutConstants.smallPadding),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton.icon(
                onPressed: () => _retry(ref),
                icon: const Icon(KoverIcons.retry),
                label: Text(l.retry),
              ),
              const SizedBox(height: LayoutConstants.smallPadding),
              FilledButton.icon(
                onPressed: () => const SettingsRoute().go(context),
                icon: const Icon(KoverIcons.settings),
                label: Text(l.openSettings),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class LoginGuard extends ConsumerWidget {
  final Widget child;

  const new({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final loginStatus = ref.watch(loginStatusProvider);

    Future<void> updateApiKey() async {
      final server = ref.read(activeServerProvider);
      final account = ref.read(activeAccountProvider);
      if (server != null && account != null) {
        await showEditAccountSheet(
          context,
          server: server,
          account: account,
        );
      } else if (server != null) {
        await showAddAccountSheet(context, server: server);
      } else {
        const SettingsRoute().go(context);
      }
    }

    Future<void> editServer() async {
      final server = ref.read(activeServerProvider);
      final account = ref.read(activeAccountProvider);
      if (server != null && account != null) {
        await showEditAccountSheet(context, server: server, account: account);
      } else if (server != null) {
        await showAddAccountSheet(context, server: server);
      } else {
        const SettingsRoute().go(context);
      }
    }

    return switch (loginStatus) {
      .loggedIn => child,
      .loading => const Center(child: CircularProgressIndicator()),
      .noCredentials => Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                KoverIcons.missingUser,
                size: LayoutConstants.largerIcon,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: LayoutConstants.smallPadding),
              Text(
                l.notSignedIn,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: LayoutConstants.smallerPadding),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: LayoutConstants.mediumPadding,
                ),
                child: Text(
                  l.noCredentialsDescription,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: LayoutConstants.smallPadding),
              FilledButton.icon(
                onPressed: () => showAddAccountSheet(context),
                icon: const Icon(KoverIcons.add),
                label: Text(l.addAccount),
              ),
              const SizedBox(height: LayoutConstants.smallPadding),
              TextButton(
                onPressed: () => const SettingsRoute().go(context),
                child: Text(l.openSettings),
              ),
            ],
          ),
        ),
      ),
      .invalidCredentials => Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: .min,
            children: [
              Icon(
                KoverIcons.error,
                size: LayoutConstants.largerIcon,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: LayoutConstants.smallPadding),
              Text(
                l.invalidCredentials,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: .bold,
                ),
                textAlign: .center,
              ),
              const SizedBox(height: LayoutConstants.smallerPadding),
              Padding(
                padding: const .symmetric(
                  horizontal: LayoutConstants.mediumPadding,
                ),
                child: Text(
                  l.invalidCredentialsDescription,
                  textAlign: .center,
                ),
              ),
              const SizedBox(height: LayoutConstants.smallPadding),
              FilledButton.icon(
                onPressed: updateApiKey,
                icon: const Icon(KoverIcons.edit),
                label: Text(l.updateApiKey),
              ),
              const SizedBox(height: LayoutConstants.smallPadding),
              TextButton(
                onPressed: () => const SettingsRoute().go(context),
                child: Text(l.openSettings),
              ),
            ],
          ),
        ),
      ),
      .certificateError => Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                KoverIcons.invalidCertificate,
                size: LayoutConstants.largerIcon,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: LayoutConstants.smallPadding),
              Text(
                l.invalidCertificate,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: LayoutConstants.smallerPadding),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: LayoutConstants.mediumPadding,
                ),
                child: Text(
                  l.invalidCertificateDescription,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: LayoutConstants.smallPadding),
              FilledButton.icon(
                onPressed: editServer,
                icon: const Icon(KoverIcons.edit),
                label: Text(l.editAccount),
              ),
              const SizedBox(height: LayoutConstants.smallPadding),
              TextButton(
                onPressed: () => const SettingsRoute().go(context),
                child: Text(l.openSettings),
              ),
            ],
          ),
        ),
      ),
      .registryError => _registryErrorBody(context, ref, l),
      .error => Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                KoverIcons.alert,
                size: LayoutConstants.largerIcon,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: LayoutConstants.smallPadding),
              Text(
                l.connectionError,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: LayoutConstants.smallerPadding),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: LayoutConstants.mediumPadding,
                ),
                child: Text(
                  l.connectionErrorDescription,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: LayoutConstants.smallPadding),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FilledButton.icon(
                    onPressed: () => _retry(ref),
                    icon: const Icon(KoverIcons.retry),
                    label: Text(l.retry),
                  ),
                  const SizedBox(height: LayoutConstants.smallPadding),
                  FilledButton.icon(
                    onPressed: () => const SettingsRoute().go(context),
                    icon: const Icon(KoverIcons.settings),
                    label: Text(l.openSettings),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    };
  }
}
