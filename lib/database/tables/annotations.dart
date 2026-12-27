import 'package:drift/drift.dart';
import 'package:kover/database/converters/int_list_converter.dart';
import 'package:kover/database/tables/servers.dart';
import 'package:kover/database/tables/users.dart';
import 'package:kover/models/enums/age_rating.dart';

@TableIndex(
  name: 'annotations_server_instance_series_idx',
  columns: {#serverInstanceId, #seriesId},
)
@TableIndex(
  name: 'annotations_server_instance_volume_idx',
  columns: {#serverInstanceId, #volumeId},
)
@TableIndex(
  name: 'annotations_server_instance_chapter_idx',
  columns: {#serverInstanceId, #chapterId},
)
@TableIndex(
  name: 'annotations_server_instance_library_idx',
  columns: {#serverInstanceId, #libraryId},
)
class Annotations extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get userId => integer().references(
    Users,
    #id,
    onDelete: .cascade,
    onUpdate: .cascade,
  )();
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get seriesId => integer()();
  IntColumn get volumeId => integer()();
  IntColumn get chapterId => integer()();
  IntColumn get libraryId => integer()();
  IntColumn get pageNumber => integer()();
  IntColumn get ownerUserId => integer()();
  TextColumn get ownerUsername => text().nullable()();
  TextColumn get xPath => text()();
  TextColumn get endingXPath => text()();
  TextColumn get selectedText => text()();
  TextColumn get comment => text().withDefault(const Constant('{}'))();
  TextColumn get commentHtml => text().nullable()();
  TextColumn get context => text().nullable()();
  IntColumn get highlightCount => integer().nullable()();
  BoolColumn get containsSpoiler =>
      boolean().withDefault(const Constant(false))();
  IntColumn get selectedSlotIndex => integer()();
  TextColumn get likes =>
      text().map(const IntListConverter()).withDefault(const Constant('[]'))();
  IntColumn get ageRating => intEnum<AgeRating>().nullable()();
  DateTimeColumn get created => dateTime()();
  DateTimeColumn get lastModified => dateTime()();
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();
  BoolColumn get removed => boolean().withDefault(const Constant(false))();

  @override
  List<Set<Column<Object>>>? get uniqueKeys => [
    {userId, serverInstanceId, remoteId},
  ];

  @override
  List<String> get customConstraints => const [
    'FOREIGN KEY (server_instance_id, series_id) REFERENCES series(server_instance_id, id) ON DELETE CASCADE',
    'FOREIGN KEY (server_instance_id, volume_id) REFERENCES volumes(server_instance_id, id) ON DELETE CASCADE',
    'FOREIGN KEY (server_instance_id, chapter_id) REFERENCES chapters(server_instance_id, id) ON DELETE CASCADE',
    'FOREIGN KEY (server_instance_id, library_id) REFERENCES libraries(server_instance_id, id) ON DELETE CASCADE',
  ];
}
