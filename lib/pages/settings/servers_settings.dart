import 'dart:async';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/generated/l10n/app_localizations.dart';
import 'package:kover/models/removal_cleanup_warning.dart';
import 'package:kover/models/server_registry.dart';
import 'package:kover/pages/settings/server_dialogs.dart';
import 'package:kover/riverpod/providers/auth.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/server_settings.dart';
import 'package:kover/utils/app_colors.dart';
import 'package:kover/utils/constants/kavita_version.dart';
import 'package:kover/utils/constants/kover_icons.dart';
import 'package:kover/utils/constants/layout_constants.dart';
import 'package:kover/widgets/util/async_value.dart';
import 'package:material_ui/material_ui.dart';

Future<bool> _confirmDestructiveAction(
  BuildContext context, {
  required String title,
  required String content,
  required String actionLabel,
}) async {
  final l = AppLocalizations.of(context);
  final theme = Theme.of(context);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(content),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l.cancel),
        ),
        FilledButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: theme.colorScheme.error,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          icon: const Icon(KoverIcons.trash),
          label: Text(actionLabel),
        ),
      ],
    ),
  );
  return confirmed == true;
}

enum _AccountAction { edit, remove }

typedef _CleanupRetry = Future<List<RemovalCleanupWarning>> Function(
  List<RemovalCleanupWarning> warnings,
);

void _showCleanupWarnings({
  required AppLocalizations l,
  required ScaffoldMessengerState? messenger,
  required ServerRegistry notifier,
  required List<RemovalCleanupWarning> warnings,
}) {
  if (warnings.isEmpty) return;
  _showCleanupWarningSnackBar(
    l: l,
    messenger: messenger,
    warnings: warnings,
    retry: (current) => notifier.retryCleanup(current),
  );
}

void _showCleanupWarningSnackBar({
  required AppLocalizations l,
  required ScaffoldMessengerState? messenger,
  required List<RemovalCleanupWarning> warnings,
  required _CleanupRetry retry,
}) {
  final message = warnings
      .map(
        (warning) => switch (warning.target) {
          .downloadQueues => l.removalQueueCleanupFailed,
          .serverStorage => l.removalStorageCleanupFailed,
        },
      )
      .toSet()
      .join(' ');
  messenger?.showSnackBar(
    SnackBar(
      content: Text(message),
      action: SnackBarAction(
        label: l.retry,
        onPressed: () => unawaited(
          _retryCleanup(
            l: l,
            messenger: messenger,
            warnings: warnings,
            retry: retry,
          ),
        ),
      ),
    ),
  );
}

Future<void> _retryCleanup({
  required AppLocalizations l,
  required ScaffoldMessengerState? messenger,
  required List<RemovalCleanupWarning> warnings,
  required _CleanupRetry retry,
}) async {
  try {
    final remaining = await retry(warnings);
    if (remaining.isEmpty) {
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        SnackBar(content: Text(l.removalCleanupRetrySucceeded)),
      );
    } else {
      _showCleanupWarningSnackBar(
        l: l,
        messenger: messenger,
        warnings: remaining,
        retry: retry,
      );
    }
  } catch (error) {
    messenger?.showSnackBar(
      SnackBar(content: Text(serverErrorMessage(l, error))),
    );
  }
}

