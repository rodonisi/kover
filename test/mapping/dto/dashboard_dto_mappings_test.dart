import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/api/openapi.enums.swagger.dart' as enums;
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/mapping/dto/dashboard_dto_mappings.dart';
import 'package:kover/models/enums/dashboard_stream_type.dart';

void main() {
  DashboardStreamDto dto({
    int? smartFilterId,
    enums.DashboardStreamType? type,
  }) {
    return DashboardStreamDto(
      id: 4,
      order: 0,
      visible: true,
      smartFilterId: smartFilterId,
      streamType: type ?? enums.DashboardStreamType.ondeck,
    );
  }

  group('DashboardStreamDtoMappings', () {
    test('drops the smart filter id sentinel', () {
      expect(
        dto(smartFilterId: 0).toDashboardCompanion().smartFilterId.present,
        isFalse,
      );
      expect(dto().toDashboardCompanion().smartFilterId.present, isFalse);
    });

    test('keeps a real smart filter id', () {
      final companion = dto(
        smartFilterId: 7,
        type: enums.DashboardStreamType.smartfilter,
      ).toDashboardCompanion();

      expect(companion.smartFilterId, const Value(7));
      expect(companion.type.value, DashboardSectionType.smartFilter);
    });
  });
}
