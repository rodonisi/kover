import 'package:kover/pages/series_detail_page/series_info_background.dart';
import 'package:kover/pages/series_detail_page/volume_detail_page/volume_app_bar_provider.dart';
import 'package:kover/riverpod/providers/breakpoints.dart';
import 'package:kover/utils/constants/kover_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/models/volume_model.dart';
import 'package:kover/riverpod/managers/download_manager/download_manager.dart';
import 'package:kover/riverpod/providers/chapter.dart';
import 'package:kover/riverpod/providers/download.dart';
import 'package:kover/riverpod/providers/reader.dart';
import 'package:kover/riverpod/providers/router.dart';
import 'package:kover/riverpod/providers/volume.dart';
import 'package:kover/utils/constants/layout_constants.dart';
import 'package:kover/widgets/cards/cover_image.dart';
import 'package:kover/widgets/context_menu/actions_menu.dart';
import 'package:kover/widgets/details/detail_app_bar.dart';
import 'package:kover/widgets/details/info_widgets.dart';
import 'package:kover/widgets/details/metadata_sections.dart';
import 'package:kover/widgets/util/async_value.dart';

class VolumeAppBar extends ConsumerWidget {
  final int volumeId;

  const VolumeAppBar({
    super.key,
    required this.volumeId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final volume = ref.watch(volumeProvider(volumeId: volumeId));
    final progress = ref.watch(volumeProgressProvider(volumeId: volumeId));
    final downloadProgress =
        ref.watch(volumeDownloadProgressProvider(volumeId: volumeId)).value ??
        0.0;

    return AsyncSliver(
      asyncValue: volume,
      data: (data) => DetailAppBar(
        title: data.name,
        progress: progress.value,
        cover: VolumeCoverImage(
          volumeId: data.id,
          usePlaceholder: false,
        ),
        info: _VolumeInfo(volume: data),
        background: SeriesInfoBackground(
          entity: .volume(volumeId: data.id),
        ),
        collapsedContinueButton: _VolumeTitleContinueButton(
          seriesId: data.seriesId,
          volumeId: data.id,
        ),
        expandedContinueButton: _VolumeContinuePointButton(
          seriesId: data.seriesId,
          volumeId: data.id,
        ),
        actions: [
          ActionsMenuButton(
            onMarkRead: () async {
              await ref
                  .read(
                    markVolumeReadProvider(
                      volumeId: data.id,
                    ).notifier,
                  )
                  .markRead();
            },
            onMarkUnread: () async {
              await ref
                  .read(
                    markVolumeReadProvider(
                      volumeId: data.id,
                    ).notifier,
                  )
                  .markUnread();
            },
            onDownload: downloadProgress < 1.0
                ? () async {
                    await ref
                        .read(downloadManagerProvider.notifier)
                        .enqueueVolume(data.id);
                  }
                : null,
            onRemoveDownload: downloadProgress > 0.0
                ? () async {
                    await ref
                        .read(downloadManagerProvider.notifier)
                        .deleteVolume(data.id);
                  }
                : null,
            child: const Icon(KoverIcons.contextMenu),
          ),
        ],
      ),
    );
  }
}

class _VolumeContinueButtonImage extends ConsumerWidget {
  final int volumeId;
  const _VolumeContinueButtonImage({required this.volumeId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(
      volumeAppBarContinueButtonProvider(volumeId: volumeId),
    );

    return Async(
      asyncValue: state,
      data: (data) => ContinueButtonImage(
        enabled: data.canRead,
        image: ChapterCoverImage(
          chapterId: data.chapter.id,
          usePlaceholder: false,
        ),
      ),
    );
  }
}

class _VolumeTitleContinueButton extends ConsumerWidget {
  final int seriesId;
  final int volumeId;

  const _VolumeTitleContinueButton({
    required this.seriesId,
    required this.volumeId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(
      volumeAppBarContinueButtonProvider(volumeId: volumeId),
    );

    return Async(
      asyncValue: state,
      data: (data) => TitleContinueButton(
        child: _VolumeContinueButtonImage(volumeId: volumeId),
        onTap: () => data.canRead
            ? ReaderRoute(
                seriesId: seriesId,
                chapterId: data.chapter.id,
                readingListId: null,
              ).push(context)
            : null,
      ),
    );
  }
}

class _VolumeContinuePointButton extends ConsumerWidget {
  final int seriesId;
  final int volumeId;

  const _VolumeContinuePointButton({
    required this.seriesId,
    required this.volumeId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(
      volumeAppBarContinueButtonProvider(volumeId: volumeId),
    );

    return Async(
      asyncValue: state,
      data: (data) => ContinuePointButton(
        enabled: data.canRead,
        title: data.chapter.title,
        cover: _VolumeContinueButtonImage(volumeId: volumeId),
        progress: ref
            .watch(chapterProgressProvider(chapterId: data.chapter.id))
            .value,
        onTap: () => ReaderRoute(
          seriesId: seriesId,
          chapterId: data.chapter.id,
          readingListId: null,
        ).push(context),
      ),
    );
  }
}

class _VolumeInfo extends ConsumerWidget {
  final VolumeDetailsModel volume;

  const _VolumeInfo({required this.volume});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final breakpoint = ref.watch(breakpointsProvider);
    final metadata = volume.chapters.isEmpty
        ? null
        : ref.watch(
            chapterMetadataProvider(
              chapterId: volume.chapters.first.id,
            ),
          );

    return Column(
      crossAxisAlignment: .start,
      spacing: LayoutConstants.largePadding,
      children: [
        Wrap(
          spacing: LayoutConstants.mediumPadding,
          runSpacing: LayoutConstants.mediumPadding,
          children: [
            if ((volume.wordCount ?? 0) > 0)
              WordCount(wordCount: volume.wordCount!),
            Pages(pages: volume.pages),
            RemainingHours(
              hours: volume.avgHoursToRead ?? 0,
            ),
            if (metadata?.value?.releaseYear != null)
              ReleaseYear(
                releaseYear: metadata!.value!.releaseYear!,
              ),
          ],
        ),
        if (metadata != null)
          Async(
            asyncValue: metadata,
            data: (metadata) {
              return Wrap(
                spacing: LayoutConstants.largerPadding,
                runSpacing: LayoutConstants.mediumPadding,
                children: [
                  if (metadata.writers.isNotEmpty)
                    MetadataWriters(metadata: metadata),
                  if (breakpoint > .compact && metadata.genres.isNotEmpty)
                    MetadataGenres(metadata: metadata),
                  if (breakpoint > .compact && metadata.tags.isNotEmpty)
                    MetadataTags(metadata: metadata),
                ],
              );
            },
          ),
      ],
    );
  }
}
