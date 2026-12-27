import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/tables/book_info.dart';
import 'package:kover/database/tables/chapters.dart';

part 'book_dao.g.dart';

@DriftAccessor(tables: [BookChaptersTable, Chapters])
class BookDao extends DatabaseAccessor<AppDatabase> with _$BookDaoMixin {
  BookDao(super.attachedDatabase);

  /// Watch TOC for [chapterId] on [serverInstanceId]
  Stream<List<BookChaptersTableData>> watchToc({
    required int serverInstanceId,
    required int chapterId,
  }) {
    return (select(bookChaptersTable)
          ..where(
            (row) =>
                row.serverInstanceId.equals(serverInstanceId) &
                row.chapterId.equals(chapterId),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.page)]))
        .watch();
  }

  /// Returns the chapter ids for all chapters that can have a TOC but are
  /// missing one
  Future<List<int>> getMissingTocChapterIds({
    required int serverInstanceId,
  }) async {
    final query =
        select(chapters).join([
            leftOuterJoin(
              bookChaptersTable,
              bookChaptersTable.serverInstanceId.equalsExp(
                    chapters.serverInstanceId,
                  ) &
                  bookChaptersTable.chapterId.equalsExp(chapters.id),
            ),
          ])
          ..where(
            chapters.serverInstanceId.equals(serverInstanceId) &
                chapters.format.equalsValue(.epub),
          )
          ..where(bookChaptersTable.chapterId.isNull());

    return await query.map((row) {
      return row.readTable(chapters).id;
    }).get();
  }

  /// Upsert TOC entries. Deletes any existing entries for the chapters.
  Future<void> upsertTocBatch(
    Iterable<BookChaptersTableCompanion> entries, {
    required int serverInstanceId,
  }) async {
    final scoped = entries
        .map(
          (entry) => entry.copyWith(
            serverInstanceId: Value(serverInstanceId),
          ),
        )
        .toList();
    final chapterIds = scoped.map((e) => e.chapterId.value).toSet();

    await transaction(() async {
      if (chapterIds.isNotEmpty) {
        await (delete(bookChaptersTable)..where(
              (row) =>
                  row.serverInstanceId.equals(serverInstanceId) &
                  row.chapterId.isIn(chapterIds),
            ))
            .go();
      }
      await batch(
        (b) => b.insertAllOnConflictUpdate(bookChaptersTable, scoped),
      );
    });
  }
}
