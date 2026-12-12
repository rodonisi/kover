import 'dart:typed_data';

/// Byte buffer wrapper with O(1) sampled equality for large media payloads.
class const EncodedBytes(final Uint8List bytes) {
  /// Fast O(1) equality that avoids byte-by-byte comparison of large media
  /// data. Samples length + a few bytes to detect changes without blocking
  /// the main thread.
  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! EncodedBytes) return false;

    final o = other.bytes;
    if (identical(bytes, o)) return true;
    if (bytes.length != o.length) return false;
    if (bytes.isEmpty) return true;

    return bytes.first == o.first &&
        bytes.last == o.last &&
        bytes[bytes.length >> 1] == o[o.length >> 1];
  }

  @override
  int get hashCode => Object.hash(
    bytes.length,
    bytes.isEmpty ? 0 : bytes.first,
    bytes.isEmpty ? 0 : bytes.last,
    bytes.isEmpty ? 0 : bytes[bytes.length >> 1],
  );
}
