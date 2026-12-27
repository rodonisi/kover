import 'package:flutter_test/flutter_test.dart';
import 'package:kover/models/server_registry.dart';
import 'package:kover/sync/background.dart';

void main() {
  final now = DateTime.utc(2026);
  ServerRecord server(int id) => ServerRecord(
    id: id,
    url: 'https://server$id.example',
    createdAt: now,
    lastModified: now,
  );
  AccountRecord account(int id, int serverId, {String apiKey = 'key'}) =>
      AccountRecord(
        id: id,
        serverInstanceId: serverId,
        remoteUserId: 42,
        username: 'user$id',
        apiKey: apiKey,
        createdAt: now,
        lastModified: now,
      );

  test('syncs only the selected active account', () async {
    final synced = <(int, int)>[];
    final registry = ServerRegistryState(
      servers: {1: server(1), 2: server(2)},
      accounts: {
        10: account(10, 1),
        20: account(20, 2),
      },
      selectedAccountId: 20,
      lastAccountIdByServer: {1: 10, 2: 20},
      nextServerId: 3,
      nextAccountId: 21,
    );

    final result = await runBackgroundSync(
      readRegistry: () async => registry,
      runSync: (server, account) async {
        synced.add((server.id, account.id));
      },
    );

    expect(result, isTrue);
    expect(synced, [(2, 20)]);
  });

  test('does not sync when no account is selected', () async {
    var synced = false;
    final result = await runBackgroundSync(
      readRegistry: () async => ServerRegistryState(
        servers: {1: server(1)},
        accounts: {10: account(10, 1)},
      ),
      runSync: (server, account) async {
        synced = true;
      },
    );

    expect(result, isFalse);
    expect(synced, isFalse);
  });

  test('does not sync when the active account has no API key', () async {
    var synced = false;
    final result = await runBackgroundSync(
      readRegistry: () async => ServerRegistryState(
        servers: {1: server(1)},
        accounts: {10: account(10, 1, apiKey: '')},
        selectedAccountId: 10,
      ),
      runSync: (server, account) async {
        synced = true;
      },
    );

    expect(result, isFalse);
    expect(synced, isFalse);
  });

  test('returns false when the background sync fails', () async {
    final result = await runBackgroundSync(
      readRegistry: () async => ServerRegistryState(
        servers: {1: server(1)},
        accounts: {10: account(10, 1)},
        selectedAccountId: 10,
      ),
      runSync: (server, account) async {
        throw StateError('network failed');
      },
    );

    expect(result, isFalse);
  });

  test('stops phases when the active account scope changes', () async {
    var active = true;
    var calls = 0;
    final completed = await runActiveAccountPhases(
      isStillActive: () async => active,
      phases: [
        () async {
          calls++;
        },
        () async {
          calls++;
          active = false;
        },
        () async {
          calls++;
        },
      ],
    );

    expect(completed, isFalse);
    expect(calls, 2);
  });

  test('does not start sync when scope is already inactive', () async {
    var synced = false;
    final result = await runBackgroundSync(
      readRegistry: () async => ServerRegistryState(
        servers: {1: server(1)},
        accounts: {10: account(10, 1)},
        selectedAccountId: 10,
      ),
      isStillActive: (server, account) async => false,
      runSync: (server, account) async {
        synced = true;
      },
    );

    expect(result, isFalse);
    expect(synced, isFalse);
  });
}
