import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/generated/l10n/app_localizations.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/server_registry.dart';
import 'package:kover/models/server_registry_exceptions.dart';
import 'package:kover/pages/settings/custom_headers_sheet.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/utils/constants/kover_icons.dart';
import 'package:kover/utils/constants/layout_constants.dart';
import 'package:kover/widgets/settings/app_bottom_sheet.dart';
import 'package:kover/widgets/settings/boolean_option.dart';
import 'package:material_ui/material_ui.dart';

Future<AccountRecord?> showAddAccountSheet(
  BuildContext context, {
  ServerRecord? server,
}) {
  return showAppBottomSheet<AccountRecord>(
    context: context,
    builder: (context) => AccountFormSheet(initialServer: server),
  );
}

Future<AccountRecord?> showEditAccountSheet(
  BuildContext context, {
  required ServerRecord server,
  required AccountRecord account,
}) {
  return showAppBottomSheet<AccountRecord>(
    context: context,
    builder: (context) => AccountFormSheet(
      initialServer: server,
      account: account,
    ),
  );
}

String serverErrorMessage(AppLocalizations l, Object error) {
  return switch (error) {
    FormatException() => l.invalidServerUrl,
    ServerUrlAlreadyExistsException() => l.serverUrlExists,
    ServerNotFoundException() => l.serverNotFound,
    AccountNotFoundException() => l.accountNotFound,
    AccountMismatchException() => l.apiKeyAccountMismatch,
    InvalidCredentialsException() => l.invalidCredentials,
    _ when isCertificateValidationError(error) => l.invalidCertificate,
    _ => l.connectionError,
  };
}

String registryErrorTitle(AppLocalizations l, Object? error) {
  return switch (error) {
    CorruptServerRegistryException() => l.corruptServerRegistryTitle,
    _ => l.serverRegistryErrorTitle,
  };
}

String registryErrorDescription(AppLocalizations l, Object? error) {
  return switch (error) {
    CorruptServerRegistryException() => l.corruptServerRegistryDescription,
    _ => l.serverRegistryErrorDescription,
  };
}

void showServerError(BuildContext context, Object error) {
  if (!context.mounted) return;
  final l = AppLocalizations.of(context);
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(content: Text(serverErrorMessage(l, error))),
  );
}

class _FormError extends StatelessWidget {
  final Object? error;
  const new({required this.error});

  @override
  Widget build(BuildContext context) {
    final error = this.error;
    if (error == null) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    return Row(
      spacing: LayoutConstants.smallPadding,
      children: [
        Icon(
          KoverIcons.error,
          color: Theme.of(context).colorScheme.error,
          size: LayoutConstants.smallIcon,
        ),
        Expanded(
          child: Text(
            serverErrorMessage(l, error),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        ),
      ],
    );
  }
}

class _FormStatus extends StatelessWidget {
  final bool saving;
  final Object? error;
  final AccountRecord? account;
  const new({
    required this.saving,
    required this.error,
    required this.account,
  });

