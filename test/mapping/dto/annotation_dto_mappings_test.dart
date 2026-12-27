import 'package:flutter_test/flutter_test.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/mapping/dto/annotation_dto_mappings.dart';

void main() {
  const serverInstanceId = 1;
  const userId = 2;
  final created = DateTime.utc(2026, 1, 2, 12);
  final modified = DateTime.utc(2026, 1, 3, 13);

  AnnotationDto dto({
    int? id = 9,
    String? xPath = '//div/p[1]',
    String? endingXPath = '//div/p[2]',
    String? selectedText = 'quoted text',
    int? pageNumber = 4,
    int? selectedSlotIndex = 1,
    bool? containsSpoiler = true,
    DateTime? createdUtc,
    DateTime? lastModifiedUtc,
    bool omitCreated = false,
    bool omitLastModified = false,
  }) {
    return AnnotationDto(
      id: id,
      xPath: xPath,
      endingXPath: endingXPath,
      selectedText: selectedText,
      pageNumber: pageNumber,
      selectedSlotIndex: selectedSlotIndex,
      containsSpoiler: containsSpoiler,
      chapterId: 1,
      volumeId: 2,
      seriesId: 3,
      libraryId: 4,
      ownerUserId: 5,
      createdUtc: omitCreated ? null : (createdUtc ?? created),
      lastModifiedUtc: omitLastModified ? null : (lastModifiedUtc ?? modified),
    );
  }

  group('AnnotationDtoMappings.toAnnotationCompanion', () {
    test('maps a valid remote dto', () {
      final companion = dto().toAnnotationCompanion(
        serverInstanceId: serverInstanceId,
        userId: userId,
      );

      expect(companion, isNotNull);
      expect(companion!.remoteId.value, 9);
      expect(companion.serverInstanceId.value, serverInstanceId);
      expect(companion.userId.value, userId);
      expect(companion.xPath.value, '//div/p[1]');
      expect(companion.endingXPath.value, '//div/p[2]');
      expect(companion.selectedText.value, 'quoted text');
      expect(companion.comment.value, '{}');
      expect(companion.pageNumber.value, 4);
      expect(companion.selectedSlotIndex.value, 1);
      expect(companion.containsSpoiler.value, isTrue);
      expect(companion.ownerUserId.value, 5);
      expect(companion.chapterId.value, 1);
      expect(companion.created.value, created);
      expect(companion.lastModified.value, modified);
    });

    for (final endingXPath in [null, '', '   ']) {
      test('falls back to xPath when endingXPath is "$endingXPath"', () {
        final companion = dto(endingXPath: endingXPath).toAnnotationCompanion(
          serverInstanceId: serverInstanceId,
          userId: userId,
        );

        expect(companion, isNotNull);
        expect(companion!.endingXPath.value, '//div/p[1]');
      });
    }

    test('falls back to created when lastModifiedUtc is null', () {
      final companion = dto(omitLastModified: true).toAnnotationCompanion(
        serverInstanceId: serverInstanceId,
        userId: userId,
      );

      expect(companion, isNotNull);
      expect(companion!.lastModified.value, created);
    });

    test('defaults containsSpoiler to false when null', () {
      final companion = dto(containsSpoiler: null).toAnnotationCompanion(
        serverInstanceId: serverInstanceId,
        userId: userId,
      );

      expect(companion, isNotNull);
      expect(companion!.containsSpoiler.value, isFalse);
    });

    test('requires a server or local id', () {
      final remote = dto(id: null);

      expect(
        remote.toAnnotationCompanion(
          serverInstanceId: serverInstanceId,
          userId: userId,
        ),
        isNull,
      );

      final local = remote.toAnnotationCompanion(
        localId: 1,
        serverInstanceId: serverInstanceId,
        userId: userId,
      );
      expect(local, isNotNull);
      expect(local!.id.value, 1);
      expect(local.remoteId.present, isFalse);
    });

    for (final xPath in [null, '', '   ']) {
      test('returns null when xPath is "$xPath"', () {
        expect(
          dto(xPath: xPath).toAnnotationCompanion(
            serverInstanceId: serverInstanceId,
            userId: userId,
          ),
          isNull,
        );
      });
    }

    for (final selectedText in [null, '', '   ']) {
      test('returns null when selectedText is "$selectedText"', () {
        expect(
          dto(selectedText: selectedText).toAnnotationCompanion(
            serverInstanceId: serverInstanceId,
            userId: userId,
          ),
          isNull,
        );
      });
    }

    test('returns null when required scalar fields are missing', () {
      expect(
        dto(pageNumber: null).toAnnotationCompanion(
          serverInstanceId: serverInstanceId,
          userId: userId,
        ),
        isNull,
      );
      expect(
        dto(selectedSlotIndex: null).toAnnotationCompanion(
          serverInstanceId: serverInstanceId,
          userId: userId,
        ),
        isNull,
      );
      expect(
        dto(omitCreated: true).toAnnotationCompanion(
          serverInstanceId: serverInstanceId,
          userId: userId,
        ),
        isNull,
      );
    });
  });
}
