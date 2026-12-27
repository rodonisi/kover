import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/tables/annotations.dart';
import 'package:kover/database/tables/highlight_slots.dart';

part 'annotation_dao.g.dart';

@DriftAccessor(tables: [Annotations, HighlightSlots])
class AnnotationDao(super.attachedDatabase)
    extends DatabaseAccessor<AppDatabase>
    with _$AnnotationDaoMixin {
  /// Get every locally stored annotation row that has been modified since the
  /// last sync.
  Future<List<Annotation>> getDirtyAnnotations({
    required int serverInstanceId,
    required int userId,
  }) {
    return (select(annotations)..where(
          (a) =>
              a.serverInstanceId.equals(serverInstanceId) &
              a.userId.equals(userId) &
              a.dirty.equals(true),
        ))
        .get();
  }

  /// Get the annotation with local [id] in the given scope.
  Future<Annotation?> getAnnotation(
    int id, {
    required int serverInstanceId,
    required int userId,
  }) {
    return (select(annotations)..where(
          (a) =>
              a.id.equals(id) &
              a.serverInstanceId.equals(serverInstanceId) &
              a.userId.equals(userId),
        ))
        .getSingleOrNull();
  }

  /// Watch the annotation with local [id] in the given scope.
  ///
  /// Removed rows are included so the sheet stays populated while deletion is
  /// still in flight. The row disappears once the server confirms removal.
  Stream<Annotation?> watchAnnotation(
    int id, {
    required int serverInstanceId,
    required int userId,
  }) {
    return (select(annotations)..where(
          (a) =>
              a.id.equals(id) &
              a.serverInstanceId.equals(serverInstanceId) &
              a.userId.equals(userId),
        ))
        .watchSingleOrNull();
  }

  /// Get the annotation with the remote [remoteId] in the given scope.
  Future<Annotation?> getAnnotationByRemoteId(
    int remoteId, {
    required int serverInstanceId,
    required int userId,
  }) {
    return (select(annotations)..where(
          (a) =>
              a.remoteId.equals(remoteId) &
              a.serverInstanceId.equals(serverInstanceId) &
              a.userId.equals(userId),
        ))
        .getSingleOrNull();
  }

  /// Every locally stored, non-removed annotation row in the given scope.
  Future<List<Annotation>> getAnnotations({
    required int serverInstanceId,
    required int userId,
  }) {
    return (select(annotations)..where(
          (a) =>
              a.serverInstanceId.equals(serverInstanceId) &
              a.userId.equals(userId) &
              a.removed.equals(false),
        ))
        .get();
  }

  /// Every locally stored, non-removed annotation row for [chapterId] in the
  /// given scope.
  Future<List<Annotation>> getAnnotationsForChapter(
    int chapterId, {
    required int serverInstanceId,
    required int userId,
  }) {
    return (select(annotations)..where(
          (a) =>
              a.serverInstanceId.equals(serverInstanceId) &
              a.userId.equals(userId) &
              a.chapterId.equals(chapterId) &
              a.removed.equals(false),
        ))
        .get();
  }

  /// Watch every locally stored, non-removed annotation row for [chapterId] in
  /// the given scope.
  Stream<List<Annotation>> watchAnnotationsForChapter(
    int chapterId, {
    required int serverInstanceId,
    required int userId,
  }) {
    return (select(annotations)
          ..where(
            (a) =>
                a.serverInstanceId.equals(serverInstanceId) &
                a.userId.equals(userId) &
                a.chapterId.equals(chapterId) &
                a.removed.equals(false),
          )
          ..orderBy([
            (a) => OrderingTerm.asc(a.pageNumber),
            (a) => OrderingTerm.asc(a.id),
          ]))
        .watch();
  }

  /// Watch all locally stored highlight slots for [userId], ordered by slot
  /// number.
  Stream<List<HighlightSlot>> watchHighlightSlots({required int userId}) {
    return (select(highlightSlots)
          ..where((s) => s.userId.equals(userId))
          ..orderBy([(s) => OrderingTerm.asc(s.slotNumber)]))
        .watch();
  }

  /// Replace all locally stored highlight slots for [userId] with [slots].
  Future<void> replaceHighlightSlots({
    required int userId,
    required Iterable<HighlightSlotsCompanion> slots,
  }) {
    return transaction(() async {
      await (delete(
        highlightSlots,
      )..where((s) => s.userId.equals(userId))).go();
      final entries = slots
          .map((slot) => slot.copyWith(userId: Value(userId)))
          .toList();
      if (entries.isEmpty) return;
      await batch((batch) => batch.insertAll(highlightSlots, entries));
    });
  }

  /// Mark the annotation with [id] as removed if owned by [ownerUserId].
  ///
  /// Returns the updated tombstone, or null if no matching row exists.
  Future<Annotation?> markRemoved(
    int id, {
    required int serverInstanceId,
    required int userId,
    required int ownerUserId,
  }) async {
    final rows =
        await (update(annotations)..where(
              (a) =>
                  a.id.equals(id) &
                  a.serverInstanceId.equals(serverInstanceId) &
                  a.userId.equals(userId) &
                  a.ownerUserId.equals(ownerUserId) &
                  a.removed.equals(false),
            ))
            .writeReturning(
              const AnnotationsCompanion(
                dirty: Value(true),
                removed: Value(true),
              ),
            );
    return rows.singleOrNull;
  }

  /// Delete the annotations with the given [ids] from the local database in
  /// the given scope.
  Future<void> deleteByIds(
    Iterable<int> ids, {
    required int serverInstanceId,
    required int userId,
  }) async {
    await (delete(annotations)..where(
          (a) =>
              a.serverInstanceId.equals(serverInstanceId) &
              a.userId.equals(userId) &
              a.id.isIn(ids),
        ))
        .go();
  }

  /// Delete clean annotations whose remote ids are absent from [remoteIds].
  ///
  /// Dirty and removed rows are preserved. When [chapterId] is provided, only
  /// annotations in that chapter are considered.
  Future<void> deleteStaleAnnotations(
    Iterable<int> remoteIds, {
    required int serverInstanceId,
    required int userId,
    int? chapterId,
  }) async {
    await (delete(annotations)..where(
          (a) =>
              a.serverInstanceId.equals(serverInstanceId) &
              a.userId.equals(userId) &
              a.dirty.equals(false) &
              a.removed.equals(false) &
              a.remoteId.isNotNull() &
              a.remoteId.isIn(remoteIds).not() &
              (chapterId == null
                  ? const Constant(true)
                  : a.chapterId.equals(chapterId)),
        ))
        .go();
  }

  /// Merge remote annotation [entries] in one batch for the given scope.
  ///
  /// Entries matching dirty local rows are skipped.
  Future<void> mergeRemoteBatch(
    Iterable<AnnotationsCompanion> entries, {
    required int serverInstanceId,
    required int userId,
  }) async {
    final incoming = entries
        .map(
          (entry) => entry.copyWith(
            serverInstanceId: Value(serverInstanceId),
            userId: Value(userId),
          ),
        )
        .toList();
    if (incoming.isEmpty) return;

    final remoteIds = incoming
        .map((entry) => entry.remoteId.present ? entry.remoteId.value : null)
        .whereType<int>()
        .toSet();
    if (remoteIds.isEmpty) return;

    await transaction(() async {
      final local =
          await (select(annotations)..where(
                (a) =>
                    a.serverInstanceId.equals(serverInstanceId) &
                    a.userId.equals(userId) &
                    a.remoteId.isIn(remoteIds),
              ))
              .get();
      final dirtyRemoteIds = local
          .where((annotation) => annotation.dirty)
          .map((annotation) => annotation.remoteId)
          .whereType<int>()
          .toSet();
      final toUpsert = incoming.where((entry) {
        final remoteId = entry.remoteId.present ? entry.remoteId.value : null;
        return remoteId == null || !dirtyRemoteIds.contains(remoteId);
      }).toList();

      if (toUpsert.isEmpty) return;

      await batch((batch) {
        for (final entry in toUpsert) {
          batch.insert(
            annotations,
            entry,
            onConflict: DoUpdate(
              (_) => entry,
              target: [
                annotations.userId,
                annotations.serverInstanceId,
                annotations.remoteId,
              ],
              where: (_) => annotations.dirty.equals(false),
            ),
          );
        }
      });
    });
  }

  /// Add or update an annotation entry, matching by local id or remote id
  /// within the given scope.
  Future<Annotation> upsert(
    AnnotationsCompanion entry, {
    required int serverInstanceId,
    required int userId,
  }) {
    final scoped = entry.copyWith(
      serverInstanceId: Value(serverInstanceId),
      userId: Value(userId),
    );
    return transaction(() async {
      Annotation? existing;
      if (scoped.id.present) {
        existing = await getAnnotation(
          scoped.id.value,
          serverInstanceId: serverInstanceId,
          userId: userId,
        );
      }
      if (existing == null &&
          scoped.remoteId.present &&
          scoped.remoteId.value != null) {
        existing = await getAnnotationByRemoteId(
          scoped.remoteId.value!,
          serverInstanceId: serverInstanceId,
          userId: userId,
        );
      }

      final id = existing?.id;
      if (id != null) {
        final rows =
            await (update(annotations)..where(
                  (a) =>
                      a.id.equals(id) &
                      a.serverInstanceId.equals(serverInstanceId) &
                      a.userId.equals(userId),
                ))
                .writeReturning(scoped.copyWith(id: Value(id)));
        return rows.single;
      }

      return into(annotations)
          .insertReturning(scoped.copyWith(id: const Value.absent()));
    });
  }
}
