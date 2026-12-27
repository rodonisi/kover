import 'dart:async';
import 'dart:io';

import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/user_model.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/repository/annotation_repository.dart';
import 'package:kover/utils/logging.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

export 'package:kover/models/auth_exceptions.dart';

part 'auth.g.dart';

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

/// Validates the active account's session with `/Account`.
///
/// The session is keyed implicitly by the watched active local account and
/// credential providers: switching account/server or changing the URL,
/// transport settings or API key rebuilds this provider and awaits fresh
/// validation instead of reusing a cached user from another context.
@Riverpod(retry: _retry, keepAlive: true)
class ActiveSession extends _$ActiveSession {
  @override
  Future<UserModel> build() async {
    await ref.watch(serverRegistryProvider.future);
    final account = ref.watch(activeAccountProvider);
    final credential = ref.watch(activeCredentialProvider);
    if (account == null || credential == null || credential.apiKey.isEmpty) {
      throw NoCredentialsException();
    }

    return await _fetchUser(
      accountId: account.id,
      serverInstanceId: account.serverInstanceId,
    );
  }

  Future<UserModel> _fetchUser({
    required int accountId,
    required int serverInstanceId,
  }) async {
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
      final userDto = res.body!;
      await _storeHighlightSlots(
        userDto,
        accountId: accountId,
        serverInstanceId: serverInstanceId,
      );
      return UserModel.fromUserDto(userDto);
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
  Future<void> _storeHighlightSlots(
    UserDto user, {
    required int accountId,
    required int serverInstanceId,
  }) async {
    final slots = user.preferences?.bookReaderHighlightSlots;
    if (slots == null) return;
    if (!ref.mounted) return;
    final current = ref.read(activeAccountProvider);
    if (current?.id != accountId ||
        current?.serverInstanceId != serverInstanceId) {
      return;
    }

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

enum LoginStatus {
  noCredentials,
  loading,
  loggedIn,
  invalidCredentials,
  certificateError,
  registryError,
  error,
}

@Riverpod(keepAlive: true)
LoginStatus loginStatus(Ref ref) {
  final registry = ref.watch(serverRegistryProvider);
  if (registry.isLoading) return .loading;
  if (registry.hasError) return .registryError;

  final account = ref.watch(activeAccountProvider);
  final credential = ref.watch(activeCredentialProvider);
  if (account == null ||
      credential == null ||
      credential.url.isEmpty ||
      credential.apiKey.isEmpty) {
    return .noCredentials;
  }

  final session = ref.watch(activeSessionProvider);
  if (session.isLoading) return .loading;
  if (session.hasError) {
    final error = session.error;
    if (error is InvalidCredentialsException) return .invalidCredentials;
    if (error is CertificateValidationException ||
        isCertificateValidationError(error)) {
      return .certificateError;
    }
    if (error is NoCredentialsException) return .noCredentials;
    return .error;
  }
  if (session.hasValue) return .loggedIn;

  return .loading;
}
