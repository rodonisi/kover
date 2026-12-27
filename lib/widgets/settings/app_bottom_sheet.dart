import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/riverpod/providers/theme.dart' hide Theme;
import 'package:kover/utils/constants/layout_constants.dart';
import 'package:kover/widgets/util/sliver_bottom_padding.dart';
import 'package:material_ui/material_ui.dart';

/// Shows a modal bottom sheet following the app's shared sheet pattern.
Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final container = ProviderScope.containerOf(context, listen: false);
  final reduceAnimations = container.read(themeProvider.exists)
      ? container.read(
          themeProvider.select(
            (value) =>
                value.value?.reduceAnimations ??
                const ThemeModel().reduceAnimations,
          ),
        )
      : false;
  final animation = reduceAnimations
      ? const AnimationStyle(duration: .zero, reverseDuration: .zero)
      : null;

  return showModalBottomSheet<T>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      maxWidth: LayoutBreakpoints.medium,
    ),
    sheetAnimationStyle: animation,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: builder(context),
    ),
  );
}

/// Scrollable bottom sheet body with a floating app bar.
class AppBottomSheetBody extends StatelessWidget {
  final Widget appBar;
  final Widget child;
  const new({super.key, required this.appBar, required this.child});

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      shrinkWrap: true,
      slivers: [
        appBar,
        const SliverToBoxAdapter(
          child: SizedBox(height: LayoutConstants.mediumPadding),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(
            horizontal: LayoutConstants.mediumPadding,
          ),
          sliver: SliverToBoxAdapter(
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .start,
              children: [
                child,
                const ListBottomPadding(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Floating app bar used inside [AppBottomSheetBody].
class AppBottomSheetAppBar extends StatelessWidget {
  final String title;
  final List<Widget>? actions;
  const new({super.key, required this.title, this.actions});

  @override
  Widget build(BuildContext context) {
    return SliverAppBar(
      primary: false,
      floating: true,
      snap: true,
      automaticallyImplyLeading: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      title: Text(
        title,
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      actions: actions,
    );
  }
}
