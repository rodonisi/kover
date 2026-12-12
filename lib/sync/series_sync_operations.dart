import 'package:drift/drift.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/series_dao.dart';
import 'package:kover/database/dao/series_metadata_dao.dart';
import 'package:kover/database/dao/volumes_dao.dart';
import 'package:kover/mapping/dto/chapter_dto_mappings.dart';
import 'package:kover/mapping/dto/grouped_series_dto_mappings.dart';
import 'package:kover/mapping/dto/series_dto_mappings.dart';
import 'package:kover/mapping/dto/series_metadata_dto_mappings.dart';
import 'package:kover/mapping/dto/volume_dto_mappings.dart';
import 'package:kover/utils/logging.dart';

class const SeriesSyncOperations({required final Openapi _client}) {
  Future<Iterable<SeriesCompanion>> getAllSeries({int? libraryId}) async {
    final res = await _fetchAllSeries(libraryId: libraryId);

    return res.map((dto) => dto.toSeriesCompanion());
  }

  /// Fetch the ids of all chapters belonging to [seriesId] from the server.
  Future<List<int>> getSeriesChapterIds({required int seriesId}) async {
    final res = await _client.apiSearchChaptersBySeriesGet(seriesId: seriesId);

    if (!res.isSuccessful || res.body == null) {
      throw Exception('Failed to load series chapters: ${res.error}');
    }

    return res.body!.map((dto) => dto.id).whereType<int>().toList();
  }

  Future<Iterable<SeriesCompanion>> getOnDeck() async {
    final res = await _client.apiSeriesOnDeckPost();

    if (!res.isSuccessful || res.body == null) {
      throw Exception('Failed to load on deck series: ${res.error}');
    }

    return res.body!.map((dto) => dto.toSeriesCompanion());
  }

  Future<bool> removeFromOnDeck({required int seriesId}) async {
    final res = await _client.apiSeriesRemoveFromOnDeckPost(
      seriesId: seriesId,
    );

    if (!res.isSuccessful) {
      log.warning(
        'failed to remove series from on deck',
        attributes: {'series_id': seriesId, 'status_code': res.statusCode},
      );
    }

    return res.isSuccessful;
  }

  Future<Iterable<SeriesCompanion>> getRecentlyAdded() async {
    final res = await _client.apiSeriesRecentlyAddedV2Post(
      body: const SeriesFilterV2Dto(
        id: 0,
        combination: FilterCombination.and,
        sortOptions: SeriesSortOptionDto(
          sortField: SeriesSortField.sortname,
          isAscending: false,
        ),
        limitTo: 0,
        statements: [],
      ),
    );

    if (!res.isSuccessful || res.body == null) {
      throw Exception('Failed to load recently added: ${res.error}');
    }

    return res.body!.map(
      (dto) =>
          dto.toSeriesCompanion().copyWith(isRecentlyAdded: const Value(true)),
    );
  }

  Future<Iterable<SeriesCompanion>> getRecentlyUpdated() async {
    final res = await _client.apiSeriesRecentlyUpdatedSeriesPost();

    if (!res.isSuccessful || res.body == null) {
      throw Exception('Failed to load recently updated: ${res.error}');
    }

    return res.body!.map((dto) => dto.toSeriesCompanion());
  }

  Future<SeriesCompanion> getSeries(int seriesId) async {
    final res = await _client.apiSeriesSeriesIdGet(seriesId: seriesId);

    if (!res.isSuccessful || res.body == null) {
      throw Exception('Failed to load series: ${res.error}');
    }

    return res.body!.toSeriesCompanion();
  }

  Future<Uint8List?> getSeriesCover(int seriesId) async {
    final res = await _client.apiImageSeriesCoverGet(seriesId: seriesId);

    if (!res.isSuccessful || res.bodyBytes.isEmpty) {
      log.debug(
        'failed to download series cover',
        attributes: {
          'series_id': seriesId,
          'status_code': res.statusCode,
        },
      );
      return null;
    }

    return res.bodyBytes;
  }

  /// Get series metadata for [seriesId]
  Future<SeriesMetadataCompanions> getSeriesMetadata(int seriesId) async {
    final res = await _client.apiSeriesMetadataGet(seriesId: seriesId);

    if (!res.isSuccessful || res.body == null) {
      throw Exception('Failed to load series metadata: ${res.error}');
    }

    final dto = res.body!;

    return dto.toSeriesMetadataCompanions();
  }

  /// Get volume [volumeId] with its chapters
  Future<VolumeWithChaptersCompanion> getVolume(int volumeId) async {
    final res = await _client.apiSeriesVolumeGet(volumeId: volumeId);

    if (!res.isSuccessful || res.body == null) {
      throw Exception('Failed to load volume: ${res.error}');
    }

    return res.body!.toVolumeCompanion();
  }

  Future<SeriesDetailCompanions> getSeriesDetail(
    int seriesId,
  ) async {
    final res = await _client.apiSeriesSeriesDetailGet(seriesId: seriesId);

    if (!res.isSuccessful || res.body == null) {
      throw Exception('Failed to load series detail: ${res.error}');
    }

    final dto = res.body!;

    final storyline = (dto.storylineChapters ?? []).map(
      (c) => c.toChapterCompanions().replace(
        seriesId: Value(seriesId),
        isStoryline: const Value(true),
      ),
    );
    final specials = (dto.specials ?? []).map(
      (c) => c.toChapterCompanions().replace(
        seriesId: Value(seriesId),
        isSpecial: const Value(true),
      ),
    );
    final chapters = (dto.chapters ?? []).map(
      (c) => c.toChapterCompanions().replace(
        seriesId: Value(seriesId),
      ),
    );
    final volumes = <VolumeWithChaptersCompanion>[
      ...(dto.volumes ?? []).map((v) => v.toVolumeCompanion()),
    ];

    // Kavita leaves loose-leaf and special volumes out of the series detail
    // response, but still returns their chapters. Fetch the missing volumes so
    // every chapter has a stored parent volume.
    final knownVolumeIds = volumes.map((v) => v.volume.id.value).toSet();
    final missingVolumeIds = {
      for (final c in [...storyline, ...specials, ...chapters])
        c.chapter.volumeId.value,
    }.difference(knownVolumeIds);
    if (missingVolumeIds.isNotEmpty) {
      log.debug(
        'fetching volumes missing from series detail',
        attributes: {
          'series_id': seriesId,
          'volume_ids': missingVolumeIds.toList(),
        },
      );
      volumes.addAll(await Future.wait(missingVolumeIds.map(getVolume)));
    }

    return SeriesDetailCompanions(
      seriesId: seriesId,
      storyline: storyline,
      specials: specials,
      chapters: chapters,
      volumes: volumes,
    );
  }

  Future<List<SeriesDto>> _fetchAllSeries({int? libraryId}) async {
    final res = await _client.apiSeriesV2Post(
      body: SeriesFilterV2Dto(
        id: 0,
        combination: FilterCombination.and,
        sortOptions: const SeriesSortOptionDto(
          sortField: SeriesSortField.sortname,
          isAscending: false,
        ),
        limitTo: 0,
        statements: [
          if (libraryId != null)
            SeriesFilterStatementDto(
              comparison: FilterComparison.equal,
              field: SeriesFilterField.libraries,
              value: libraryId.toString(),
            ),
        ],
      ),
    );

    if (!res.isSuccessful || res.body == null) {
      throw Exception('Failed to load series: ${res.error}');
    }
    return res.body!;
  }
}
