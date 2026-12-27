import 'package:drift/drift.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/mapping/dto/collection_dto_mappings.dart';
import 'package:kover/utils/logging.dart';

class const CollectionSyncOperations({
  required final Openapi _client,
  required final int _serverInstanceId,
}) {
  /// Fetch all collections
  Future<Iterable<CollectionsCompanion>> getCollections() async {
    final res = await _client.apiCollectionGet();

    if (!res.isSuccessful) {
      throw Exception('Failed to fetch collections: ${res.error}');
    }

    return res.body?.map(
          (collection) => collection.toCollectionsCompanion(
            serverInstanceId: _serverInstanceId,
          ),
        ) ??
        [];
  }

  /// Fetch all series in collection [collectionId]
  Future<Iterable<CollectionSeriesCompanion>> getCollectionSeries(
    int collectionId,
  ) async {
    final res = await _client.apiSeriesAllV2Post(
      context: .search,
      body: SeriesFilterV2Dto(
        id: 0,
        combination: .and,
        entityType: .series,
        limitTo: 0,
        sortOptions: const SeriesSortOptionDto(
          sortField: .createddate,
          isAscending: true,
        ),
        statements: [
          SeriesFilterStatementDto(
            comparison: .equal,
            field: .collectiontags,
            value: "$collectionId",
          ),
        ],
      ),
    );

    if (!res.isSuccessful) {
      throw Exception('Failed to fetch collection series: ${res.error}');
    }

    return res.body?.map(
          (series) => CollectionSeriesCompanion.insert(
            serverInstanceId: _serverInstanceId,
            collectionId: collectionId,
            seriesId: series.id!,
          ),
        ) ??
        [];
  }

  /// Fetch collection cover for [collectionId]
  Future<Uint8List?> getCollectionCover(
    int collectionId,
  ) async {
    final res = await _client.apiImageCollectionCoverGet(
      collectionTagId: collectionId,
    );

    if (!res.isSuccessful || res.bodyBytes.isEmpty) {
      log.debug(
        'failed to download collection cover',
        attributes: {
          'collection_id': collectionId,
          'status_code': res.statusCode,
        },
      );
      return null;
    }

    return res.bodyBytes;
  }
}
