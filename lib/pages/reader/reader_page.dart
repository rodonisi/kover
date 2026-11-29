import 'package:kover/utils/constants/kover_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/generated/l10n/app_localizations.dart';
import 'package:kover/pages/reader/epub_reader/epub_reader.dart';
import 'package:kover/pages/reader/image_reader/image_reader.dart';
import 'package:kover/pages/reader/pdf_reader/pdf_reader.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_manager.dart';
import 'package:kover/riverpod/providers/reader/reader.dart';
import 'package:kover/riverpod/providers/settings/common_reader_settings.dart';
import 'package:kover/utils/constants/layout_constants.dart';
import 'package:kover/widgets/util/async_value.dart';

class ReaderPage extends HookConsumerWidget {
  final int seriesId;
  final int chapterId;
  final int? readingListId;

  const ReaderPage({
    super.key,
    required this.seriesId,
    required this.chapterId,
    required this.readingListId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);

    final provider = readerProvider(
      seriesId: seriesId,
      chapterId: chapterId,
      readingListId: readingListId,
    );
    final reader = ref.watch(provider);

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) return;

        Future.microtask(
          () {
            ref.read(syncManagerProvider.notifier).syncProgress();
          },
        );
      },
      child: Async(
        asyncValue: reader,
        data: (data) {
          return _ReaderSystemChrome(
            seriesId: seriesId,
            child: switch (data.series.format) {
              .archive || .image => ImageReader(
                seriesId: data.series.id,
                chapterId: data.chapter.id,
                readingListId: data.readingListId,
              ),
              .epub => EpubReader(
                seriesId: data.series.id,
                chapterId: data.chapter.id,
                readingListId: data.readingListId,
              ),
              .pdf => PdfReader(
                seriesId: data.series.id,
                chapterId: data.chapter.id,
                readingListId: data.readingListId,
              ),
              _ => Center(
                child: Column(
                  mainAxisAlignment: .center,
                  crossAxisAlignment: .center,
                  spacing: LayoutConstants.mediumPadding,
                  children: [
                    Icon(
                      KoverIcons.error,
                      size: LayoutConstants.largeIcon,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    Text(
                      l.unsupportedFormat(
                        data.series.format.name.toUpperCase(),
                      ),
                    ),
                    FilledButton(
                      onPressed: () => context.pop(),
                      child: Text(l.back),
                    ),
                  ],
                ),
              ),
            },
          );
        },
        error: (_, _) => Center(
          child: Column(
            mainAxisAlignment: .center,
            crossAxisAlignment: .center,
            spacing: LayoutConstants.mediumPadding,
            children: [
              Icon(
                KoverIcons.error,
                size: LayoutConstants.largeIcon,
                color: Theme.of(context).colorScheme.error,
              ),
              TextButton(
                onPressed: () => context.pop(),
                child: Text(l.back),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReaderSystemChrome extends HookConsumerWidget {
  final int seriesId;
  final Widget child;
  const _ReaderSystemChrome({
    required this.seriesId,
    required this.child,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(
      commonReaderSettingsProvider(seriesId: seriesId),
    );

    return Async(
      asyncValue: settings,
      data: (data) {
        return HookBuilder(
          builder: (context) {
            final List<DeviceOrientation> orientations =
                switch (data.orientationLock) {
                  .portrait => [.portraitUp, .portraitDown],
                  .landscape => [.landscapeLeft, .landscapeRight],
                  .none => [],
                };

            useEffect(() {
              SystemChrome.setPreferredOrientations(orientations);
              SystemChrome.setEnabledSystemUIMode(
                data.immersiveModeEnabled ? .immersiveSticky : .manual,
                overlays: data.immersiveModeEnabled
                    ? []
                    : SystemUiOverlay.values,
              );
              return null;
            }, [data.orientationLock, data.immersiveModeEnabled]);

            // On dispose only
            useEffect(() {
              return () {
                SystemChrome.setPreferredOrientations([]);
                SystemChrome.setEnabledSystemUIMode(
                  .manual,
                  overlays: SystemUiOverlay.values,
                );
              };
            }, []);
            return child;
          },
        );
      },
    );
  }
}
