import 'dart:io';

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
