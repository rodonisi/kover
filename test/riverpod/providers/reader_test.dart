import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/models/chapter_model.dart';
import 'package:kover/models/enums/format.dart';
import 'package:kover/models/progress_model.dart';
import 'package:kover/models/series_model.dart';
import 'package:kover/riverpod/managers/download_manager/download_manager.dart';
import 'package:kover/riverpod/providers/reader/reader.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/settings/download_settings.dart';
import 'package:kover/riverpod/repository/reader_repository.dart';
import 'package:mockito/mockito.dart';

const _series = SeriesModel(
  id: 1,
  libraryId: 1,
  name: 'Series',
  format: Format.image,
  pages: 3,
  avgHoursToRead: 0,
  wordCount: null,
  lastSynced: null,
);

const _chapter = ChapterModel(
  id: 2,
  seriesId: 1,
  volumeId: 1,
  title: 'Chapter',
  pages: 3,
);

class _FakeReaderRepository extends Mock implements ReaderRepository {
  final saves = <ProgressModel>[];

  @override
  Future<void> saveProgress(ProgressModel progress) async {
    saves.add(progress);
  }
}

class _FakeDownloadManager extends DownloadManager {
  final enqueuedChapters = <int>[];
  final enqueuedSeries = <int>[];

  @override
  Future<DownloadManagerState> build() async {
    return const DownloadManagerState();
  }

  @override
  Future<void> enqueue(int chapterId) async {
    enqueuedChapters.add(chapterId);
  }

  @override
  Future<void> enqueueSeries(int seriesId, {bool unreadOnly = false}) async {
    enqueuedSeries.add(seriesId);
  }
}

class _FakeDownloadSettings extends DownloadSettings {
  @override
  Future<DownloadSettingsState> build() async {
    return const DownloadSettingsState();
  }
}

void main() {
  test('persists progress for the page it is called with', () async {
    final repository = _FakeReaderRepository();

    final container = ProviderContainer.test(
      overrides: [
        readerSeriesProvider(
          seriesId: 1,
        ).overrideWith((ref) async => _series),
        readerChapterProvider(
          seriesId: 1,
          chapterId: 2,
        ).overrideWith((ref) async => _chapter),
        readerProgressProvider(
          seriesId: 1,
          chapterId: 2,
        ).overrideWith((ref) async => null),
        readerRepositoryProvider.overrideWithValue(repository),
        downloadManagerProvider.overrideWith(_FakeDownloadManager.new),
        downloadSettingsProvider.overrideWith(_FakeDownloadSettings.new),
        activeLocalUserIdProvider.overrideWithValue(1),
        activeServerInstanceIdProvider.overrideWithValue(1),
      ],
    );
    addTearDown(container.dispose);

    final provider = readerProvider(
      seriesId: 1,
      chapterId: 2,
      readingListId: null,
    );
    final subscription = container.listen(provider, (_, _) {});
    addTearDown(subscription.close);

    final notifier = container.read(provider.notifier);
    await container.read(provider.future);

    await notifier.saveProgress(page: 0);
    await Future<void>.delayed(const Duration(milliseconds: 150));

    expect(repository.saves.single.pageNum, 0);

    await notifier.saveProgress(page: 1);
    await Future<void>.delayed(const Duration(milliseconds: 150));

    expect(repository.saves.last.pageNum, 1);
  });

  test('does not enqueue old reader chapter after account switch', () async {
    final seriesCompleter = Completer<SeriesModel>();
    var accountId = 1;
    final manager = _FakeDownloadManager();
    final container = ProviderContainer.test(
      overrides: [
        activeLocalUserIdProvider.overrideWith((ref) => accountId),
        activeServerInstanceIdProvider.overrideWithValue(1),
        readerSeriesProvider(
          seriesId: 1,
        ).overrideWith((ref) => seriesCompleter.future),
        readerChapterProvider(
          seriesId: 1,
          chapterId: 2,
        ).overrideWith((ref) async => _chapter),
        readerProgressProvider(
          seriesId: 1,
          chapterId: 2,
        ).overrideWith((ref) async => null),
        downloadManagerProvider.overrideWith(() => manager),
        downloadSettingsProvider.overrideWithBuild(
          (_, _) => const DownloadSettingsState(
            autoDownloadOnOpen: AutoDownloadMode.chapter,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final provider = readerProvider(
      seriesId: 1,
      chapterId: 2,
      readingListId: null,
    );
    final subscription = container.listen(provider, (_, _) {});
    addTearDown(subscription.close);
    final future = container.read(provider.future);
    await pumpEventQueue();

    accountId = 2;
    container.invalidate(activeLocalUserIdProvider);
    expect(container.read(activeLocalUserIdProvider), 2);
    await pumpEventQueue();

    seriesCompleter.complete(_series);
    await future;
    await pumpEventQueue();

    expect(manager.enqueuedChapters, isEmpty);
    expect(manager.enqueuedSeries, isEmpty);
  });
}
