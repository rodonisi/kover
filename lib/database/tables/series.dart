import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';
import 'package:kover/models/enums/format.dart';

@DataClassName('SeriesData')
@TableIndex(
  name: 'series_server_instance_library_idx',
  columns: {#serverInstanceId, #libraryId},
)
class Series extends Table {
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get id => integer()();
  IntColumn get libraryId => integer()();
  TextColumn get name => text()();
  TextColumn get originalName => text().nullable()();
  TextColumn get localizedName => text().nullable()();
  TextColumn get sortName => text().nullable()();
  TextColumn get format => textEnum<Format>()();
  IntColumn get pages => integer().withDefault(const Constant(0))();
  IntColumn get wordCount => integer().withDefault(const Constant(0))();
  IntColumn get minHoursToRead => integer().nullable()();
  IntColumn get maxHoursToRead => integer().nullable()();
  RealColumn get avgHoursToRead => real().nullable()();

  BoolColumn get isBlacklisted =>
      boolean().withDefault(const Constant(false))();

  DateTimeColumn get created => dateTime()();
  DateTimeColumn get lastChapterAdded => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {serverInstanceId, id};

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, library_id) REFERENCES libraries(server_instance_id, id) ON DELETE CASCADE',
  ];
}
