import 'package:kover/models/pdf_model.dart';
import 'package:pdfrx/pdfrx.dart';

extension PdfModelExtension on PdfModel {
  /// Returns a [PdfDocumentRef] backed by memory bytes or a local file path.
  PdfDocumentRef documentRef({required String sourceName}) => switch (this) {
    BytesPdfModel(:final data) => PdfDocumentRefData(
      data.bytes,
      sourceName: sourceName,
    ),
    FilePdfModel(:final path) => PdfDocumentRefFile(path),
  };
}
