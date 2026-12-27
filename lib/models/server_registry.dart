import 'package:freezed_annotation/freezed_annotation.dart';

part 'server_registry.freezed.dart';
part 'server_registry.g.dart';

/// Secure storage key holding the serialized server/account registry.
const serverRegistryStorageKey = 'server_registry';

@freezed
sealed class ServerRecord with _$ServerRecord {
  const factory ServerRecord({
    required int id,
    String? name,
    required String url,
    @Default({}) Map<String, String> customHeaders,
    @Default(false) bool ignoreCertificateValidation,
    required DateTime createdAt,
    required DateTime lastModified,
  }) = _ServerRecord;

  factory ServerRecord.fromJson(Map<String, dynamic> json) =>
      _$ServerRecordFromJson(json);
}

@freezed
sealed class AccountRecord with _$AccountRecord {
  const factory AccountRecord({
    required int id,
    required int serverInstanceId,
    required int remoteUserId,
    required String username,
    required String apiKey,
    required DateTime createdAt,
    required DateTime lastModified,
  }) = _AccountRecord;

  factory AccountRecord.fromJson(Map<String, dynamic> json) =>
      _$AccountRecordFromJson(json);
}

@freezed
sealed class ServerRegistryState with _$ServerRegistryState {
  const factory ServerRegistryState({
    @Default({}) Map<int, ServerRecord> servers,
    @Default({}) Map<int, AccountRecord> accounts,
    int? selectedAccountId,
    @Default({}) Map<int, int> lastAccountIdByServer,
    @Default(1) int nextServerId,
    @Default(1) int nextAccountId,
  }) = _ServerRegistryState;

  factory ServerRegistryState.fromJson(Map<String, dynamic> json) =>
      _$ServerRegistryStateFromJson(json);
}

extension ServerRecordX on ServerRecord {
  /// Display name, falling back to the server URL host.
  String get displayName {
    final name = this.name;
    if (name != null && name.isNotEmpty) return name;
    final uri = Uri.tryParse(url);
    return uri?.host.isNotEmpty == true ? uri!.host : url;
  }
}

extension ServerRegistryStateX on ServerRegistryState {
  /// Accounts belonging to [serverInstanceId] ordered by local id.
  List<AccountRecord> accountsForServer(int serverInstanceId) {
    return accounts.values
        .where((account) => account.serverInstanceId == serverInstanceId)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
  }

  AccountRecord? accountById(int? id) => id == null ? null : accounts[id];

  ServerRecord? serverOfAccount(AccountRecord? account) =>
      account == null ? null : servers[account.serverInstanceId];
}
