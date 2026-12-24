import 'package:drift/drift.dart';
import 'package:kover/database/tables/people.dart';
import 'package:kover/database/tables/series_metadata.dart';
import 'package:kover/models/enums/person_role.dart';

class SeriesPeopleRoles extends Table {
  IntColumn get seriesMetadataId => integer().references(
    SeriesMetadata,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get personId => integer().references(
    People,
    #id,
    onDelete: .cascade,
  )();
  TextColumn get role => textEnum<PersonRole>()();

  @override
  Set<Column<Object>>? get primaryKey => {seriesMetadataId, personId, role};
}
