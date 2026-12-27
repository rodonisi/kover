import 'dart:convert';

import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:kover/models/server_registry.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_engine.dart';
import 'package:kover/riverpod/repository/secure_storage.dart';
import 'package:kover/utils/logging.dart';
import 'package:kover/utils/safe_platform.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:workmanager/workmanager.dart';

const String _periodicTaskId = 'com.rodonisi.kover.periodic_task';

Future<bool> runBackgroundSync({
  required Future<ServerRegistryState?> Function() readRegistry,
  required Future<void> Function(ServerRecord server, AccountRecord account)
  runSync,
  Future<bool> Function(ServerRecord server, AccountRecord account)?
  isStillActive,
}) async {
  try {
    final registry = await readRegistry();
    final account = registry?.accounts[registry.selectedAccountId];
    final server = account == null
        ? null
        : registry?.servers[account.serverInstanceId];
    if (account == null || server == null || account.apiKey.isEmpty) {
      return false;
    }
    if (isStillActive != null && !await isStillActive(server, account)) {
      return false;
    }

    await runSync(server, account);
    if (isStillActive != null && !await isStillActive(server, account)) {
      return false;
    }
    return true;
  } catch (e, stacktrace) {
    log.error(
      'failed background fetch',
      error: e,
      stacktrace: stacktrace,
    );
    return false;
  }
}

/// Runs [phases] only while [isStillActive] reports the account/server scope
/// is still the selected active scope.
Future<bool> runActiveAccountPhases({
  required Future<bool> Function() isStillActive,
  required List<Future<void> Function()> phases,
}) async {
  for (final phase in phases) {
    if (!await isStillActive()) return false;
    await phase();
    if (!await isStillActive()) return false;
  }
  return isStillActive();
}

Future<String?> _readBackgroundRegistryRaw() async {
  final storage = const FlutterSecureStorage(
    iOptions: secureStorageIOSOptions,
  );
  return storage.read(key: serverRegistryStorageKey);
}

Future<ServerRegistryState?> _readSecureRegistry() async {
  final storageEntry = await _readBackgroundRegistryRaw();
  if (storageEntry == null) return null;

  final decoded = SecureStorageEntry.fromJson(jsonDecode(storageEntry));
  return ServerRegistryState.fromJson(
    Map<String, dynamic>.from(jsonDecode(decoded.value) as Map),
  );
}

/// Rechecks the persisted registry so background phases stop writing after
/// the active account/server changes or is removed. Foreground removal cannot
/// quiesce a separate background isolate mid-phase; scope is rechecked before
/// and after every phase.
Future<bool> _isActiveBackgroundScope(
  ServerRecord server,
  AccountRecord account,
) async {
  final current = await _readSecureRegistry();
  if (current == null) return false;
  if (current.selectedAccountId != account.id) return false;
  final selected = current.accounts[account.id];
  return selected != null &&
      selected.serverInstanceId == server.id &&
      selected.apiKey.isNotEmpty;
}

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((taskName, inputData) {
    return runBackgroundSync(
      readRegistry: _readSecureRegistry,
      isStillActive: _isActiveBackgroundScope,
      runSync: (server, account) async {
        final engine = SyncEngine.fromCredentials(
          url: server.url,
          apiKey: account.apiKey,
          customHeaders: server.customHeaders,
          ignoreCertificateValidation: server.ignoreCertificateValidation,
          serverInstanceId: server.id,
          userId: account.id,
          storageNamespace: StorageAdapter.serverNamespace(server.id),
        );
        try {
          await runActiveAccountPhases(
            isStillActive: () => _isActiveBackgroundScope(server, account),
            phases: [
              engine.syncLibraries,
              engine.syncAllSeries,
              engine.syncRecentlyUpdated,
              engine.syncRecentlyAdded,
              engine.syncMetadata,
              engine.syncSeriesDetails,
              engine.syncTocs,
              engine.syncProgress,
              engine.syncOnDeck,
              engine.syncWantToRead,
              engine.syncBookmarks,
              engine.syncAnnotations,
              engine.syncCollections,
              engine.syncReadingLists,
              engine.syncSmartFilters,
              engine.syncSidenav,
              engine.syncDashboard,
              engine.refreshServerSettings,
              engine.refreshServerFonts,
            ],
          );
        } finally {
          await engine.close();
        }
      },
    );
  });
}

Future<void> initializeBackgroundTask() async {
  if (SafePlatform.isIOS || SafePlatform.isAndroid) {
    await Workmanager().initialize(
      callbackDispatcher,
    );

    await Workmanager().registerPeriodicTask(
      _periodicTaskId,
      _periodicTaskId,
      frequency: 1.hours,
      flexInterval: 1.hours,
      initialDelay: 5.minutes,
      existingWorkPolicy: .keep,
      backoffPolicy: .exponential,
      constraints: Constraints(
        networkType: .connected,
        requiresBatteryNotLow: true,
      ),
    );
  }
}
