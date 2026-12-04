import 'dart:typed_data';

sealed class ImageModel {
  const new _();

  const factory ImageModel({required Uint8List data}) = BytesImageModel;

  const factory ImageModel.file({required String path}) = FileImageModel;
}

final class const BytesImageModel({required final Uint8List data})
    extends ImageModel {
  this : super._();

  /// Fast O(1) equality that avoids byte-by-byte comparison of large image
  /// data. Samples length + a few bytes to detect changes without blocking
  /// the main thread
  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! BytesImageModel) return false;

    final o = other.data;
    if (identical(data, o)) return true;
    if (data.length != o.length) return false;
    if (data.isEmpty) return true;

    return data.first == o.first &&
        data.last == o.last &&
        data[data.length >> 1] == o[data.length >> 1];
  }

  @override
  int get hashCode => Object.hash(
    BytesImageModel,
    data.length,
    data.isEmpty ? 0 : data.first,
    data.isEmpty ? 0 : data.last,
    data.isEmpty ? 0 : data[data.length >> 1],
  );
}

final class const FileImageModel({required final String path})
    extends ImageModel {
  this : super._();

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is FileImageModel && other.path == path);

  @override
  int get hashCode => Object.hash(FileImageModel, path);
}
