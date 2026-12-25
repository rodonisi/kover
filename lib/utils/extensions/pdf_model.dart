import 'package:kover/models/pdf_model.dart';
import 'package:pdfrx/pdfrx.dart';

extension PdfModelExtension on PdfModel {
  /// Returns a [PdfDocumentRef] backed by memory bytes, a local file, or a
  /// remote URI.
  PdfDocumentRef documentRef({required String sourceName}) => switch (this) {
    BytesPdfModel(:final data) => PdfDocumentRefData(
      data.bytes,
      sourceName: sourceName,
    ),
    FilePdfModel(:final path) => PdfDocumentRefFile(path),
    UriPdfModel(:final uri, :final headers) => PdfDocumentRefUri(
      uri,
      preferRangeAccess: true,
      headers: headers.isEmpty ? null : headers,
      key: _uriRefKey(sourceName, uri, headers),
    ),
  };
}

// pdfrx logs ref.key on load via debugPrint; keep apiKey out of sourceName
// while still distinguishing URI and header changes in the document cache.
PdfDocumentRefKey _uriRefKey(
  String sourceName,
  Uri uri,
  Map<String, String> headers,
) {
  final normalized = {
    for (final entry in headers.entries) entry.key.toLowerCase(): entry.value,
  };
  final names = normalized.keys.toList()..sort();
  return PdfDocumentRefKey(sourceName, [
    'uri',
    uri,
    for (final name in names) ...[name, normalized[name]],
  ]);
}
