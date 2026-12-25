import 'dart:convert';

import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:hooks_riverpod/experimental/persist.dart';
import 'package:kover/riverpod/providers/auth.dart';
import 'package:kover/riverpod/repository/secure_storage.dart';
import 'package:riverpod_annotation/experimental/json_persist.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'credentials.freezed.dart';
part 'credentials.g.dart';

@freezed
sealed class CredentialsState with _$CredentialsState {
  const factory CredentialsState({
    String? url,
    String? apiKey,
    @Default(false) bool ignoreCertificateValidation,
    @Default({}) Map<String, String> customHeaders,
    @Default(false) bool seeded,
  }) = _CredentialsState;

  factory CredentialsState.fromJson(Map<String, Object?> json) =>
      _$CredentialsStateFromJson(json);
}

@Riverpod(keepAlive: true)
@JsonPersist()
class Credentials extends _$Credentials {
  static const String persistKey = 'credentials';

  @override
  Future<CredentialsState> build() async {
    final storage = ref.watch(secureStorageProvider);
    final seeded = await _isSeeded(storage);

    await persist(
      storage,
      key: persistKey,
      options: seeded
          ? const StorageOptions()
          : const StorageOptions(
              cacheTime: StorageCacheTime.unsafe_forever,
            ),
    ).future;

    return state.value ?? const CredentialsState();
  }

  /// Mark the legacy credentials as seeded into the new auth provider.
  ///
  /// Persists the entry with the default cache expiration so it is cleaned up
  /// after the migration has completed.
  Future<void> markSeeded() async {
    final current = await future;
    if (current.seeded) return;

    final storage = ref.read(secureStorageProvider);
    final seeded = current.copyWith(seeded: true);
    await storage.write(
      persistKey,
      jsonEncode(seeded.toJson()),
      const StorageOptions(),
    );

    ref.invalidateSelf();
    await future;
  }

  Future<bool> _isSeeded(Storage<String, String> storage) async {
    final entry = await storage.read(persistKey);
    if (entry == null) return false;

    try {
      final decoded = jsonDecode(entry.data);
      return decoded is Map && decoded['seeded'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> updateCredentials({
    required String url,
    required String apiKey,
  }) async {
    final current = await future;

    state = .data(current.copyWith(url: url, apiKey: apiKey));
  }

  Future<void> updateIgnoreCertificateValidation(bool value) async {
    final current = await future;

    state = .data(current.copyWith(ignoreCertificateValidation: value));
  }

  Future<void> addHeader(String key, String value) async {
    final trimmedKey = key.trim();
    final trimmedValue = value.trim();
    if (trimmedKey.isEmpty || trimmedValue.isEmpty) return;

    final current = await future;

    final updatedHeaders = {
      ...current.customHeaders,
      trimmedKey: trimmedValue,
    };
    state = .data(current.copyWith(customHeaders: updatedHeaders));
  }

  Future<void> removeHeader(String key) async {
    final current = await future;

    final updatedHeaders = Map<String, String>.from(current.customHeaders)
      ..remove(key);
    state = .data(current.copyWith(customHeaders: updatedHeaders));
  }

  Future<void> removeAllHeaders() async {
    final current = await future;

    state = .data(current.copyWith(customHeaders: {}));
  }
}

@Riverpod(keepAlive: true)
String? apiKey(Ref ref) {
  final settings = ref.watch(credentialsProvider).value;
  return settings?.apiKey;
}

enum LoginStatus {
  noCredentials,
  loading,
  loggedIn,
  invalidCredentials,
  certificateError,
  error,
}

@riverpod
LoginStatus loginStatus(Ref ref) {
  final settings = ref.watch(credentialsProvider);
  final user = ref.watch(currentUserProvider);

  if (settings.isLoading) return .loading;

  if (settings.hasError) return .error;

  final settingsState = settings.value!;
  if ((settingsState.url?.isEmpty ?? true) ||
      (settingsState.apiKey?.isEmpty ?? true)) {
    return .noCredentials;
  }

  if (user.isLoading) return .loading;

  if (user.hasError) {
    if (user.error is InvalidCredentialsException) {
      return .invalidCredentials;
    }
    if (user.error is CertificateValidationException) {
      return .certificateError;
    }
    return .error;
  }

  return .loggedIn;
}
