import 'package:drift/drift.dart';
import 'package:kover/database/tables/servers.dart';
import 'package:kover/models/enums/font_provider.dart';

class ServerFonts extends Table {
  IntColumn get serverInstanceId => integer().references(
    Servers,
    #id,
    onDelete: .cascade,
  )();
  IntColumn get id => integer()();
  TextColumn get family => text()();
  TextColumn get name => text().nullable()();
  TextColumn get provider => textEnum<FontProvider>()();
  TextColumn get fileName => text().nullable()();
  TextColumn get style => text().nullable()();
  TextColumn get weight => text().nullable()();
  TextColumn get path => text()();

  @override
  Set<Column<Object>>? get primaryKey => {serverInstanceId, id};
}
