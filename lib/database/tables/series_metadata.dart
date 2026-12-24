import 'package:drift/drift.dart';
import 'package:kover/database/tables/series.dart';
import 'package:kover/models/enums/age_rating.dart';
import 'package:kover/models/enums/publication_status.dart';

@DataClassName('SeriesMetadataData')
class SeriesMetadata extends Table {
  IntColumn get id => integer()();
  IntColumn get seriesId => integer().references(
    Series,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get summary => text().nullable()();
  IntColumn get ageRating => intEnum<AgeRating>()();
  IntColumn get releaseYear => integer().nullable()();
  TextColumn get language => text().nullable()();
  IntColumn get maxCount => integer()();
  IntColumn get totalCount => integer()();
  TextColumn get publicationStatus => textEnum<PublicationStatus>()();
  TextColumn get webLinks => text().nullable()();

  DateTimeColumn get lastUpdated =>
      dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column<Object>>? get primaryKey => {id};

  @override
  List<Set<Column<Object>>>? get uniqueKeys => [
    {seriesId},
  ];
}
