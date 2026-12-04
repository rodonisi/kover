import 'dart:typed_data';

import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:html/dom.dart';
import 'package:kover/models/font_face.dart';
import 'package:kover/utils/converters/document_fragment_converter.dart';

part 'page_content.freezed.dart';
part 'page_content.g.dart';

@Freezed(makeCollectionsUnmodifiable: false)
sealed class PageContent with _$PageContent {
  const PageContent._();

  const factory PageContent({
    @DocumentFragmentConverter() required DocumentFragment root,
    required List<FontFace> fonts,
    @JsonKey(includeFromJson: false, includeToJson: false)
    @Default(<String, Uint8List>{})
    Map<String, Uint8List> resources,
  }) = _PageContent;

  factory PageContent.fromJson(Map<String, dynamic> json) =>
      _$PageContentFromJson(json);
}
