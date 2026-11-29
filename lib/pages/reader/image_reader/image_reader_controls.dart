import 'package:material_ui/material_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/generated/l10n/app_localizations.dart';
import 'package:kover/riverpod/providers/breakpoints.dart';
import 'package:kover/riverpod/providers/settings/common_reader_settings.dart';
import 'package:kover/riverpod/providers/settings/image_reader_settings.dart';
import 'package:kover/utils/constants/kover_icons.dart';
import 'package:kover/utils/constants/layout_constants.dart';
import 'package:kover/utils/safe_platform.dart';
import 'package:kover/widgets/settings/boolean_option.dart';
import 'package:kover/widgets/settings/choice_option.dart';
import 'package:kover/widgets/settings/numeric_option.dart';
import 'package:kover/widgets/settings/reader/immersive_mode_option.dart';
import 'package:kover/widgets/settings/reader/navigation_gestures_option.dart';
import 'package:kover/widgets/settings/reader/orientation_option.dart';
import 'package:kover/widgets/settings/reader/progress_bar_option.dart';
import 'package:kover/widgets/settings/reader/read_direction_option.dart';
import 'package:kover/widgets/util/async_value.dart';

class ImageReaderSettingsBottomSheet extends ConsumerWidget {
  final int seriesId;

  const ImageReaderSettingsBottomSheet({super.key, required this.seriesId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final imageSettings = imageReaderSettingsProvider(seriesId: seriesId);
    final commonSettings = commonReaderSettingsProvider(seriesId: seriesId);
    final breakpoint = ref.watch(breakpointsProvider);

    return Async(
      asyncValue: ref.watch(imageSettings),
      data: (settings) {
        return Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.only(
                    left: LayoutConstants.largePadding,
                    right: LayoutConstants.largePadding,
                    bottom: LayoutConstants.largePadding,
                  ),
                  child: Column(
                    mainAxisSize: .min,
                    crossAxisAlignment: .start,
                    spacing: LayoutConstants.largePadding,
                    children: [
                      Text(
                        l.readerSettings,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      ReadDirectionOption(seriesId: seriesId),
                      ChoiceOption<ReaderMode>(
                        title: l.readerMode,
                        options: [
                          ChoiceOptionEntry(
                            value: .horizontal,
                            label: l.horizontal,
                            icon: KoverIcons.horizontalReader,
                          ),
                          ChoiceOptionEntry(
                            value: .vertical,
                            label: l.vertical,
                            icon: KoverIcons.verticalReader,
                          ),
                          if (breakpoint != .compact)
                            ChoiceOptionEntry(
                              value: .spread,
                              label: l.twoPage,
                              icon: KoverIcons.twoPageReader,
                            ),
                        ],
                        value: settings.readerMode,
                        onChanged: (newValue) async {
                          await ref
                              .read(imageSettings.notifier)
                              .setReaderMode(newValue);
                        },
                      ),
                      if (settings.readerMode == .horizontal) ...[
                        ChoiceOption<ImageScaleType>(
                          title: l.fitDirection,
                          icon: switch (settings.scaleType) {
                            .fitWidth => KoverIcons.fitWidth,
                            .fitHeight => KoverIcons.fitHeight,
                            .contain => KoverIcons.fitContain,
                          },
                          options: [
                            ChoiceOptionEntry(
                              value: .contain,
                              label: l.contain,
                              icon: KoverIcons.fitContain,
                            ),
                            ChoiceOptionEntry(
                              value: .fitWidth,
                              label: l.width,
                              icon: KoverIcons.fitWidth,
                            ),
                            ChoiceOptionEntry(
                              value: .fitHeight,
                              label: l.height,
                              icon: KoverIcons.fitHeight,
                            ),
                          ],
                          value: settings.scaleType,
                          onChanged: (newValue) async {
                            if (newValue != settings.scaleType) {
                              await ref
                                  .read(imageSettings.notifier)
                                  .setScaleType(newValue);
                            }
                          },
                        ),
                      ],
                      if (settings.readerMode == .vertical) ...[
                        NumericOption(
                          title: l.margins,
                          icon: KoverIcons.margins,
                          value: settings.verticalReaderPadding,
                          min: ImageReaderSettingsLimits
                              .verticalReaderPaddingMin,
                          max: ImageReaderSettingsLimits
                              .verticalReaderPaddingMax,
                          step: ImageReaderSettingsLimits
                              .verticalReaderPaddingStep,
                          onChanged: (newValue) async => await ref
                              .read(imageSettings.notifier)
                              .setVerticalReaderPadding(newValue),
                        ),
                        NumericOption(
                          title: l.verticalGap,
                          icon: KoverIcons.verticalGap,
                          value: settings.verticalReaderGap,
                          min: ImageReaderSettingsLimits.verticalReaderGapMin,
                          max: ImageReaderSettingsLimits.verticalReaderGapMax,
                          step: ImageReaderSettingsLimits.verticalReaderGapStep,
                          onChanged: (newValue) async => await ref
                              .read(imageSettings.notifier)
                              .setVerticalReaderGap(newValue),
                        ),
                        BooleanOption(
                          title: l.lockHorizontalPan,
                          icon: KoverIcons.horizontalPan,
                          value: settings.lockHorizontalPan,
                          onChanged: (newValue) async => await ref
                              .read(imageSettings.notifier)
                              .setLockHorizontalPan(newValue),
                        ),
                      ],
                      if (settings.readerMode == .spread) ...[
                        NumericOption(
                          title: l.pageGap,
                          icon: KoverIcons.pageGap,
                          value: settings.spreadReaderGap,
                          min: ImageReaderSettingsLimits.spreadReaderGapMin,
                          max: ImageReaderSettingsLimits.spreadReaderGapMax,
                          step: ImageReaderSettingsLimits.spreadReaderGapStep,
                          decimalPlaces: 0,
                          onChanged: (newValue) async => await ref
                              .read(imageSettings.notifier)
                              .setSpreadReaderGap(newValue),
                        ),
                        BooleanOption(
                          title: l.coverPage,
                          description: l.coverPageDescription,
                          icon: KoverIcons.coverPage,
                          value: settings.spreadCoverPage,
                          onChanged: (newValue) async => await ref
                              .read(imageSettings.notifier)
                              .setSpreadCoverPage(newValue),
                        ),
                      ],
                      if (SafePlatform.isMobile) ...[
                        OrientationOption(seriesId: seriesId),
                        ImmersiveModeOption(seriesId: seriesId),
                      ],
                      BooleanOption(
                        title: l.expandToEdges,
                        description: l.expandToEdgesDescription,
                        icon: KoverIcons.safeArea,
                        value: settings.ignoreSafeAreas,
                        onChanged: (newValue) async => await ref
                            .read(imageSettings.notifier)
                            .setIgnoreSafeAreas(newValue),
                      ),
                      ProgressBarOption(seriesId: seriesId),
                      NavigationGesturesOption(seriesId: seriesId),
                    ],
                  ),
                ),
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.only(
                left: LayoutConstants.largePadding,
                right: LayoutConstants.largePadding,
                bottom: LayoutConstants.largePadding,
                top: LayoutConstants.mediumPadding,
              ),
              child: Row(
                spacing: LayoutConstants.mediumPadding,
                crossAxisAlignment: .center,
                mainAxisAlignment: .center,
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () async {
                        await ref.read(imageSettings.notifier).setDefault();
                        await ref.read(commonSettings.notifier).setDefault();
                      },
                      icon: const Icon(KoverIcons.save),
                      label: Text(l.setDefaults),
                    ),
                  ),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () async {
                        await ref.read(imageSettings.notifier).reset();
                        await ref.read(commonSettings.notifier).reset();
                      },
                      icon: const Icon(KoverIcons.reset),
                      label: Text(l.reset),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
