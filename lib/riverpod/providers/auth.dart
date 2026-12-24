import 'dart:async';
import 'dart:io';

import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:hooks_riverpod/experimental/persist.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/models/user_model.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/settings/credentials.dart';
import 'package:kover/riverpod/repository/annotation_repository.dart';
import 'package:kover/riverpod/repository/storage_repository.dart';
import 'package:kover/utils/logging.dart';
import 'package:riverpod_annotation/experimental/json_persist.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'auth.freezed.dart';
part 'auth.g.dart';

class NoCredentialsException implements Exception {}

class InvalidCredentialsException implements Exception {}

class CertificateValidationException(final Object cause) implements Exception {
  @override
  String toString() => 'Certificate validation failed: $cause';
}

bool isCertificateValidationError(Object? error) {
  if (error is CertificateValidationException || error is HandshakeException) {
    return true;
  }

  final message = error.toString().toLowerCase();
  return message.contains('certificate verify failed') ||
      message.contains('certificate validation failed') ||
      message.contains('cert_path_validator_exception');
}

Duration? _retry(int retryCount, Object error) {
  // Never retry missing or invalid credentials
  if (error is NoCredentialsException || error is InvalidCredentialsException) {
    return null;
  }

  // Never retry connectivity or TLS-certificate errors - fail fast.
  // A certificate validation failure cannot succeed without changing the
  // server certificate or the configured URL.
  if (error is SocketException ||
      error is TimeoutException ||
      isCertificateValidationError(error)) {
    return null;
  }

  // Retry other errors up to 3 times
  if (retryCount >= 3) return null;

  return Duration(milliseconds: 200 * (1 << retryCount));
}

@freezed
sealed class CredentialModel with _$CredentialModel {
  factory CredentialModel({
    required String apiKey,
  }) = _CredentialModel;

  factory fromJson(Map<String, dynamic> json) =>
      _$CredentialModelFromJson(json);
}

@freezed
sealed class AuthModel with _$AuthModel {
  factory AuthModel({
    required int currentUserId,
    @Default({}) Map<int, CredentialModel> userCredentials,
  }) = _AuthModel;

  factory fromJson(Map<String, dynamic> json) => _$AuthModelFromJson(json);
}

@Riverpod(retry: _retry, keepAlive: true)
@JsonPersist()
class CurrentUser extends _$CurrentUser {
  @override
  Future<UserModel> build() async {
    AuthModel(currentUserId: 0, userCredentials: {}).toJson();
    await persist(
      ref.watch(storageProvider.future),
      options: const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
    ).future;

    // Authentication also depends on transport options such as certificate
    // validation, not just the API key. Watching the complete credentials
    // state ensures saving any of these settings refreshes the connection.
    final credentials = ref.watch(credentialsProvider).value;
    final apiKey = credentials?.apiKey;
    if (apiKey == null || apiKey.isEmpty) throw NoCredentialsException();

    if (state.hasValue) {
      unawaited(_refreshUser());
      return state.requireValue;
    }

    return await _fetchUser();
  }

  Future<void> _refreshUser() async {
    try {
      final user = await _fetchUser();
      state = AsyncValue.data(user);
    } catch (error, stackTrace) {
      log.warning(
        'Failed to refresh user',
        attributes: {
          'error': error,
        },
      );

      // A refresh normally keeps the last known user visible if the network
      // or server is temporarily unavailable. A rejected TLS certificate or
      // invalid API key is actionable, though: surface it so the user can
      // correct their settings.
      if (isCertificateValidationError(error) ||
          error is InvalidCredentialsException) {
        state = AsyncValue.error(error, stackTrace);
      }
    }
  }

  Future<UserModel> _fetchUser() async {
    final client = ref.read(restClientProvider);
    try {
      final res = await client.apiAccountGet();

      if (res.statusCode == HttpStatus.unauthorized ||
          res.statusCode == HttpStatus.forbidden) {
        throw InvalidCredentialsException();
      }
      if (!res.isSuccessful || res.body == null) {
        throw switch (res.error) {
          final Exception error => error,
          final error => Exception('Failed to authenticate: $error'),
        };
      }
      final user = res.body!;
      await _storeHighlightSlots(user);
      return UserModel.fromUserDto(user);
    } catch (error) {
      if (error is CertificateValidationException) rethrow;
      if (isCertificateValidationError(error)) {
        throw CertificateValidationException(error);
      }
      rethrow;
    }
  }

  /// Store the user's book reader highlight slots locally. Slot storage is a
  /// convenience for rendering annotations and must never prevent login.
  Future<void> _storeHighlightSlots(UserDto user) async {
    final slots = user.preferences?.bookReaderHighlightSlots;
    if (slots == null) return;

    try {
      await ref.read(annotationRepositoryProvider).replaceHighlightSlots(slots);
    } catch (error) {
      log.warning(
        'could not store highlight slots',
        attributes: {'error': error},
      );
    }
  }
}
