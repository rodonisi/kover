import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:kover/models/image_model.dart';

extension ImageModelExtension on ImageModel {
  /// Builds an [Image] widget from memory bytes or a local file path.
  Image buildImage({
    BoxFit? fit,
    AlignmentGeometry alignment = .center,
    double? width,
    double? height,
    int? cacheWidth,
    bool gaplessPlayback = false,
    ImageErrorWidgetBuilder? errorBuilder,
  }) => Image(
    image: ResizeImage.resizeIfNeeded(
      cacheWidth,
      null,
      switch (this) {
        BytesImageModel(:final data) => MemoryImage(data),
        FileImageModel(:final path) => FileImage(File(path)),
      },
    ),
    fit: fit,
    alignment: alignment,
    width: width,
    height: height,
    gaplessPlayback: gaplessPlayback,
    errorBuilder: errorBuilder,
  );

  /// Decodes the first frame into [ui.Image] and disposes native handles.
  Future<T> decodeImage<T>(
    FutureOr<T> Function(ui.Image image) action,
  ) => switch (this) {
    BytesImageModel(:final data) => _decodeBuffer(
      ui.ImmutableBuffer.fromUint8List(data),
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
