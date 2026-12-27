import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/tables/server_fonts.dart';

part 'server_fonts_dao.g.dart';

@DriftAccessor(tables: [ServerFonts])
class ServerFontsDao extends DatabaseAccessor<AppDatabase>
    with _$ServerFontsDaoMixin {
  ServerFontsDao(super.attachedDatabase);

  /// Get all font ids on [serverInstanceId].
  Future<List<int>> getAllIds({required int serverInstanceId}) {
    final query = selectOnly(serverFonts)
      ..addColumns([serverFonts.id])
      ..where(serverFonts.serverInstanceId.equals(serverInstanceId));
    return query.map((row) => row.read(serverFonts.id)!).get();
  }

  /// Watch all font families on [serverInstanceId].
  Stream<List<String>> watchAllFamilies({required int serverInstanceId}) {
    final query = selectOnly(serverFonts, distinct: true)
      ..addColumns([serverFonts.family])
      ..where(serverFonts.serverInstanceId.equals(serverInstanceId))
      ..orderBy([
        OrderingTerm(expression: serverFonts.family),
      ]);

    return query.map((row) => row.read(serverFonts.family)!).watch();
  }

  /// Get all font faces with the given [family] on [serverInstanceId].
  Future<List<ServerFont>> getByFamily(
    String family, {
    required int serverInstanceId,
  }) {
    return (select(serverFonts)..where(
          (f) =>
              f.serverInstanceId.equals(serverInstanceId) &
              f.family.equals(family),
        ))
        .get();
  }

  /// Upsert [entries] batch into [ServerFonts] for [serverInstanceId].
  Future<void> upsert(
    Iterable<ServerFontsCompanion> entries, {
    required int serverInstanceId,
  }) async {
    final scoped = entries
        .map(
          (e) => e.copyWith(serverInstanceId: Value(serverInstanceId)),
        )
        .toList();
    if (scoped.isEmpty) return;
    await batch((batch) {
      batch.insertAllOnConflictUpdate(serverFonts, scoped);
    });
  }

  /// Delete all fonts with the given [ids] on [serverInstanceId].
  Future<void> deleteByIds(
    Iterable<int> ids, {
    required int serverInstanceId,
  }) async {
    await (delete(serverFonts)..where(
          (tbl) =>
              tbl.serverInstanceId.equals(serverInstanceId) & tbl.id.isIn(ids),
        ))
        .go();
  }
}
