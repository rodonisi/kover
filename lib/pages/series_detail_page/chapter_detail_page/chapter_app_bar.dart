import 'package:kover/pages/series_detail_page/series_info_background.dart';
import 'package:kover/riverpod/providers/breakpoints.dart';
import 'package:kover/utils/constants/kover_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/riverpod/managers/download_manager/download_manager.dart';
import 'package:kover/riverpod/providers/chapter.dart';
import 'package:kover/riverpod/providers/download.dart';
import 'package:kover/riverpod/providers/reader.dart';
import 'package:kover/riverpod/providers/router.dart';
import 'package:kover/utils/constants/layout_constants.dart';
import 'package:kover/widgets/cards/cover_image.dart';
import 'package:kover/widgets/context_menu/actions_menu.dart';
import 'package:kover/widgets/details/detail_app_bar.dart';
import 'package:kover/widgets/details/info_widgets.dart';
import 'package:kover/widgets/details/metadata_sections.dart';
import 'package:kover/widgets/util/async_value.dart';

class ChapterAppBar extends ConsumerWidget {
  final int chapterId;

  const ChapterAppBar({
    super.key,
    required this.chapterId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chapter = ref.watch(chapterProvider(chapterId: chapterId));
    final progress = ref.watch(chapterProgressProvider(chapterId: chapterId));
    final downloadProgress =
        ref
            .watch(chapterDownloadProgressProvider(chapterId: chapterId))
            .value ??
        0.0;

    return AsyncSliver(
      asyncValue: chapter,
      data: (data) => DetailAppBar(
        title: data.title,
        progress: progress.value,
        cover: ChapterCoverImage(
          chapterId: data.id,
          usePlaceholder: false,
        ),
        info: _ChapterInfo(chapterId: chapterId),
        background: SeriesInfoBackground(
          entity: .chapter(chapterId: data.id),
        ),
        collapsedContinueButton: _ChapterTitleContinueButton(
          seriesId: data.seriesId,
          chapterId: data.id,
        ),
        expandedContinueButton: _ChapterContinuePointButton(
          seriesId: data.seriesId,
          chapterId: data.id,
        ),
        actions: [
          ActionsMenuButton(
            onMarkRead: () async {
              await ref
                  .read(
                    markChapterReadProvider(
                      chapterId: data.id,
                    ).notifier,
                  )
                  .markRead();
            },
            onMarkUnread: () async {
              await ref
                  .read(
                    markChapterReadProvider(
                      chapterId: data.id,
                    ).notifier,
                  )
                  .markUnread();
            },
            onDownload: downloadProgress < 1.0
                ? () async {
                    await ref
                        .read(downloadManagerProvider.notifier)
                        .enqueue(data.id);
                  }
                : null,
            onRemoveDownload: downloadProgress > 0.0
                ? () async {
                    await ref
                        .read(downloadManagerProvider.notifier)
                        .deleteChapter(data.id);
                  }
                : null,
            child: const Icon(KoverIcons.contextMenu),
          ),
        ],
      ),
    );
  }
}

class _ChapterContinueButtonImage extends ConsumerWidget {
  final int chapterId;
  const _ChapterContinueButtonImage({required this.chapterId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canRead = ref.watch(canReadChapterProvider(chapterId)).value ?? false;

    return ContinueButtonImage(
      enabled: canRead,
      image: ChapterCoverImage(
        chapterId: chapterId,
        usePlaceholder: false,
      ),
    );
  }
}

class _ChapterTitleContinueButton extends ConsumerWidget {
  final int seriesId;
  final int chapterId;

  const _ChapterTitleContinueButton({
    required this.seriesId,
    required this.chapterId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canRead = ref.watch(canReadChapterProvider(chapterId)).value ?? false;

    return TitleContinueButton(
      onTap: canRead
          ? () => ReaderRoute(
              seriesId: seriesId,
              chapterId: chapterId,
              readingListId: null,
            ).push(context)
          : null,
      child: _ChapterContinueButtonImage(chapterId: chapterId),
    );
  }
}

class _ChapterContinuePointButton extends ConsumerWidget {
  final int seriesId;
  final int chapterId;

  const _ChapterContinuePointButton({
    required this.seriesId,
    required this.chapterId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canRead = ref.watch(canReadChapterProvider(chapterId)).value ?? false;
    final progress = ref
        .watch(chapterProgressProvider(chapterId: chapterId))
        .value;

    return ContinuePointButton(
      enabled: canRead,
      cover: _ChapterContinueButtonImage(chapterId: chapterId),
      progress: progress,
      showProgress: false,
      onTap: () => ReaderRoute(
        seriesId: seriesId,
        chapterId: chapterId,
        readingListId: null,
      ).push(context),
    );
  }
}

class _ChapterInfo extends ConsumerWidget {
  final int chapterId;

  const _ChapterInfo({required this.chapterId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chapter = ref.watch(chapterMetadataProvider(chapterId: chapterId));
    final breakpoint = ref.watch(breakpointsProvider);

    return Async(
      asyncValue: chapter,
      data: (data) => Column(
        crossAxisAlignment: .start,
        spacing: LayoutConstants.largePadding,
        children: [
          Wrap(
            spacing: LayoutConstants.mediumPadding,
            runSpacing: LayoutConstants.mediumPadding,
            children: [
              if ((data.wordCount ?? 0) > 0)
                WordCount(wordCount: data.wordCount!),
              Pages(pages: data.pages),
              RemainingHours(
                hours: data.avgHoursToRead ?? 0,
              ),
              if (data.releaseYear != null)
                ReleaseYear(
                  releaseYear: data.releaseYear!,
                ),
            ],
          ),
          Wrap(
            spacing: LayoutConstants.largerPadding,
            runSpacing: LayoutConstants.mediumPadding,
            children: [
              if (data.writers.isNotEmpty) MetadataWriters(metadata: data),
              if (breakpoint > .compact && data.genres.isNotEmpty)
                MetadataGenres(metadata: data),
              if (breakpoint > .compact && data.tags.isNotEmpty)
                MetadataTags(metadata: data),
            ],
          ),
        ],
      ),
    );
  }
}
