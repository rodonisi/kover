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
        dto(smartFilterId: 0)
            .toDashboardCompanion(userId: 1)
            .smartFilterId
            .present,
        isFalse,
      );
      expect(
        dto().toDashboardCompanion(userId: 1).smartFilterId.present,
        isFalse,
      );
    });

    test('resolves a real remote smart filter id to its local id', () {
      final companion = dto(
        smartFilterId: 7,
        type: enums.DashboardStreamType.smartfilter,
      ).toDashboardCompanion(userId: 1, smartFilterIds: const {7: 11});

      expect(companion.smartFilterId, const Value(11));
      expect(companion.userId, const Value(1));
      expect(companion.type.value, DashboardSectionType.smartFilter);
    });
  });
}
