import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';
import 'package:kover/models/enums/age_rating.dart';
import 'package:kover/models/enums/format.dart';
import 'package:kover/models/enums/publication_status.dart';

@TableIndex(
  name: 'chapters_server_instance_volume_idx',
  columns: {#serverInstanceId, #volumeId},
)
@TableIndex(
  name: 'chapters_server_instance_series_idx',
  columns: {#serverInstanceId, #seriesId},
)
class Chapters extends Table {
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get id => integer()();
  IntColumn get volumeId => integer()();
  IntColumn get seriesId => integer()();
  TextColumn get title => text().nullable()();
  TextColumn get titleName => text().nullable()();
  TextColumn get description => text().nullable()();
  TextColumn get summary => text().nullable()();
  TextColumn get isbn => text().nullable()();
  TextColumn get format => textEnum<Format>()();
  TextColumn get language => text().nullable()();
  RealColumn get minNumber => real()();
  RealColumn get maxNumber => real()();
  RealColumn get sortOrder => real()();
  IntColumn get pages => integer()();
  IntColumn get wordCount => integer()();
  IntColumn get minHoursToRead => integer().nullable()();
  IntColumn get maxHoursToRead => integer().nullable()();
  RealColumn get avgHoursToRead => real().nullable()();
  IntColumn get ageRating => intEnum<AgeRating>()();
  BoolColumn get isSpecial => boolean().withDefault(const Constant(false))();
  BoolColumn get isStoryline => boolean().withDefault(const Constant(false))();
  DateTimeColumn get releaseDate => dateTime()();
  TextColumn get publicationStatus => textEnum<PublicationStatus>()();
  TextColumn get webLinks => text().nullable()();
  IntColumn get totalReads => integer().withDefault(const Constant(0))();

  DateTimeColumn get created => dateTime()();
  DateTimeColumn get lastModified => dateTime()();

  @override
  Set<Column<Object>>? get primaryKey => {serverInstanceId, id};

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, volume_id) REFERENCES volumes(server_instance_id, id) ON DELETE CASCADE',
    'FOREIGN KEY (server_instance_id, series_id) REFERENCES series(server_instance_id, id) ON DELETE CASCADE',
  ];
}
