import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:kover/models/encoded_bytes.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/epub_anchor_target.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/paginated_epub_annotation.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/paginated_epub_page_content.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/paginated_epub_page_controller.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/paginated_epub_page_settings.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/selection/epub_selection_container.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/selection/epub_selection_registry.dart';
import 'package:kover/utils/constants/layout_constants.dart';
import 'package:material_ui/material_ui.dart';

class SpreadsEpubPageView extends HookWidget {
  final PaginatedEpubPageController controller;
  final PaginatedEpubPageSettings settings;
  final Map<String, EncodedBytes> resources;
  final void Function(EpubAnchorTarget)? onAnchorTap;
  final void Function(PaginatedEpubAnnotation)? onAnnotationTap;
  final EpubSelectionRegistry? selectionRegistry;

  const new({
    super.key,
    required this.controller,
    required this.settings,
    this.resources = const {},
    this.onAnchorTap,
    this.onAnnotationTap,
    this.selectionRegistry,
  });

  @override
  Widget build(BuildContext context) {
    final viewport = controller.contentViewport;
    if (viewport == null) return const SizedBox.shrink();

    final current = controller.currentSubpage ~/ 2;
    final pageController = usePageController(initialPage: current);

    useEffect(() {
      if (!pageController.hasClients) return null;
      if (pageController.page?.round() == current) return null;

      if (settings.reduceAnimations || !controller.animateSubpageChange) {
        pageController.jumpToPage(current);
      } else {
        pageController.animateToPage(
          current,
          duration: LayoutConstants.pageSlideDuration,
          curve: Curves.easeInOut,
        );
      }
      return null;
    }, [current, pageController, settings.reduceAnimations]);

    return EpubSubpagesSelectionContainer(
      child: PageView.builder(
        controller: pageController,
        itemCount: (controller.subpageCount + 1) ~/ 2,
        allowImplicitScrolling: true,
        physics: settings.canScroll && !settings.reduceAnimations
            ? const AlwaysScrollableScrollPhysics(
                parent: ClampingScrollPhysics(),
              )
            : const NeverScrollableScrollPhysics(),
        onPageChanged: (index) => controller.jumpToSubpage(index * 2),
        itemBuilder: (context, index) {
          return SizedBox(
            height: viewport.height,
            child: Row(
              children: [
                Expanded(child: _column(index * 2, viewport)),
                Expanded(child: _column(index * 2 + 1, viewport)),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _column(int index, Size viewport) {
    if (index >= controller.subpageCount) return const SizedBox.shrink();

    return OverflowBox(
      maxHeight: double.infinity,
      alignment: .topCenter,
      child: EpubSubpageSelectionContainer(
        child: PaginatedEpubPageContent(
          html: controller.getSubpage(index),
          settings: settings,
          viewport: viewport,
          cssEngine: controller.cssEngine,
          resources: resources,
          annotations: controller.annotations,
          onAnchorTap: onAnchorTap,
          onAnnotationTap: onAnnotationTap,
          selectionRegistry: selectionRegistry,
          subpageIndex: index,
        ),
      ),
    );
  }
}
