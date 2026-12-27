import 'package:chopper/chopper.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/utils/http_client/http_client.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'client.g.dart';

@Riverpod(keepAlive: true)
ChopperClient authenticatedClient(Ref ref) {
  final credential = ref.watch(activeCredentialProvider);
  if (credential == null || credential.apiKey.isEmpty) {
    throw NoCredentialsException();
  }

  final uri = Uri.tryParse(credential.url);
  if (uri == null ||
      !uri.hasScheme ||
      uri.host.isEmpty ||
      (uri.scheme != 'http' && uri.scheme != 'https')) {
    throw const FormatException('Invalid server URL');
  }

  final httpClient = createHttpClient(
    ignoreCertificateValidation: credential.ignoreCertificateValidation,
  );

  final client = ChopperClient(
    baseUrl: uri,
    client: httpClient,
    interceptors: [
      HeadersInterceptor({
        'x-api-key': credential.apiKey,
        "Content-Type": "application/json",
        ...credential.customHeaders,
      }),
    ],
    converter: $JsonSerializableConverter(),
  );
  ref.onDispose(() {
    client.dispose();
    httpClient?.close();
  });

  return client;
}

@Riverpod(keepAlive: true)
Openapi restClient(Ref ref) {
  final client = ref.watch(authenticatedClientProvider);
  return Openapi.create(client: client);
}
