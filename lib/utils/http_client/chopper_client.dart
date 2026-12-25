import 'package:chopper/chopper.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/utils/http_client/http_client.dart';

ChopperClient getChopperClient(
  Uri uri,
  String apiKey, {
  Map<String, String> customHeaders = const {},
  bool ignoreCertificateValidation = false,
}) {
  return ChopperClient(
    baseUrl: uri,
    client: createHttpClient(
      ignoreCertificateValidation: ignoreCertificateValidation,
    ),
    interceptors: [
      HeadersInterceptor({
        'x-api-key': apiKey,
        "Content-Type": "application/json",
        ...customHeaders,
      }),
    ],
    converter: $JsonSerializableConverter(),
  );
}
