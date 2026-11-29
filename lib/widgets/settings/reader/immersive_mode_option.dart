import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kover/generated/l10n/app_localizations.dart';
import 'package:kover/riverpod/providers/settings/common_reader_settings.dart';
import 'package:kover/utils/constants/kover_icons.dart';
import 'package:kover/widgets/settings/boolean_option.dart';
import 'package:kover/widgets/util/async_value.dart';

class ImmersiveModeOption extends ConsumerWidget {
  final int seriesId;
  const ImmersiveModeOption({super.key, required this.seriesId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final provider = commonReaderSettingsProvider(seriesId: seriesId);

    return Async(
      asyncValue: ref.watch(provider),
      data: (settings) {
        return BooleanOption(
          icon: KoverIcons.immersiveMode,
          title: l.immersiveMode,
          value: settings.immersiveModeEnabled,
          onChanged: (value) async {
            await ref.read(provider.notifier).setImmersiveModeEnabled(value);
          },
        );
      },
    );
  }
}
