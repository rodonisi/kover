import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/mapping/enums/read_direction.dart';
import 'package:kover/pages/reader/image_reader/horizontal_spreads_reader_provider.dart';
import 'package:kover/pages/reader/overlay/reader_overlay.dart';
import 'package:kover/riverpod/providers/book.dart';
import 'package:kover/riverpod/providers/reader/image_spreads_reader.dart';
import 'package:kover/utils/extensions/image_model.dart';
import 'package:kover/utils/extensions/iterable.dart';
import 'package:kover/utils/constants/layout_constants.dart';
import 'package:kover/widgets/util/async_value.dart';
import 'package:material_ui/material_ui.dart';

class HorizontalSpreadsReader extends HookConsumerWidget {
  final int seriesId;
  final int chapterId;
  final int? readingListId;

  const HorizontalSpreadsReader({
    super.key,
    required this.seriesId,
    required this.chapterId,
    required this.readingListId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final navProvider = imageSpreadsReaderNavigationProvider(
      seriesId: seriesId,
      chapterId: chapterId,
      readingListId: readingListId,
    );

    return ReaderOverlay(
      chapterId: chapterId,
      seriesId: seriesId,
      readingListId: readingListId,
      onNextPage: () {
        ref.read(navProvider.notifier).nextPage();
      },
      onPreviousPage: () {
        ref.read(navProvider.notifier).previousPage();
      },
      onJumpToPage: (page) {
        ref.read(navProvider.notifier).jumpToPage(page);
      },
      isLastPage: (page) =>
          ref
              .read(
                spreadsProvider(
                  seriesId: seriesId,
                  chapterId: chapterId,
                  readingListId: readingListId,
                ),
              )
              .value
              ?.spreads
              .last
              .contains(page) ??
          false,
      child: _SpreadsContent(
        seriesId: seriesId,
        chapterId: chapterId,
        readingListId: readingListId,
      ),
    );
  }
}

class _SpreadsContent extends ConsumerWidget {
  final int seriesId;
  final int chapterId;
  final int? readingListId;
  const new({
    required this.seriesId,
    required this.chapterId,
    required this.readingListId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(
      horizontalSpreadsReaderProvider(
        seriesId: seriesId,
        chapterId: chapterId,
        readingListId: readingListId,
      ),
    );

    return Async(
      asyncValue: model,
      data: (data) {
        return LayoutBuilder(
          builder: (context, constraints) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!context.mounted) return;

              ref
                  .read(
                    spreadsProvider(
                      seriesId: seriesId,
                      chapterId: chapterId,
                      readingListId: readingListId,
                    ).notifier,
                  )
                  .checkLandscapePages(
                    viewport: constraints.biggest,
                    devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
                    refreshRate: View.of(context).display.refreshRate,
                  );
            });

            if (!data.navState.ready) {
              return const Center(
                child: CircularProgressIndicator(),
              );
            }

            final content = _ImageSpreadsReaderContent(
              seriesId: seriesId,
              chapterId: chapterId,
              readingListId: readingListId,
              initialSpread: data.navState.currentSpread,
            );

            if (data.ignoreSafeAreas) {
              return content;
            }

            return SafeArea(
              child: content,
            );
          },
        );
      },
    );
  }
}

class _ImageSpreadsReaderContent extends HookConsumerWidget {
  final int seriesId;
  final int chapterId;
  final int? readingListId;
  final int initialSpread;

