import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/user_model.dart';
import 'package:kover/sync/users_sync_operations.dart';
import 'package:kover/utils/http_client/chopper_client.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'auth_repository.g.dart';

@Riverpod(keepAlive: true)
AuthRepository authRepository(Ref ref) {
  return const AuthRepository();
}

/// Validates credentials against a Kavita server without touching local state.
class const AuthRepository() {
  /// Verify the server URL and API key against `/Account`.
  Future<UserModel> verifyAccount({
    required String url,
    required String apiKey,
    Map<String, String> customHeaders = const {},
    bool ignoreCertificateValidation = false,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !uri.hasScheme ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw const FormatException('Invalid server URL');
    }

    final client = getChopperClient(
      uri,
      apiKey,
      customHeaders: customHeaders,
      ignoreCertificateValidation: ignoreCertificateValidation,
    );

    try {
      final account = await UsersSyncOperations(
        client: Openapi.create(client: client),
      ).getAccount();
      return UserModel.fromUserDto(account);
    } catch (error) {
      if (error is CertificateValidationException) rethrow;
      if (isCertificateValidationError(error)) {
        throw CertificateValidationException(error);
      }
      rethrow;
    } finally {
      client.dispose();
    }
  }
}
