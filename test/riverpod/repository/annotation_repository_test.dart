import 'package:flutter_test/flutter_test.dart';
import 'package:kover/api/openapi.swagger.dart' as api;
import 'package:kover/database/app_database.dart';
import 'package:kover/database/dao/annotation_dao.dart';
import 'package:kover/database/dao/chapters_dao.dart';
import 'package:kover/riverpod/repository/annotation_repository.dart';
import 'package:kover/sync/annotation_sync_operations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

@GenerateNiceMocks([
  MockSpec<AppDatabase>(),
  MockSpec<AnnotationDao>(),
  MockSpec<ChaptersDao>(),
  MockSpec<AnnotationSyncOperations>(),
])
import 'annotation_repository_test.mocks.dart';

void main() {
  const server = 1;
  const user = 1;
  late MockAppDatabase mockDb;
  late MockAnnotationDao mockDao;
  late MockChaptersDao mockChapterDao;
  late MockAnnotationSyncOperations mockClient;
  late AnnotationRepository repo;

  setUp(() {
    mockDb = MockAppDatabase();
    mockDao = MockAnnotationDao();
    mockChapterDao = MockChaptersDao();
    mockClient = MockAnnotationSyncOperations();
    when(mockDb.annotationDao).thenReturn(mockDao);
    when(mockDb.chaptersDao).thenReturn(mockChapterDao);
    repo = AnnotationRepository(
      mockDb,
      mockClient,
      serverInstanceId: server,
      userId: user,
    );
  });

  Annotation storedAnnotation({
    int id = 1,
    int? serverId,
    int chapterId = 1,
    bool dirty = false,
    bool removed = false,
    DateTime? lastModified,
  }) {
    final created = DateTime.utc(2026);
    return Annotation(
      id: id,
      userId: user,
      serverInstanceId: server,
      remoteId: serverId,
      seriesId: 1,
      volumeId: 1,
      chapterId: chapterId,
      libraryId: 1,
      ownerUserId: 1,
      xPath: '/p[1]',
      endingXPath: '/p[1]',
      selectedText: 'text',
      comment: '{}',
      containsSpoiler: false,
      pageNumber: 1,
      selectedSlotIndex: 0,
      likes: const [],
      created: created,
      lastModified: lastModified ?? created,
      dirty: dirty,
      removed: removed,
    );
  }

  api.AnnotationDto remoteAnnotation({
    int id = 9,
    int chapterId = 1,
    String? xPath = '/p[1]',
    String? endingXPath,
    String? selectedText = 'text',
    DateTime? createdUtc,
    DateTime? lastModifiedUtc,
  }) {
    final timestamp = DateTime.utc(2026);
    return api.AnnotationDto(
      id: id,
      xPath: xPath,
      endingXPath: endingXPath,
      selectedText: selectedText,
      pageNumber: 1,
      selectedSlotIndex: 0,
      chapterId: chapterId,
      volumeId: 1,
      seriesId: 1,
      libraryId: 1,
      ownerUserId: 1,
      createdUtc: createdUtc ?? timestamp,
      lastModifiedUtc: lastModifiedUtc ?? timestamp,
    );
  }

  test('addAnnotation pushes a create and stores the server row', () async {
    final stored = storedAnnotation(dirty: true);
    when(mockDao.upsert(any, serverInstanceId: server, userId: user))
        .thenAnswer((_) async => stored);
    when(mockClient.create(any)).thenAnswer((_) async => remoteAnnotation());

    await repo.addAnnotation(
      seriesId: 1,
      volumeId: 1,
      chapterId: 1,
      libraryId: 1,
      ownerUserId: 1,
      xPath: '/p[1]',
      endingXPath: '/p[1]',
      selectedText: 'text',
      comment: '{}',
      pageNumber: 1,
    );

    verify(mockClient.create(any)).called(1);
    final captured = verify(
      mockDao.upsert(captureAny, serverInstanceId: server, userId: user),
    ).captured;
    expect(captured, hasLength(2));
    final merged = captured.last as AnnotationsCompanion;
    expect(merged.remoteId.value, 9);
    expect(merged.dirty.value, isFalse);
    expect(merged.removed.value, isFalse);
  });

  test('addAnnotation keeps the row dirty when push fails', () async {
    final stored = storedAnnotation(dirty: true);
    when(mockDao.upsert(any, serverInstanceId: server, userId: user))
        .thenAnswer((_) async => stored);
    when(mockClient.create(any)).thenThrow(Exception('offline'));

    await repo.addAnnotation(
      seriesId: 1,
      volumeId: 1,
      chapterId: 1,
      libraryId: 1,
      ownerUserId: 1,
      xPath: '/p[1]',
      endingXPath: '/p[1]',
      selectedText: 'text',
      comment: '{}',
      pageNumber: 1,
    );

    verify(mockDao.upsert(any, serverInstanceId: server, userId: user))
        .called(1);
  });

  test(
    'addAnnotation keeps the row dirty when server returns an invalid dto',
    () async {
      final stored = storedAnnotation(dirty: true);
      when(mockDao.upsert(any, serverInstanceId: server, userId: user))
          .thenAnswer((_) async => stored);
      when(mockClient.create(any)).thenAnswer(
        (_) async => remoteAnnotation(xPath: '   '),
      );

      await repo.addAnnotation(
        seriesId: 1,
        volumeId: 1,
        chapterId: 1,
        libraryId: 1,
        ownerUserId: 1,
        xPath: '/p[1]',
        endingXPath: '/p[1]',
        selectedText: 'text',
        comment: '{}',
        pageNumber: 1,
      );

      final writes = verify(
        mockDao.upsert(captureAny, serverInstanceId: server, userId: user),
      ).captured;
      expect(writes, hasLength(2));
      final retry = writes.last as AnnotationsCompanion;
      expect(retry.remoteId.value, 9);
      expect(retry.dirty.present, isFalse);
    },
  );

  test('removeAnnotation tombstones and clears a never-synced row', () async {
    when(
      mockDao.markRemoved(
        1,
        serverInstanceId: server,
        userId: user,
        ownerUserId: 1,
      ),
    ).thenAnswer(
      (_) async => storedAnnotation(dirty: true, removed: true),
    );

    await repo.removeAnnotation(1, ownerUserId: 1);

    verify(
      mockDao.markRemoved(
        1,
        serverInstanceId: server,
        userId: user,
        ownerUserId: 1,
      ),
    ).called(1);
    verifyNever(
      mockDao.getAnnotation(any, serverInstanceId: server, userId: user),
    );
    verify(mockDao.deleteByIds([1], serverInstanceId: server, userId: user))
        .called(1);
    verifyNever(mockClient.remove(any));
  });

  test('removeAnnotation tombstones a synced row and pushes', () async {
    when(
      mockDao.markRemoved(
        1,
        serverInstanceId: server,
        userId: user,
        ownerUserId: 1,
      ),
    ).thenAnswer(
      (_) async => storedAnnotation(
        serverId: 9,
        dirty: true,
        removed: true,
      ),
    );
    when(mockClient.remove(any)).thenAnswer((_) async {});

    await repo.removeAnnotation(1, ownerUserId: 1);

    verify(
      mockDao.markRemoved(
        1,
        serverInstanceId: server,
        userId: user,
        ownerUserId: 1,
      ),
    ).called(1);
    verifyNever(
      mockDao.getAnnotation(any, serverInstanceId: server, userId: user),
    );
    verify(mockClient.remove(9)).called(1);
    verify(mockDao.deleteByIds([1], serverInstanceId: server, userId: user))
        .called(1);
  });

  test('updateAnnotation ignores rows owned by another user', () async {
    when(mockDao.getAnnotation(1, serverInstanceId: server, userId: user))
        .thenAnswer(
          (_) async => storedAnnotation(serverId: 9),
        );

    await repo.updateAnnotation(
      id: 1,
      ownerUserId: 2,
      comment: 'hijack',
      commentHtml: '<p>hijack</p>',
      containsSpoiler: false,
      selectedSlotIndex: 0,
    );

    verifyNever(mockDao.upsert(any, serverInstanceId: server, userId: user));
    verifyNever(mockClient.update(any));
  });

  test('removeAnnotation ignores rows owned by another user', () async {
    when(
      mockDao.markRemoved(
        1,
        serverInstanceId: server,
        userId: user,
        ownerUserId: 2,
      ),
    ).thenAnswer((_) async => null);

    await repo.removeAnnotation(1, ownerUserId: 2);

    verify(
      mockDao.markRemoved(
        1,
        serverInstanceId: server,
        userId: user,
        ownerUserId: 2,
      ),
    ).called(1);
    verifyNever(
      mockDao.getAnnotation(any, serverInstanceId: server, userId: user),
    );
    verifyNever(
      mockDao.deleteByIds(
        any,
        serverInstanceId: anyNamed('serverInstanceId'),
        userId: anyNamed('userId'),
      ),
    );
    verifyNever(mockClient.remove(any));
  });

  test('updateAnnotation pushes an update and marks the row clean', () async {
    final existing = storedAnnotation(serverId: 9);
    final updated = storedAnnotation(serverId: 9, dirty: true);
    when(mockDao.getAnnotation(1, serverInstanceId: server, userId: user))
        .thenAnswer((_) async => existing);
    when(mockDao.upsert(any, serverInstanceId: server, userId: user))
        .thenAnswer((_) async => updated);
    when(mockClient.update(any)).thenAnswer(
      (_) async => remoteAnnotation(id: 9),
    );

    await repo.updateAnnotation(
      id: 1,
      ownerUserId: 1,
      comment: 'updated',
      commentHtml: '<p>updated</p>',
      containsSpoiler: false,
      selectedSlotIndex: 0,
    );

    verify(mockClient.update(any)).called(1);
    final captured = verify(
      mockDao.upsert(captureAny, serverInstanceId: server, userId: user),
    ).captured;
    expect(captured, hasLength(2));
    final merged = captured.last as AnnotationsCompanion;
    expect(merged.dirty.value, isFalse);
  });

  test('updateAnnotation leaves the row dirty when push fails', () async {
    final existing = storedAnnotation(serverId: 9);
    final updated = storedAnnotation(serverId: 9, dirty: true);
    when(mockDao.getAnnotation(1, serverInstanceId: server, userId: user))
        .thenAnswer((_) async => existing);
    when(mockDao.upsert(any, serverInstanceId: server, userId: user))
        .thenAnswer((_) async => updated);
    when(mockClient.update(any)).thenThrow(Exception('offline'));

    await repo.updateAnnotation(
      id: 1,
      ownerUserId: 1,
      comment: 'updated',
      commentHtml: '<p>updated</p>',
      containsSpoiler: false,
      selectedSlotIndex: 0,
    );

    verify(mockDao.upsert(any, serverInstanceId: server, userId: user))
        .called(1);
  });

  test('removeAnnotation keeps the tombstone when push fails', () async {
    when(
      mockDao.markRemoved(
        1,
        serverInstanceId: server,
        userId: user,
        ownerUserId: 1,
      ),
    ).thenAnswer(
      (_) async => storedAnnotation(
        serverId: 9,
        dirty: true,
        removed: true,
      ),
    );
    when(mockClient.remove(9)).thenThrow(Exception('offline'));

    await repo.removeAnnotation(1, ownerUserId: 1);

    verify(
      mockDao.markRemoved(
        1,
        serverInstanceId: server,
        userId: user,
        ownerUserId: 1,
      ),
    ).called(1);
    verifyNever(
      mockDao.deleteByIds(
        any,
        serverInstanceId: anyNamed('serverInstanceId'),
        userId: anyNamed('userId'),
      ),
    );
  });

  test('mergeAnnotations creates, updates and deletes dirty rows', () async {
    final create = storedAnnotation(id: 1, dirty: true);
    final update = storedAnnotation(id: 2, serverId: 5, dirty: true);
    final remove = storedAnnotation(
      id: 3,
      serverId: 6,
      dirty: true,
      removed: true,
    );
    when(mockDao.getDirtyAnnotations(serverInstanceId: server, userId: user))
        .thenAnswer(
          (_) async => [create, update, remove],
        );
    when(mockDao.upsert(any, serverInstanceId: server, userId: user))
        .thenAnswer((_) async => create);
    when(mockClient.create(any)).thenAnswer(
      (_) async => remoteAnnotation(id: 10),
    );
    when(mockClient.update(any)).thenAnswer(
      (_) async => remoteAnnotation(id: 5),
    );
    when(mockClient.remove(any)).thenAnswer((_) async {});

    await repo.mergeAnnotations();

    verify(mockClient.create(any)).called(1);
    verify(mockClient.update(any)).called(1);
    verify(mockClient.remove(6)).called(1);
    verify(
      mockDao.deleteByIds([3], serverInstanceId: server, userId: user),
    ).called(1);
  });

  test('refreshAllAnnotations delegates stale deletion to the dao', () async {
    when(mockClient.getAllAnnotations()).thenAnswer(
      (_) async => [remoteAnnotation(id: 1)],
    );
    when(
      mockChapterDao.getExistingChapterIds(
        serverInstanceId: server,
        userId: user,
      ),
    ).thenAnswer((_) async => {1});
    when(
      mockDao.mergeRemoteBatch(
        any,
        serverInstanceId: server,
        userId: user,
      ),
    ).thenAnswer((_) async {});

    await repo.refreshAllAnnotations();

    verify(
      mockDao.mergeRemoteBatch(
        any,
        serverInstanceId: server,
        userId: user,
      ),
    ).called(1);
    verifyNever(mockDao.upsert(any, serverInstanceId: server, userId: user));
    verify(
      mockDao.deleteStaleAnnotations(
        argThat(contains(1)),
        serverInstanceId: server,
        userId: user,
        chapterId: anyNamed('chapterId'),
      ),
    ).called(1);
    verifyNever(
      mockDao.deleteByIds(
        any,
        serverInstanceId: anyNamed('serverInstanceId'),
        userId: anyNamed('userId'),
      ),
    );
  });

  test('refreshAllAnnotations skips unknown chapters', () async {
    when(mockClient.getAllAnnotations()).thenAnswer(
      (_) async => [remoteAnnotation(id: 9, chapterId: 2)],
    );
    when(
      mockChapterDao.getExistingChapterIds(
        serverInstanceId: server,
        userId: user,
      ),
    ).thenAnswer((_) async => {1});

    await repo.refreshAllAnnotations();

    verify(
      mockDao.mergeRemoteBatch(
        argThat(isEmpty),
        serverInstanceId: server,
        userId: user,
      ),
    ).called(1);
    verifyNever(mockDao.upsert(any, serverInstanceId: server, userId: user));
  });

  test('refreshAllAnnotations ignores unrenderable remote rows', () async {
    when(mockClient.getAllAnnotations()).thenAnswer(
      (_) async => [
        remoteAnnotation(id: 1, xPath: '  '),
        remoteAnnotation(id: 2, selectedText: ''),
        remoteAnnotation(id: 3),
      ],
    );
    when(
      mockChapterDao.getExistingChapterIds(
        serverInstanceId: server,
        userId: user,
      ),
    ).thenAnswer((_) async => {1});
    when(
      mockDao.mergeRemoteBatch(
        any,
        serverInstanceId: server,
        userId: user,
      ),
    ).thenAnswer((_) async {});

    await repo.refreshAllAnnotations();

    final merged =
        verify(
              mockDao.mergeRemoteBatch(
                captureAny,
                serverInstanceId: server,
                userId: user,
              ),
            ).captured.single
            as Iterable<AnnotationsCompanion>;
    expect(merged.map((entry) => entry.remoteId.value), [3]);
    verify(
      mockDao.deleteStaleAnnotations(
        {3},
        serverInstanceId: server,
        userId: user,
        chapterId: anyNamed('chapterId'),
      ),
    ).called(1);
  });

  test(
    'refreshChapterAnnotations scopes reconciliation to the chapter',
    () async {
      when(mockClient.getChapterAnnotations(2)).thenAnswer((_) async => []);
      when(
        mockChapterDao.getExistingChapterIds(
          serverInstanceId: server,
          userId: user,
        ),
      ).thenAnswer((_) async => {2});

      await repo.refreshChapterAnnotations(chapterId: 2);

      verify(mockClient.getChapterAnnotations(2)).called(1);
      verify(
        mockDao.mergeRemoteBatch(
          argThat(isEmpty),
          serverInstanceId: server,
          userId: user,
        ),
      ).called(1);
      verify(
        mockDao.deleteStaleAnnotations(
          argThat(isEmpty),
          serverInstanceId: server,
          userId: user,
          chapterId: 2,
        ),
      ).called(1);
      verifyNever(
        mockDao.deleteByIds(
          any,
          serverInstanceId: anyNamed('serverInstanceId'),
          userId: anyNamed('userId'),
        ),
      );
    },
  );

  test(
    'replaceHighlightSlots maps colors and skips missing slot numbers',
    () async {
      when(
        mockDao.replaceHighlightSlots(userId: user, slots: anyNamed('slots')),
      ).thenAnswer((_) async {});

      await repo.replaceHighlightSlots([
        const api.HighlightSlot(id: 1),
        const api.HighlightSlot(
          id: 2,
          slotNumber: 0,
          color: api.RgbaColor(r: 10, g: 20, b: 30, a: 0.75),
        ),
      ]);

      final captured =
          verify(
                mockDao.replaceHighlightSlots(
                  userId: user,
                  slots: captureAnyNamed('slots'),
                ),
              ).captured.single
              as Iterable<HighlightSlotsCompanion>;
      final slots = captured.toList();

      expect(slots, hasLength(1));
      expect(slots.single.slotNumber.value, 0);
      expect(slots.single.red.value, 10);
      expect(slots.single.green.value, 20);
      expect(slots.single.blue.value, 30);
      expect(slots.single.alpha.value, 0.75);
    },
  );

  test('watchAnnotation maps stored rows and nulls', () async {
    final stored = storedAnnotation();
    when(mockDao.watchAnnotation(1, serverInstanceId: server, userId: user))
        .thenAnswer(
          (_) => Stream.fromIterable([stored, null]),
        );

    final values = await repo.watchAnnotation(id: 1).toList();

    expect(values.first?.id, stored.id);
    expect(values.last, isNull);
  });

  test('watchHighlightSlots maps stored rows', () async {
    const stored = HighlightSlot(
      userId: user,
      slotNumber: 2,
      red: 10,
      green: 20,
      blue: 30,
      alpha: 0.5,
    );
    when(
      mockDao.watchHighlightSlots(userId: user),
    ).thenAnswer((_) => Stream.value(const [stored]));

    final slots = await repo.watchHighlightSlots().first;

    expect(slots.single.slotNumber, 2);
    expect(slots.single.color, const Color(0x800A141E));
  });
}
