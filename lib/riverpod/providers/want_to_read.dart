import 'package:kover/models/enums/order_by_option.dart';
import 'package:kover/models/enums/sort_direction.dart';
import 'package:kover/models/series_model.dart';
import 'package:kover/riverpod/repository/want_to_read_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'want_to_read.g.dart';

/// Notifier that exposes want-to-read status for a series and provides
/// [add] / [remove] mutations. Delegates to [WantToReadRepository], which
/// writes optimistically, pushes best effort, and retries dirty rows on sync.
@riverpod
class WantToRead extends _$WantToRead {
  @override
  Stream<bool> build({required int seriesId}) {
    final repo = ref.watch(wantToReadRepositoryProvider);
    return repo.watchWantToRead(seriesId).distinct();
  }

  Future<void> add() async {
    final repo = ref.read(wantToReadRepositoryProvider);
    await repo.add(seriesId);
  }

  Future<void> remove() async {
    final repo = ref.read(wantToReadRepositoryProvider);
    await repo.remove(seriesId);
  }
}

@riverpod
Stream<List<SeriesModel>> wantToReadList(
  Ref ref, {
  String query = '',
  UnorderedSortOption orderBy = .name,
  SortDirection direction = .ascending,
  bool hideRead = false,
  bool downloadedOnly = false,
}) {
  final repo = ref.watch(wantToReadRepositoryProvider);
  return repo
      .watchWantToReadList(
        query: query,
        orderBy: orderBy,
        direction: direction,
        hideRead: hideRead,
        downloadedOnly: downloadedOnly,
      )
      .distinct();
}
