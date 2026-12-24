import 'package:drift/drift.dart';
import 'package:kover/database/tables/volumes.dart';

class VolumeCovers extends Table {
  IntColumn get volumeId => integer().references(
    Volumes,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get path => text()();
  DateTimeColumn get lastModified => dateTime()();

  @override
  Set<Column<Object>>? get primaryKey => {volumeId};
}
