import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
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
      // Kavita's /api/Reader/pdf rejects HEAD and omits CORS Content-Range
      // exposure, which causes pdfrx_wasm range mode to fail without fallback.
      preferRangeAccess: !kIsWeb,
      headers: headers.isEmpty ? null : headers,
      key: _uriRefKey(sourceName, uri, headers),
    ),
  };
}

PdfDocumentRefKey _uriRefKey(
  String sourceName,
  Uri uri,
  Map<String, String> headers,
) {
  final normalized = {
    for (final entry in headers.entries) entry.key.toLowerCase(): entry.value,
  };
  final names = normalized.keys.toList()..sort();
  final digest = sha256.convert(
    utf8.encode(
      jsonEncode([
        uri.toString(),
        for (final name in names) [name, normalized[name]],
      ]),
    ),
  );
  return PdfDocumentRefKey(sourceName, ['uri', digest.toString()]);
}
