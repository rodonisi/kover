import 'package:material_ui/material_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/generated/l10n/app_localizations.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/credential_model.dart';
import 'package:kover/models/user_model.dart';
import 'package:kover/pages/settings/custom_headers_sheet.dart';
import 'package:kover/riverpod/providers/server_settings.dart';
import 'package:kover/riverpod/providers/user_auth.dart';
import 'package:kover/utils/app_colors.dart';
import 'package:kover/utils/constants/kavita_version.dart';
import 'package:kover/utils/constants/kover_icons.dart';
import 'package:kover/utils/constants/layout_constants.dart';
import 'package:kover/widgets/settings/boolean_option.dart';
import 'package:kover/widgets/settings/bottom_sheet_option.dart';
import 'package:kover/widgets/util/async_value.dart';

class CredentialsSettings extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      margin: .zero,
      child: Padding(
        padding: LayoutConstants.mediumEdgeInsets,
        child: Async(
          asyncValue: ref.watch(userCredentialsProvider),
          data: (credentials) => Async(
            asyncValue: ref.watch(selectedUserProvider),
            data: (selectedUserId) => _CredentialsForm(
              key: ValueKey(selectedUserId),
              credential: selectedUserId == null
                  ? null
                  : credentials.credentials[selectedUserId],
            ),
          ),
        ),
      ),
    );
  }
}

class _CredentialsForm extends HookConsumerWidget {
  final CredentialModel? credential;

  const new({super.key, required this.credential});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final obscureKey = useState(true);
    final urlController = useTextEditingController(text: credential?.url ?? '');
    final apiKeyController = useTextEditingController(
      text: credential?.apiKey ?? '',
    );
    final ignoreCertificateValidation = useState(
      credential?.ignoreCertificateValidation ?? false,
    );
    final customHeaders = useState(
      Map<String, String>.from(credential?.customHeaders ?? const {}),
    );
    final saving = useState(false);
    final authError = useState<Object?>(null);

    Future<void> save() async {
      saving.value = true;
      authError.value = null;
      try {
        final credential = CredentialModel(
          url: urlController.text,
          apiKey: apiKeyController.text,
          customHeaders: customHeaders.value,
          ignoreCertificateValidation: ignoreCertificateValidation.value,
        );
        await ref
            .read(userCredentialsProvider.notifier)
            .authenticate(credential);
      } catch (error) {
        if (context.mounted) authError.value = error;
      } finally {
        if (context.mounted) saving.value = false;
      }
    }

    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .start,
      spacing: LayoutConstants.mediumPadding,
      children: [
        Text(
          l.credentials,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        TextField(
          enabled: !saving.value,
          controller: urlController,
          decoration: InputDecoration(
            labelText: l.baseUrl,
          ),
        ),
        TextField(
          obscureText: obscureKey.value,
          enabled: !saving.value,
          controller: apiKeyController,
          decoration: InputDecoration(
            labelText: l.apiKey,
            suffixIcon: Padding(
              padding: const .symmetric(
                horizontal: LayoutConstants.smallPadding,
              ),
              child: IconButton(
                onPressed: () {
                  obscureKey.value = !obscureKey.value;
                },
                icon: Icon(
                  obscureKey.value ? KoverIcons.visible : KoverIcons.hidden,
                ),
              ),
            ),
          ),
        ),
        BottomSheetOption(
          title: l.manageHeaders,
          leadingIcon: KoverIcons.header,
          bottomSheetBuilder: (context) => CustomHeadersSheet(
            initialHeaders: customHeaders.value,
            onChanged: (headers) {
              customHeaders.value = headers;
            },
          ),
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
          crossAxisAlignment: .center,
          mainAxisAlignment: .spaceBetween,
          children: [
            _User(saving: saving.value, error: authError.value),
            FilledButton.icon(
              onPressed: saving.value ? null : save,
              label: Text(l.save),
              icon: const Icon(KoverIcons.save),
            ),
          ],
        ),
      ],
    );
  }
}

class _User extends ConsumerWidget {
  final bool saving;
  final Object? error;

  const new({required this.saving, required this.error});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    if (saving) return const _LoadingIndicator();

    final error = this.error;
    if (error != null) {
      return switch (error) {
        InvalidCredentialsException() => _StatusRow(
          icon: KoverIcons.error,
          label: l.invalidCredentials,
        ),
        _ when isCertificateValidationError(error) => _StatusRow(
          icon: KoverIcons.invalidCertificate,
          label: l.invalidCertificate,
        ),
        _ => _StatusRow(
          icon: KoverIcons.alert,
          label: l.connectionError,
        ),
      };
    }

    final credential = ref.watch(activeCredentialProvider);
    if (credential == null) return const SizedBox.shrink();

    final user = ref.watch(activeUserProvider);
    return user.when(
      loading: () => const _LoadingIndicator(),
      error: (error, stackTrace) => _StatusRow(
        icon: KoverIcons.alert,
        label: l.connectionError,
      ),
      data: (user) =>
          user == null ? const _LoadingIndicator() : _LoggedInUser(user: user),
    );
  }
}

class _LoadingIndicator extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return const SizedBox.square(
      dimension: LayoutConstants.mediumIcon,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
  }
}

class _StatusRow extends StatelessWidget {
  final IconData icon;
  final String label;

  const new({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.error;
    return Row(
      spacing: LayoutConstants.smallPadding,
      children: [
        Icon(icon, color: color),
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: color),
        ),
      ],
    );
  }
}

class _LoggedInUser extends ConsumerWidget {
  final UserModel user;

  const new({required this.user});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final version = ref
        .watch(serverVersionProvider)
        .whenOrNull(
          data: (version) => version,
        );

    final name = user.username;
    final initials = name.isNotEmpty ? name[0].toUpperCase() : '?';

    return Row(
      spacing: LayoutConstants.smallPadding,
      children: [
        Icon(
          KoverIcons.check,
          color: theme.colorScheme.primary,
          size: LayoutConstants.mediumIcon,
        ),
        CircleAvatar(child: Text(initials)),
        Text(
          name,
          style: Theme.of(
            context,
          ).textTheme.titleMedium,
        ),
        if (version != null) _ServerVersionBadge(version: version),
      ],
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
        borderRadius: BorderRadius.circular(
          LayoutConstants.smallPadding,
        ),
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
            style: theme.textTheme.labelMedium?.copyWith(
              color: foreground,
            ),
          ),
        ],
      ),
    );

    if (!unsupported) {
      return badge;
    }

    return Tooltip(
      message: l.unsupportedKavitaVersion(supportedKavitaVersion),
      child: badge,
    );
  }
}