  @override
  Widget build(BuildContext context) {
    if (saving) {
      return const SizedBox.square(
        dimension: LayoutConstants.mediumIcon,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    if (error != null) return _FormError(error: error);
    final account = this.account;
    if (account == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final name = account.username;
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';
    return Row(
      spacing: LayoutConstants.smallPadding,
      children: [
        Icon(
          KoverIcons.check,
          color: theme.colorScheme.primary,
          size: LayoutConstants.mediumIcon,
        ),
        CircleAvatar(child: Text(initial)),
        Flexible(
          child: Text(
            name,
            maxLines: 1,
            overflow: .ellipsis,
            style: theme.textTheme.titleMedium,
          ),
        ),
      ],
    );
  }
}

class _HeadersSetting extends StatelessWidget {
  final Map<String, String> headers;
  final ValueChanged<Map<String, String>> onChanged;
  final bool enabled;
  const new({
    required this.headers,
    required this.onChanged,
    required this.enabled,
  });

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListTile(
      contentPadding: .zero,
      enabled: enabled,
      leading: const Icon(KoverIcons.header),
      title: Text(l.manageHeaders),
      trailing: const Icon(KoverIcons.chevronRight),
      onTap: enabled
          ? () {
              showAppBottomSheet<void>(
                context: context,
                builder: (context) => SizedBox(
                  height: MediaQuery.sizeOf(context).height * 0.8,
                  child: CustomHeadersSheet(
                    initialHeaders: headers,
                    onChanged: onChanged,
                  ),
                ),
              );
            }
          : null,
    );
  }
}

class _ApiKeyField extends StatelessWidget {
  final TextEditingController controller;
  final bool obscure;
  final VoidCallback onToggleObscure;
  final bool enabled;
  final String? hintText;
  const new({
    required this.controller,
    required this.obscure,
    required this.onToggleObscure,
    required this.enabled,
    this.hintText,
  });

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return TextField(
      enabled: enabled,
      controller: controller,
      obscureText: obscure,
      decoration: InputDecoration(
        labelText: l.apiKey,
        hintText: hintText,
        suffixIcon: IconButton(
          tooltip: obscure ? l.showApiKey : l.hideApiKey,
          onPressed: enabled ? onToggleObscure : null,
          icon: Icon(obscure ? KoverIcons.visible : KoverIcons.hidden),
        ),
      ),
    );
  }
}

class _ServerField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final List<ServerRecord> servers;
  final ValueChanged<ServerRecord> onServerSelected;
  final bool enabled;
  const new({
    required this.controller,
    required this.focusNode,
    required this.servers,
    required this.onServerSelected,
    required this.enabled,
  });

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Autocomplete<ServerRecord>(
      textEditingController: controller,
      focusNode: focusNode,
      displayStringForOption: (server) => server.url,
      optionsBuilder: (value) {
        final query = value.text.trim().toLowerCase();
        if (query.isEmpty) return servers;
        return servers.where(
          (server) =>
              server.url.toLowerCase().contains(query) ||
              server.displayName.toLowerCase().contains(query),
        );
      },
      onSelected: onServerSelected,
      fieldViewBuilder:
          (context, textController, fieldFocusNode, onFieldSubmitted) {
            return TextField(
              enabled: enabled,
              controller: textController,
              focusNode: fieldFocusNode,
              keyboardType: TextInputType.url,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(labelText: l.baseUrl),
              onSubmitted: (_) => onFieldSubmitted(),
            );
          },
      optionsViewBuilder: (context, onSelected, options) {
        final entries = options.toList();
        return Align(
          alignment: AlignmentDirectional.topStart,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(LayoutConstants.smallPadding),
            clipBehavior: .antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: 240,
                maxWidth:
                    MediaQuery.sizeOf(context).width -
                    2 * LayoutConstants.mediumPadding,
              ),
              child: ListView.builder(
                padding: .zero,
                shrinkWrap: true,
                itemCount: entries.length,
                itemBuilder: (context, index) {
                  final server = entries[index];
                  return ListTile(
                    dense: true,
                    title: Text(server.displayName),
                    subtitle: Text(server.url),
                    onTap: () => onSelected(server),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

class AccountFormSheet extends HookConsumerWidget {
  final ServerRecord? initialServer;
  final AccountRecord? account;
  const new({super.key, this.initialServer, this.account});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final editing = account != null;
    final registry = editing ? null : ref.watch(serverRegistryProvider).value;
    final server = initialServer;
    final knownServers = (registry?.servers.values.toList() ?? <ServerRecord>[])
      ..sort((a, b) {
        final byName = a.displayName.toLowerCase().compareTo(
          b.displayName.toLowerCase(),
        );
        return byName != 0 ? byName : a.url.compareTo(b.url);
      });

    final urlController = useTextEditingController(text: server?.url ?? '');
    final urlFocusNode = useFocusNode();
    final apiKeyController = useTextEditingController();
    final customHeaders = useState(
      Map<String, String>.from(server?.customHeaders ?? const {}),
    );
    final ignoreCertificateValidation = useState(
      server?.ignoreCertificateValidation ?? false,
    );
    final obscureKey = useState(true);
    final saving = useState(false);
    final error = useState<Object?>(null);

    void onServerSelected(ServerRecord selected) {
      urlController.text = selected.url;
      customHeaders.value = Map<String, String>.from(selected.customHeaders);
      ignoreCertificateValidation.value = selected.ignoreCertificateValidation;
    }

    Future<void> save() async {
      if (saving.value) return;
      saving.value = true;
      error.value = null;
      try {
        final notifier = ref.read(serverRegistryProvider.notifier);
        final AccountRecord result;
        if (editing) {
          result = await notifier.updateAccount(
            accountId: account!.id,
            url: urlController.text,
            apiKey: apiKeyController.text,
            customHeaders: customHeaders.value,
            ignoreCertificateValidation: ignoreCertificateValidation.value,
          );
        } else {
          result = await notifier.addServer(
            url: urlController.text,
            apiKey: apiKeyController.text,
            customHeaders: customHeaders.value,
            ignoreCertificateValidation: ignoreCertificateValidation.value,
          );
        }
        if (context.mounted) Navigator.of(context).pop(result);
      } catch (e) {
        if (context.mounted) error.value = e;
      } finally {
        if (context.mounted) saving.value = false;
      }
    }

    return AppBottomSheetBody(
      appBar: AppBottomSheetAppBar(
        title: editing ? l.editAccount : l.addAccount,
      ),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        spacing: LayoutConstants.mediumPadding,
        children: [
          if (editing)
            TextField(
              enabled: !saving.value,
              controller: urlController,
              keyboardType: TextInputType.url,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(labelText: l.baseUrl),
            )
          else
            _ServerField(
              controller: urlController,
              focusNode: urlFocusNode,
              servers: knownServers,
              onServerSelected: onServerSelected,
              enabled: !saving.value,
            ),
          _ApiKeyField(
            controller: apiKeyController,
            obscure: obscureKey.value,
            onToggleObscure: () => obscureKey.value = !obscureKey.value,
            enabled: !saving.value,
            hintText: editing ? l.apiKeyKeepCurrentHint : null,
          ),
          _HeadersSetting(
            headers: customHeaders.value,
            onChanged: (headers) => customHeaders.value = headers,
            enabled: !saving.value,
          ),
          BooleanOption(
            title: l.ignoreCertificateValidation,
            description: l.ignoreCertificateValidationDescription,
            icon: KoverIcons.ignoreCertificateValidation,
            value: ignoreCertificateValidation.value,
            onChanged: saving.value
                ? null
                : (value) => ignoreCertificateValidation.value = value,
          ),
          Row(
            spacing: LayoutConstants.smallPadding,
            children: [
              Expanded(
                child: _FormStatus(
                  saving: saving.value,
                  error: error.value,
                  account: editing ? account : null,
                ),
              ),
              FilledButton.icon(
                onPressed: saving.value ? null : save,
                icon: const Icon(KoverIcons.save),
                label: Text(l.save),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
