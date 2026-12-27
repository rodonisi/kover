import 'package:drift/drift.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/database/app_database.dart';

extension PersonDtoMappings on PersonDto {
  PeopleCompanion toPeopleCompanion({required int serverInstanceId}) {
    return PeopleCompanion.insert(
      serverInstanceId: serverInstanceId,
      id: id!,
      name: name!,
      description: Value.absentIfNull(description),
      aliases: Value.absentIfNull(aliases),
    );
  }
}
