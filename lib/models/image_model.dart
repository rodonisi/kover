import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:kover/models/encoded_bytes.dart';

part 'image_model.freezed.dart';

@freezed
sealed class ImageModel with _$ImageModel {
  const factory ImageModel({required EncodedBytes data}) = BytesImageModel;

  const factory ImageModel.file({required String path}) = FileImageModel;
}
