import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/mapping/dto/dashboard_dto_mappings.dart';
import 'package:kover/mapping/dto/library_dto_mappings.dart';
import 'package:kover/mapping/dto/sidenav_dto_mappings.dart';

class const LibrariesSyncOperations(
  final Openapi _client, {
  required final int _serverInstanceId,
  required final int _userId,
}) {
  /// Fetch all libraries
  Future<Iterable<LibrariesCompanion>> getLibraries() async {
    final res = await _client.apiLibraryLibrariesGet();

    if (!res.isSuccessful || res.body == null) {
      throw Exception('Failed to load libraries: ${res.error}');
    }

    return res.body!.map(
      (dto) => dto.toLibrariesCompanion(
        serverInstanceId: _serverInstanceId,
      ),
    );
  }

  Future<Iterable<SidenavCompanion>> getSidenav() async {
    final res = await _client.apiStreamSidenavGet();

    if (!res.isSuccessful || res.body == null) {
      throw Exception('Failed to load sidenav: ${res.error}');
    }

    return res.body!.map(
      (dto) => dto.toSidenavCompanion(
        serverInstanceId: _serverInstanceId,
        userId: _userId,
      ),
    );
  }

  /// Fetch the user's dashboard layout.
  Future<Iterable<DashboardCompanion>> getDashboard({
    Map<int, int> smartFilterIds = const {},
  }) async {
    final res = await _client.apiStreamDashboardGet();

    if (!res.isSuccessful || res.body == null) {
      throw Exception('Failed to load dashboard: ${res.error}');
    }

    return res.body!
        .where(
          (dto) =>
              dto.smartFilterId == null ||
              dto.smartFilterId! <= 0 ||
              smartFilterIds.containsKey(dto.smartFilterId),
        )
        .map(
          (dto) => dto.toDashboardCompanion(
            userId: _userId,
            smartFilterIds: smartFilterIds,
          ),
        );
  }
}
