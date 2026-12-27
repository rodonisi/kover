import 'package:drift/drift.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/database/app_database.dart';

extension GroupedSeriesDtoMappings on GroupedSeriesDto {
  SeriesCompanion toSeriesCompanion({required int serverInstanceId}) {
    return SeriesCompanion(
      serverInstanceId: Value(serverInstanceId),
      id: Value(seriesId!),
      libraryId: Value(libraryId!),
      name: Value.absentIfNull(seriesName),
    );
  }
}
