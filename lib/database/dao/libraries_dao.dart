import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/catalog_reference_helpers.dart';
import 'package:kover/database/tables/dashboard.dart';
import 'package:kover/database/tables/libraries.dart';
import 'package:kover/database/tables/chapters.dart';
import 'package:kover/database/tables/series.dart';
import 'package:kover/database/tables/user_chapters.dart';
import 'package:kover/database/tables/user_series.dart';
import 'package:kover/database/tables/sidenav.dart';
import 'package:kover/database/tables/user_libraries.dart';
import 'package:stream_transform/stream_transform.dart';

part 'libraries_dao.g.dart';

@DriftAccessor(
  tables: [
    Libraries,
    Sidenav,
    Dashboard,
    UserLibraries,
    UserSeries,
    UserChapters,
    Series,
    Chapters,
  ],
)
class LibrariesDao extends DatabaseAccessor<AppDatabase>
    with _$LibrariesDaoMixin {
  LibrariesDao(super.attachedDatabase);

  /// Watch library [id] for the user in [serverInstanceId].
  Stream<Library> watchLibrary(
    int id, {
    required int serverInstanceId,
    required int userId,
  }) {
    final query =
        select(libraries).join([
          innerJoin(
            userLibraries,
            userLibraries.serverInstanceId.equalsExp(
                  libraries.serverInstanceId,
                ) &
                userLibraries.libraryId.equalsExp(libraries.id),
          ),
        ])..where(
          libraries.serverInstanceId.equals(serverInstanceId) &
              libraries.id.equals(id) &
              userLibraries.serverInstanceId.equals(serverInstanceId) &
              userLibraries.userId.equals(userId),
        );

    return query
        .watch()
        .map((rows) => rows.firstOrNull?.readTable(libraries))
        .whereNotNull();
  }

  /// Watch all libraries visible to the user in [serverInstanceId].
  Stream<List<Library>> watchLibraries({
    required int serverInstanceId,
    required int userId,
  }) {
    final q =
        select(libraries).join([
            innerJoin(
              userLibraries,
              userLibraries.serverInstanceId.equalsExp(
                    libraries.serverInstanceId,
                  ) &
                  userLibraries.libraryId.equalsExp(libraries.id),
            ),
            leftOuterJoin(
              sidenav,
              sidenav.serverInstanceId.equalsExp(
                    libraries.serverInstanceId,
                  ) &
                  sidenav.libraryId.equalsExp(libraries.id) &
                  sidenav.userId.equals(userId) &
                  sidenav.streamType.equalsValue(.library),
            ),
          ])
          ..where(
            libraries.serverInstanceId.equals(serverInstanceId) &
                userLibraries.userId.equals(userId),
          )
          ..orderBy([
            OrderingTerm.asc(sidenav.order),
            OrderingTerm.asc(libraries.name),
          ]);

    return q.watch().map((rows) {
      return rows.map((row) => row.readTable(libraries)).toList();
    });
  }

  /// Upsert [entries] and remove all libraries not present in [entries]
  /// for the active user, keeping catalog rows referenced by other accounts.
  Future<void> upsertLibraries(
    Iterable<LibrariesCompanion> entries, {
    required int serverInstanceId,
    required int userId,
  }) async {
    final scoped = entries
        .map(
          (e) => e.copyWith(serverInstanceId: Value(serverInstanceId)),
        )
        .toList();
    final ids = scoped.map((e) => e.id.value).toList();
    await transaction(() async {
      if (scoped.isNotEmpty) {
        await batch((batch) {
          batch.insertAllOnConflictUpdate(libraries, scoped);
        });
      }

      final staleLibraryIds =
          await (selectOnly(userLibraries)
                ..addColumns([userLibraries.libraryId])
                ..where(
                  userLibraries.serverInstanceId.equals(serverInstanceId) &
                      userLibraries.userId.equals(userId) &
                      (ids.isEmpty
                          ? const Constant(true)
                          : userLibraries.libraryId.isNotIn(ids)),
                ))
              .map((row) => row.read(userLibraries.libraryId)!)
              .get();
      if (staleLibraryIds.isNotEmpty) {
        final staleSeriesIds =
            await (selectOnly(series)
                  ..addColumns([series.id])
                  ..where(
                    series.serverInstanceId.equals(serverInstanceId) &
                        series.libraryId.isIn(staleLibraryIds),
                  ))
                .map((row) => row.read(series.id)!)
                .get();
        await (delete(userSeries)..where(
              (t) =>
                  t.serverInstanceId.equals(serverInstanceId) &
                  t.userId.equals(userId) &
                  t.seriesId.isIn(staleSeriesIds),
            ))
            .go();
        if (staleSeriesIds.isNotEmpty) {
          final staleChapters = selectOnly(chapters)
            ..addColumns([chapters.id])
            ..where(
              chapters.serverInstanceId.equals(serverInstanceId) &
                  chapters.seriesId.isIn(staleSeriesIds),
            );
          await (delete(userChapters)..where(
                (t) =>
                    t.serverInstanceId.equals(serverInstanceId) &
                    t.userId.equals(userId) &
                    t.chapterId.isInQuery(staleChapters),
              ))
              .go();
        }
      }

      if (ids.isEmpty) {
        await (delete(userLibraries)..where(
              (t) =>
                  t.serverInstanceId.equals(serverInstanceId) &
                  t.userId.equals(userId),
            ))
            .go();
      } else {
        await (delete(userLibraries)..where(
              (t) =>
                  t.serverInstanceId.equals(serverInstanceId) &
                  t.userId.equals(userId) &
                  t.libraryId.isNotIn(ids),
            ))
            .go();
        await batch((batch) {
          batch.insertAllOnConflictUpdate(
            userLibraries,
            [
              for (final id in ids)
                UserLibrariesCompanion.insert(
                  userId: userId,
                  serverInstanceId: serverInstanceId,
                  libraryId: id,
                ),
            ],
          );
        });
      }

      await (delete(libraries)..where(
            (t) =>
                t.serverInstanceId.equals(serverInstanceId) &
                (ids.isEmpty ? const Constant(true) : t.id.isNotIn(ids)) &
                isLibraryReferenced(
                  db,
                  t.id,
                  serverInstanceId: serverInstanceId,
                ).not(),
          ))
          .go();
    });
  }

  /// Upsert [entries] and remove all sidenav entries not present in [entries]
  /// for the active user.
  Future<void> upsertSidenav(
    Iterable<SidenavCompanion> entries, {
    required int serverInstanceId,
    required int userId,
  }) async {
    final scoped = entries
        .map(
          (e) => e.copyWith(
            serverInstanceId: Value(serverInstanceId),
            userId: Value(userId),
          ),
        )
        .toList();
    final ids = scoped.map((e) => e.id.value).toList();
    await transaction(() async {
      if (ids.isEmpty) {
        await (delete(sidenav)..where(
              (t) =>
                  t.serverInstanceId.equals(serverInstanceId) &
                  t.userId.equals(userId),
            ))
            .go();
      } else {
        await (delete(sidenav)..where(
              (t) =>
                  t.serverInstanceId.equals(serverInstanceId) &
                  t.userId.equals(userId) &
                  t.id.isNotIn(ids),
            ))
            .go();
      }
      if (scoped.isNotEmpty) {
        await batch((batch) {
          batch.insertAllOnConflictUpdate(sidenav, scoped);
        });
      }
    });
  }

  /// Watch all visible dashboard entries for [userId] ordered by position.
  Stream<List<DashboardData>> watchDashboard({required int userId}) {
    final query = select(dashboard)
      ..where((tbl) => tbl.userId.equals(userId) & tbl.visible.equals(true))
      ..orderBy([(tbl) => OrderingTerm.asc(tbl.order)]);

    return query.watch();
  }

  /// Upsert [entries] and remove all dashboard entries not present in
  /// [entries] for [userId].
  Future<void> upsertDashboard(
    Iterable<DashboardCompanion> entries, {
    required int userId,
  }) async {
    final scoped = entries
        .map((e) => e.copyWith(userId: Value(userId)))
        .toList();
    final ids = scoped.map((e) => e.id.value).toList();
    await transaction(() async {
      if (ids.isEmpty) {
        await (delete(dashboard)..where((t) => t.userId.equals(userId))).go();
      } else {
        await (delete(dashboard)..where(
              (t) => t.userId.equals(userId) & t.id.isNotIn(ids),
            ))
            .go();
      }
      if (scoped.isNotEmpty) {
        await batch((batch) {
          batch.insertAllOnConflictUpdate(dashboard, scoped);
        });
      }
    });
  }
}
