import 'dart:typed_data';

sealed class PdfModel {
  const new _();

  const factory PdfModel({required Uint8List data}) = BytesPdfModel;

  const factory PdfModel.file({required String path}) = FilePdfModel;
}

final class const BytesPdfModel({required final Uint8List data})
    extends PdfModel {
  this : super._();
}

final class const FilePdfModel({required final String path}) extends PdfModel {
  this : super._();
}
