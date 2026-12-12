import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:html/dom.dart';
import 'package:kover/models/encoded_bytes.dart';
import 'package:kover/models/font_face.dart';

part 'page_content.freezed.dart';

@Freezed(makeCollectionsUnmodifiable: false)
sealed class PageContent with _$PageContent {
  const factory PageContent({
    required DocumentFragment root,
    required List<FontFace> fonts,
    @Default({}) Map<String, EncodedBytes> resources,
  }) = _PageContent;
}