  const new({
    required this.seriesId,
    required this.chapterId,
    required this.readingListId,
    required this.initialSpread,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = usePageController(initialPage: initialSpread);
    final ready = useState(false);
    final navProvider = imageSpreadsReaderNavigationProvider(
      seriesId: seriesId,
      chapterId: chapterId,
      readingListId: readingListId,
    );

    final model = ref.watch(
      horizontalSpreadsReaderContentProvider(
        seriesId: seriesId,
        chapterId: chapterId,
        readingListId: readingListId,
      ),
    );

    ref.listen(navProvider, (prev, next) {
      next.whenData((next) {
        ready.value = next.ready;

        if (controller.hasClients &&
            controller.page?.round() != next.currentSpread) {
          final isSequential =
              prev != null &&
              prev.hasValue &&
              (next.currentSpread - prev.value!.currentSpread).abs() == 1;

          isSequential && !(model.value?.reduceAnimations ?? false)
              ? controller.animateToPage(
                  next.currentSpread,
                  duration: LayoutConstants.pageSlideDuration,
                  curve: Curves.easeInOut,
                )
              : controller.jumpToPage(next.currentSpread);
        }
      });
    });

    return Async(
      asyncValue: model,
      data: (data) {
        final scrollPhysics =
            data.commonSettings.navigationGersturesEnabled &&
                !data.reduceAnimations
            ? null
            : const NeverScrollableScrollPhysics();
        return Directionality(
          textDirection: data.commonSettings.readDirection.toTextDirection(),
          child: PageView.builder(
            controller: controller,
            allowImplicitScrolling: true,
            scrollDirection: .horizontal,
            itemCount: data.spreads.spreads.length,
            pageSnapping: true,
            physics: scrollPhysics,
            onPageChanged: (spreadIndex) {
              ref.read(navProvider.notifier).jumpToSpread(spreadIndex);
            },
            itemBuilder: (context, spreadIndex) {
              final spread = data.spreads.spreads[spreadIndex];

              return Row(
                textDirection: data.commonSettings.readDirection == .rightToLeft
                    ? .rtl
                    : .ltr,
                children: spread
                    .map<Widget>((page) {
                      Alignment alignment;

                      if (spread.length == 1) {
                        alignment = .center;
                      } else if (data.commonSettings.readDirection ==
                          .rightToLeft) {
                        alignment = page == spread.first
                            ? .centerLeft
                            : .centerRight;
                      } else {
                        alignment = page == spread.first
                            ? .centerRight
                            : .centerLeft;
                      }

                      final width =
                          (MediaQuery.of(context).size.width *
                                  MediaQuery.of(context).devicePixelRatio)
                              .toInt();

                      final imageCacheWidth = spread.length == 1
                          ? width
                          : width ~/ 2;

                      return Expanded(
                        child: _RenderPage(
                          chapterId: chapterId,
                          seriesId: seriesId,
                          readingListId: readingListId,
                          page: page,
                          alignment: alignment,
                          imageCacheWidth: imageCacheWidth,
                        ),
                      );
                    })
                    .interleave(
                      SizedBox.square(
                        dimension: data.settings.spreadReaderGap,
                      ),
                    )
                    .toList(),
              );
            },
          ),
        );
      },
    );
  }
}

class _RenderPage extends ConsumerWidget {
  final int seriesId;
  final int chapterId;
  final int? readingListId;
  final int page;
  final Alignment alignment;
  final int? imageCacheWidth;

  const _RenderPage({
    required this.seriesId,
    required this.chapterId,
    required this.readingListId,
    required this.page,
    this.imageCacheWidth,
    this.alignment = .center,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Async(
      asyncValue: ref.watch(
        imagePageProvider(
          chapterId: chapterId,
          page: page,
        ),
      ),
      data: (data) {
        return _OrientationDetector(
          alignment: alignment,
          image: Image(
            image: data.imageProvider(cacheWidth: imageCacheWidth),
            fit: .contain,
            alignment: alignment,
          ),
          onRendered: (size) async {
            await ref
                .read(
                  spreadsProvider(
                    seriesId: seriesId,
                    chapterId: chapterId,
                    readingListId: readingListId,
                  ).notifier,
                )
                .markRendered(page);
            if (size.width > size.height) {
              await ref
                  .read(
                    spreadsProvider(
                      seriesId: seriesId,
                      chapterId: chapterId,
                      readingListId: readingListId,
                    ).notifier,
                  )
                  .markLandscape(page);
            }
          },
        );
      },
    );
  }
}

class _OrientationDetector extends HookWidget {
  final Image image;
  final void Function(Size size) onRendered;
  final Alignment alignment;

  const _OrientationDetector({
    required this.image,
    required this.onRendered,
    this.alignment = Alignment.center,
  });

  @override
  Widget build(BuildContext context) {
    useEffect(() {
      final stream = image.image.resolve(const ImageConfiguration());
      final listener = ImageStreamListener((ImageInfo info, bool sync) {
        onRendered(
          Size(
            info.image.width.toDouble(),
            info.image.height.toDouble(),
          ),
        );
      });

      stream.addListener(listener);

      return () => stream.removeListener(listener);
    }, [image]);

    return image;
  }
}
