import 'package:kover/database/app_database.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/dashboard_section_model.dart';
import 'package:kover/models/library_model.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/repository/database.dart';
import 'package:kover/sync/libraries_sync_operations.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'libraries_repository.g.dart';

@Riverpod(keepAlive: true)
LibrariesRepository librariesRepository(Ref ref) {
  final db = ref.watch(databaseProvider);
  final restClient = ref.watch(restClientProvider);
  final serverInstanceId = ref.watch(activeServerInstanceIdProvider);
  final userId = ref.watch(activeLocalUserIdProvider);
  if (serverInstanceId == null || userId == null) {
    throw NoCredentialsException();
  }

  return LibrariesRepository(
    db: db,
    client: LibrariesSyncOperations(
      restClient,
      serverInstanceId: serverInstanceId,
      userId: userId,
    ),
    serverInstanceId: serverInstanceId,
    userId: userId,
  );
}

class const LibrariesRepository({
  required final AppDatabase _db,
  required final LibrariesSyncOperations _client,
  required final int _serverInstanceId,
  required final int _userId,
}) {
  /// Watch library [id]
  Stream<LibraryModel> watchLibrary(int id) {
    return _db.librariesDao
        .watchLibrary(
          id,
          serverInstanceId: _serverInstanceId,
          userId: _userId,
        )
        .map(LibraryModel.fromDatabaseModel);
  }

  /// Watch the list of all libraries
  Stream<List<LibraryModel>> watchLibraries() {
    return _db.librariesDao
        .watchLibraries(
          serverInstanceId: _serverInstanceId,
          userId: _userId,
        )
        .map(
          (entries) => entries.map(LibraryModel.fromDatabaseModel).toList(),
        );
  }

  /// Refresh all libraries
  Future<void> refreshLibraries() async {
    final libraries = await _client.getLibraries();
    await _db.librariesDao.upsertLibraries(
      libraries,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );
  }

  /// Refresh the sidenav ordering
  Future<void> refreshSidenav() async {
    final sidenav = await _client.getSidenav();
    await _db.librariesDao.upsertSidenav(
      sidenav,
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );
  }

  /// Refresh the dashboard ordering
  Future<void> refreshDashboard() async {
    final smartFilterIds = await _db.smartFiltersDao.getLocalIdsByRemoteIds(
      serverInstanceId: _serverInstanceId,
      userId: _userId,
    );
    final dashboard = await _client.getDashboard(
      smartFilterIds: smartFilterIds,
    );
    await _db.librariesDao.upsertDashboard(
      dashboard,
      userId: _userId,
    );
  }

  /// Watch all visible dashboard entries ordered by position.
  Stream<List<DashboardSectionModel>> watchDashboard() {
    return _db.librariesDao
        .watchDashboard(userId: _userId)
        .map(
          (entries) =>
              entries.map(DashboardSectionModel.fromDatabaseModel).toList(),
        );
  }
}
