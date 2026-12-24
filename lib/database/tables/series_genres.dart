import 'package:drift/drift.dart';
import 'package:kover/database/tables/genres.dart';
import 'package:kover/database/tables/series_metadata.dart';

class SeriesGenres extends Table {
  IntColumn get seriesMetadataId => integer().references(
    SeriesMetadata,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get genreId => integer().references(
    Genres,
    #id,
    onDelete: .cascade,
  )();

  @override
  Set<Column<Object>>? get primaryKey => {seriesMetadataId, genreId};
}
