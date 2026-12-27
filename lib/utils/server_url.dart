/// Normalizes a Kavita server base URL for storage and duplicate detection.
///
/// Trims whitespace, lowercases the scheme and host, removes default ports and
/// strips trailing slashes from the path. Throws a [FormatException] when the
/// value is not a valid http(s) URL.
String normalizeServerUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) throw const FormatException('Invalid server URL');

  final uri = Uri.tryParse(trimmed);
  if (uri == null ||
      !uri.hasScheme ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    throw const FormatException('Invalid server URL');
  }

  final scheme = uri.scheme.toLowerCase();
  final host = uri.host.toLowerCase();
  final port = uri.hasPort ? uri.port : null;
  final isDefaultPort =
      (scheme == 'http' && port == 80) || (scheme == 'https' && port == 443);
  final formattedHost = host.contains(':') ? '[$host]' : host;
  final path = uri.path.replaceFirst(RegExp(r'/+$'), '');

  final buffer = StringBuffer()
    ..write(scheme)
    ..write('://');
  if (uri.userInfo.isNotEmpty) {
    buffer
      ..write(uri.userInfo)
      ..write('@');
  }
  buffer.write(formattedHost);
  if (port != null && !isDefaultPort) {
    buffer
      ..write(':')
      ..write(port);
  }
  buffer.write(path);
  if (uri.hasQuery) {
    buffer
      ..write('?')
      ..write(uri.query);
  }
  return buffer.toString();
}

/// Normalized headers with trimmed keys/values and blank entries removed.
Map<String, String> normalizeCustomHeaders(Map<String, String> headers) {
  final normalized = <String, String>{};
  for (final entry in headers.entries) {
    final key = entry.key.trim();
    final value = entry.value.trim();
    if (key.isEmpty || value.isEmpty) continue;
    normalized[key] = value;
  }
  return normalized;
}
