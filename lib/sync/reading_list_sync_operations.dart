import 'dart:typed_data';

import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/mapping/dto/reading_list_dto_mappings.dart';
import 'package:kover/utils/logging.dart';

class const ReadingListSyncOperations({
  required final Openapi _client,
  required final int _serverInstanceId,
}) {
  /// Fetch all collections
  Future<Iterable<ReadingListsCompanion>> getReadingLists() async {
    final res = await _client.apiReadingListAllPost(
      body: const ReadingListFilterDto(
        id: 0,
        combination: .and,
        entityType: .readinglist,
        limitTo: 0,
        sortOptions: ReadingListSortOptionDto(
          sortField: .title,
          isAscending: true,
        ),
        statements: [
          ReadingListFilterStatementDto(
            comparison: .equal,
            field: .title,
            value: '',
          ),
        ],
      ),
    );

    if (!res.isSuccessful) {
      throw Exception('Failed to fetch reading lists: ${res.error}');
    }

    return res.body?.map(
          (readingList) => readingList.toReadingListCompanion(
            serverInstanceId: _serverInstanceId,
          ),
        ) ??
        [];
  }

  /// Fetch all series in collection [readingListId]
  Future<Iterable<ReadingListsChaptersCompanion>> getReadingListChapters(
    int readingListId,
  ) async {
    final res = await _client.apiReadingListItemsGet(
      readingListId: readingListId,
    );

    if (!res.isSuccessful) {
      throw Exception('Failed to fetch collection series: ${res.error}');
    }

    return res.body?.map(
          (item) => ReadingListsChaptersCompanion.insert(
            serverInstanceId: _serverInstanceId,
            readingListId: readingListId,
            chapterId: item.chapterId!,
            order: item.order!,
          ),
        ) ??
        [];
  }

  /// Fetch collection cover for [readingListId]
  Future<Uint8List?> getReadingListCover(
    int readingListId,
  ) async {
    final res = await _client.apiImageReadinglistCoverGet(
      readingListId: readingListId,
    );

    if (!res.isSuccessful || res.bodyBytes.isEmpty) {
      log.debug(
        'failed to fetch reading list cover',
        attributes: {
          'reading_list_id': readingListId,
          'status_code': res.statusCode,
        },
      );
      return null;
    }

    return res.bodyBytes;
  }
}
