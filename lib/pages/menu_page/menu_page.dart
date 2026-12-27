import 'package:kover/pages/menu_page/sliver_hidden_destinations.dart';
import 'package:kover/utils/constants/kover_icons.dart';
import 'package:kover/widgets/util/sliver_adaptive_padding.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/generated/l10n/app_localizations.dart';
import 'package:kover/pages/menu_page/app_list_tile.dart';
import 'package:kover/pages/menu_page/sliver_libraries.dart';
import 'package:kover/pages/menu_page/sliver_section.dart';
import 'package:kover/riverpod/managers/download_manager/download_manager.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/providers/auth.dart';
import 'package:kover/riverpod/providers/router.dart';
import 'package:kover/utils/constants/layout_constants.dart';
import 'package:kover/widgets/actions_app_bar/actions_app_bar.dart';
import 'package:kover/widgets/util/sliver_bottom_padding.dart';

class MenuPage extends ConsumerWidget {
  const MenuPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(syncManagerProvider.notifier).syncLibraries();
    });

    final loggedIn = ref.watch(
      activeSessionProvider.select((state) => state.hasValue),
    );

    final isDownloading = ref.watch(
      downloadManagerProvider.select(
        (state) => state.value?.downloadQueue.isNotEmpty ?? false,
      ),
    );

    return Scaffold(
      extendBody: true,
      extendBodyBehindAppBar: true,
      body: SafeArea(
        child: CustomScrollView(
          clipBehavior: .none,
          slivers: [
            if (loggedIn) const ActionsAppBar(),
            SliverAdaptivePadding(
              sliver: SliverMainAxisGroup(
                slivers: [
                  if (loggedIn) ...[
                    const SliverHiddenDestinations(),
                    SliverSection(title: l.libraries),
                    const SliverLibraries(),
                  ],
                  SliverSection(title: l.more),
                  SliverToBoxAdapter(
                    child: Column(
                      spacing: LayoutConstants.listSpacing,
                      children: [
                        AppListTile(
                          title: l.downloadQueue,
                          icon: isDownloading
                              ? const Icon(KoverIcons.downloading)
                                    .animate(
                                      onPlay: (controller) =>
                                          controller.repeat(),
                                    )
                                    .rotate(duration: 1500.ms)
                              : const Icon(KoverIcons.download),
                          onTap: () => const DownloadQueueRoute().push(context),
                        ),
                        AppListTile(
                          title: l.settings,
                          icon: const Icon(KoverIcons.settings),
                          onTap: () => const SettingsRoute().push(context),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SliverBottomPadding(),
          ],
        ),
      ),
    );
  }
}
