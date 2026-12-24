import 'package:drift/drift.dart';
import 'package:kover/database/tables/series_metadata.dart';
import 'package:kover/database/tables/tags.dart';

class SeriesTags extends Table {
  IntColumn get seriesMetadataId => integer().references(
    SeriesMetadata,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get tagId => integer().references(
    Tags,
    #id,
    onDelete: .cascade,
  )();

  @override
  Set<Column<Object>>? get primaryKey => {seriesMetadataId, tagId};
}
