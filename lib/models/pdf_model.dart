import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:kover/models/encoded_bytes.dart';

part 'pdf_model.freezed.dart';

@freezed
sealed class PdfModel with _$PdfModel {
  const factory PdfModel({required EncodedBytes data}) = BytesPdfModel;

  const factory PdfModel.file({required String path}) = FilePdfModel;

  const factory PdfModel.uri({
    required Uri uri,
    @Default({}) Map<String, String> headers,
  }) = UriPdfModel;
}
