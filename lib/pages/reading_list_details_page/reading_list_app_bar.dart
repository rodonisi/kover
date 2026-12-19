import 'package:kover/pages/reading_list_details_page/reading_list_app_bar_provider.dart';
import 'package:kover/pages/series_detail_page/series_info_background.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/generated/l10n/app_localizations.dart';
import 'package:kover/riverpod/providers/reader.dart';
import 'package:kover/riverpod/providers/reading_lists.dart';
import 'package:kover/riverpod/providers/router.dart';
import 'package:kover/widgets/cards/cover_image.dart';
import 'package:kover/widgets/details/detail_app_bar.dart';
import 'package:kover/widgets/util/async_value.dart';

class ReadingListAppBar extends HookConsumerWidget {
  final int readingListId;
  final PreferredSizeWidget? bottom;

  const ReadingListAppBar({
    super.key,
    required this.readingListId,
    this.bottom,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final readingList = ref.watch(
      readingListProvider(readingListId: readingListId),
    );
    final chapterCount = ref.watch(
      readingListChaptersProvider(readingListId: readingListId).select(
        (value) => value.whenData((chapters) => chapters.length),
      ),
    );
    final progress = ref.watch(
      readingListProgressProvider(readingListId: readingListId),
    );

    return AsyncSliver(
      asyncValue: readingList,
      data: (readingList) {
        return DetailAppBar(
          title: readingList.title,
          background: SeriesInfoBackground(
            entity: .readingList(readingListId: readingList.id),
          ),
          progress: progress.value,
          cover: ReadingListCoverImage(
            readingListId: readingListId,
            usePlaceholder: false,
          ),
          info: Column(
            crossAxisAlignment: .start,
            children: [
              if (readingList.summary != null)
                Async(
                  asyncValue: chapterCount,
                  data: (count) => Text(l.items(count)),
                ),
            ],
          ),
          collapsedContinueButton: _ReadingListTitleContinueButton(
            readingListId: readingListId,
          ),
          expandedContinueButton: _ReadingListContinuePointButton(
            readingListId: readingListId,
          ),
        );
      },
    );
  }
}

class _ReadingListContinueButtonImage extends ConsumerWidget {
  final int readingListId;
  const _ReadingListContinueButtonImage({required this.readingListId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(
      readingListAppBarProvider(readingListId: readingListId),
    );

    return Async(
      asyncValue: model,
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

class _ReadingListContinuePointButton extends ConsumerWidget {
  final int readingListId;

  const _ReadingListContinuePointButton({required this.readingListId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(
      readingListAppBarProvider(readingListId: readingListId),
    );
    final progress = ref.watch(
      readingListContinuePointProgressProvider(readingListId: readingListId),
    );

    return Async(
      asyncValue: model,
      data: (data) => ContinuePointButton(
        enabled: data.canRead,
        title: data.chapter.title,
        cover: _ReadingListContinueButtonImage(readingListId: readingListId),
        progress: progress.value,
        onTap: () => ReaderRoute(
          seriesId: data.chapter.seriesId,
          chapterId: data.chapter.id,
          readingListId: readingListId,
        ).push(context),
      ),
    );
  }
}

class _ReadingListTitleContinueButton extends ConsumerWidget {
  final int readingListId;

  const _ReadingListTitleContinueButton({
    required this.readingListId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final continuePoint = ref.watch(
      readingListContinuePointProvider(readingListId: readingListId),
    );
    return Async(
      asyncValue: continuePoint,
      data: (data) => TitleContinueButton(
        child: _ReadingListContinueButtonImage(readingListId: readingListId),
        onTap: () => ReaderRoute(
          seriesId: data.seriesId,
          chapterId: data.id,
          readingListId: readingListId,
        ).push(context),
      ),
    );
  }
}
