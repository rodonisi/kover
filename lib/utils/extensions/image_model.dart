import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:kover/models/image_model.dart';

extension ImageModelExtension on ImageModel {
  /// Returns an [ImageProvider] backed by memory bytes or a local file path.
  ImageProvider imageProvider({int? cacheWidth}) => ResizeImage.resizeIfNeeded(
    cacheWidth,
    null,
    switch (this) {
      BytesImageModel(:final data) => MemoryImage(data.bytes),
      FileImageModel(:final path) => FileImage(File(path)),
    },
  );

  /// Decodes the first frame into [ui.Image] and disposes native handles.
  Future<T> decodeImage<T>(
    FutureOr<T> Function(ui.Image image) action,
  ) => switch (this) {
    BytesImageModel(:final data) => _decodeBuffer(
      ui.ImmutableBuffer.fromUint8List(data.bytes),
      action,
    ),
    FileImageModel(:final path) => _decodeBuffer(
      ui.ImmutableBuffer.fromFilePath(path),
      action,
    ),
  };
}

Future<T> _decodeBuffer<T>(
  Future<ui.ImmutableBuffer> bufferFuture,
  FutureOr<T> Function(ui.Image image) action,
) async {
  final buffer = await bufferFuture;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.FrameInfo? frame;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    codec = await descriptor.instantiateCodec();
    frame = await codec.getNextFrame();
    return await action(frame.image);
  } finally {
    frame?.image.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}