String _schemelessServerUrl(String url) {
  return url.replaceFirst(RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://'), '');
}

class ServersSettings extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    return Card(
      margin: .zero,
      child: Padding(
        padding: LayoutConstants.mediumEdgeInsets,
        child: Async(
          asyncValue: ref.watch(serverRegistryProvider),
          error: (error, stackTrace) => Column(
            mainAxisSize: .min,
            crossAxisAlignment: .start,
            spacing: LayoutConstants.mediumPadding,
            children: [
              Row(
                spacing: LayoutConstants.smallPadding,
                children: [
                  Icon(
                    KoverIcons.error,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  Expanded(
                    child: Text(
                      registryErrorTitle(l, error),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              Text(registryErrorDescription(l, error)),
              FilledButton.icon(
                onPressed: () {
                  ref.invalidate(serverRegistryProvider);
                  ref.invalidate(activeSessionProvider);
                },
                icon: const Icon(KoverIcons.retry),
                label: Text(l.retry),
              ),
            ],
          ),
          data: (registry) {
            final accounts = registry.accounts.values.toList()
              ..sort((a, b) {
                final byName = a.username.toLowerCase().compareTo(
                  b.username.toLowerCase(),
                );
                return byName != 0 ? byName : a.id.compareTo(b.id);
              });
            final selectedAccount = registry.accountById(
              registry.selectedAccountId,
            );
            return Column(
              mainAxisSize: .min,
              crossAxisAlignment: .start,
              spacing: LayoutConstants.mediumPadding,
              children: [
                Row(
                  mainAxisAlignment: .spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        l.users,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: () => showAddAccountSheet(context),
                      icon: const Icon(KoverIcons.add),
                      label: Text(l.addAccount),
                    ),
                  ],
                ),
                if (accounts.isEmpty)
                  Text(l.noUsers)
                else
                  Column(
                    mainAxisSize: .min,
                    spacing: LayoutConstants.smallPadding,
                    children: [
                      for (final account in accounts)
                        if (registry.servers[account.serverInstanceId]
                            case final server?)
                          _AccountRow(
                            key: ValueKey(account.id),
                            server: server,
                            account: account,
                            active: account.id == selectedAccount?.id,
                          ),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _AccountRow extends HookConsumerWidget {
  final ServerRecord server;
  final AccountRecord account;
  final bool active;

  const new({
    super.key,
    required this.server,
    required this.account,
    required this.active,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final busy = useState(false);
    final switching = useState(false);
    final disabled = busy.value || switching.value;
    final initial = account.username.isNotEmpty
        ? account.username[0].toUpperCase()
        : '?';
    final version = active
        ? ref
              .watch(serverVersionProvider)
              .whenOrNull(data: (version) => version)
        : null;

    Future<void> runAction(Future<void> Function() action) async {
      if (busy.value) return;
      busy.value = true;
      try {
        await action();
      } catch (error) {
        if (context.mounted) showServerError(context, error);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Future<void> select() async {
      if (active || disabled) return;
      switching.value = true;
      try {
        await ref
            .read(serverRegistryProvider.notifier)
            .selectAccount(account.id);
      } catch (error) {
        if (context.mounted) showServerError(context, error);
      } finally {
        if (context.mounted) switching.value = false;
      }
    }

    Future<void> remove() async {
      final messenger = ScaffoldMessenger.maybeOf(context);
      final notifier = ref.read(serverRegistryProvider.notifier);
      final registry = ref.read(serverRegistryProvider).value;
      final isLastAccount =
          (registry?.accountsForServer(server.id).length ?? 1) <= 1;
      final confirmed = await _confirmDestructiveAction(
        context,
        title: l.removeAccountDialogTitle,
        content: isLastAccount
            ? l.removeLastAccountDialogContent
            : l.removeAccountDialogContent,
        actionLabel: l.removeAccount,
      );
      if (!confirmed) return;
      await runAction(() async {
        final warnings = await notifier.removeAccount(account.id);
        _showCleanupWarnings(
          l: l,
          messenger: messenger,
          notifier: notifier,
          warnings: warnings,
        );
      });
    }

    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(LayoutConstants.smallPadding),
      clipBehavior: .antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: LayoutConstants.mediumPadding,
          vertical: LayoutConstants.smallerPadding,
        ),
        enabled: !disabled,
        onTap: active || disabled ? null : select,
        leading: CircleAvatar(child: Text(initial)),
        title: Row(
          spacing: LayoutConstants.smallerPadding,
          children: [
            Flexible(
              child: Text(
                account.username,
                maxLines: 1,
                overflow: .ellipsis,
              ),
            ),
            if (active) ...[
              Icon(
                KoverIcons.check,
                size: LayoutConstants.smallIcon,
                color: theme.colorScheme.primary,
              ),
              Text(
                l.active,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: .start,
          children: [
            Text(
              _schemelessServerUrl(server.url),
              maxLines: 1,
              overflow: .ellipsis,
            ),
            if (version != null)
              Padding(
                padding: const .only(top: LayoutConstants.smallerPadding),
                child: _ServerVersionBadge(version: version),
              ),
          ],
        ),
        trailing: Row(
          mainAxisSize: .min,
          children: [
            if (!active)
              TextButton.icon(
                onPressed: disabled ? null : select,
                icon: switching.value
                    ? const SizedBox.square(
                        dimension: LayoutConstants.smallIcon,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(
                        KoverIcons.switchAccount,
                        size: LayoutConstants.smallIcon,
                      ),
                label: Text(l.switchAccount),
              ),
            PopupMenuButton<_AccountAction>(
              tooltip: l.accountActions,
              enabled: !disabled,
              icon: const Icon(KoverIcons.contextMenu),
              onSelected: (action) => switch (action) {
                .edit => showEditAccountSheet(
                  context,
                  server: server,
                  account: account,
                ),
                .remove => remove(),
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: .edit,
                  child: Row(
                    spacing: LayoutConstants.smallPadding,
                    children: [
                      const Icon(KoverIcons.edit),
                      Text(l.editAccount),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: .remove,
                  child: Row(
                    spacing: LayoutConstants.smallPadding,
                    children: [
                      Icon(KoverIcons.trash, color: theme.colorScheme.error),
                      Text(l.removeAccount),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ServerVersionBadge extends StatelessWidget {
  final String version;

  const new({required this.version});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final unsupported = !isSupportedKavitaVersion(version);

    final background = unsupported
        ? theme.extension<AppColors>()?.warningContainer
        : theme.colorScheme.primaryContainer;
    final foreground = unsupported
        ? theme.extension<AppColors>()?.onWarningContainer
        : theme.colorScheme.onPrimaryContainer;

    final badge = Container(
      padding: const .symmetric(
        horizontal: LayoutConstants.smallPadding,
        vertical: LayoutConstants.smallerPadding,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(LayoutConstants.smallPadding),
      ),
      child: Row(
        mainAxisSize: .min,
        spacing: LayoutConstants.smallerPadding,
        children: [
          if (unsupported)
            Icon(
              KoverIcons.warning,
              size: LayoutConstants.smallIcon,
              color: foreground,
            ),
          Text(
            'v$version',
            style: theme.textTheme.labelMedium?.copyWith(color: foreground),
          ),
        ],
      ),
    );

    if (!unsupported) return badge;

    return Tooltip(
      message: l.unsupportedKavitaVersion(supportedKavitaVersion),
      child: badge,
    );
  }
}
