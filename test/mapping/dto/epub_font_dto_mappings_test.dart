import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/api/openapi.enums.swagger.dart' as enums;
import 'package:kover/api/openapi.swagger.dart' show EpubFontDto;
import 'package:kover/mapping/dto/epub_font_dto_mappings.dart';
import 'package:kover/models/enums/font_provider.dart';

void main() {
  EpubFontDto dto({
    int? id = 4,
    String? family = 'Inter',
    String? name = 'Inter',
    enums.FontProvider? provider = .system,
    String? fileName = 'inter.ttf',
    String? style = 'normal',
    String? weight = '400',
  }) {
    return EpubFontDto(
      id: id,
      family: family,
      name: name,
      provider: provider,
      fileName: fileName,
      style: style,
      weight: weight,
    );
  }

  group('EpubFontDtoMappings', () {
    test('maps every server font field', () {
      final source = dto();
      final companion = source.toServerFontsCompanion(serverInstanceId: 1)!;

      expect(companion.serverInstanceId, const Value(1));
      expect(companion.id, Value(source.id));
      expect(companion.family, Value(source.family));
      expect(companion.name, Value(source.name));
      expect(companion.provider.value, FontProvider.fromDto(source.provider!));
      expect(companion.fileName, Value(source.fileName));
      expect(companion.style, Value(source.style));
      expect(companion.weight, Value(source.weight));
    });

    test('falls back to name when family is null', () {
      final companion = dto(
        family: null,
        name: 'Legacy Font',
      ).toServerFontsCompanion(serverInstanceId: 1)!;

      expect(companion.family, const Value('Legacy Font'));
      expect(companion.name, const Value('Legacy Font'));
    });

    test('returns null when family and name are both null', () {
      expect(
        dto(
          family: null,
          name: null,
        ).toServerFontsCompanion(serverInstanceId: 1),
        isNull,
      );
    });

    test('returns null when id is null', () {
      expect(dto(id: null).toServerFontsCompanion(serverInstanceId: 1), isNull);
    });

    test('maps a null provider to unknown', () {
      final companion = dto(provider: null)
          .toServerFontsCompanion(serverInstanceId: 1)!;

      expect(companion.provider.value, FontProvider.unknown);
    });

    test('leaves optional fields absent when null', () {
      final companion = dto(
        name: null,
        fileName: null,
        style: null,
        weight: null,
      ).toServerFontsCompanion(serverInstanceId: 1)!;

      expect(companion.name.present, isFalse);
      expect(companion.fileName.present, isFalse);
      expect(companion.style.present, isFalse);
      expect(companion.weight.present, isFalse);
    });
  });
}
