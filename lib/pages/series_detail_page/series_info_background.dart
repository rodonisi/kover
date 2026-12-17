import 'package:flutter_animate/flutter_animate.dart';
import 'package:kover/riverpod/providers/chapter.dart';
import 'package:kover/riverpod/providers/collections.dart';
import 'package:kover/riverpod/providers/library_entity.dart';
import 'package:kover/riverpod/providers/reading_lists.dart';
import 'package:kover/riverpod/providers/series.dart';
import 'package:kover/riverpod/providers/volume.dart';
import 'package:kover/utils/extensions/image_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class SeriesInfoBackground extends ConsumerWidget {
  final LibraryEntity entity;

  const new({
    super.key,
    required this.entity,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final cover = entity.when(
      chapter: (id) => ref.watch(chapterCoverProvider(chapterId: id)),
      volume: (id) => ref.watch(volumeCoverProvider(volumeId: id)),
      series: (id) => ref.watch(seriesCoverProvider(seriesId: id)),
      readingList: (id) =>
          ref.watch(readingListCoverProvider(readingListId: id)),
      collection: (id) => ref.watch(collectionCoverProvider(collectionId: id)),
    );

    final imageProvider = cover.value?.imageProvider();

    if (imageProvider == null) return const SizedBox.shrink();

    return FutureBuilder<ColorScheme>(
      future: ColorScheme.fromImageProvider(
        provider: imageProvider,
        brightness: brightness,
        dynamicSchemeVariant: .tonalSpot,
      ),
      builder: (context, snapshot) {
        final scheme = snapshot.data;

        return Opacity(
          opacity: 0.2,
          child: AnimatedContainer(
            duration: 300.ms,
            decoration: BoxDecoration(
              gradient: scheme == null
                  ? null
                  : LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        scheme.primary,
                        scheme.secondary,
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }
}
