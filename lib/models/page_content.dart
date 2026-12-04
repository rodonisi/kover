import 'dart:typed_data';

import 'package:html/dom.dart';
import 'package:kover/models/font_face.dart';

class const PageContent({
  required final DocumentFragment root,
  required final List<FontFace> fonts,
  final Map<String, Uint8List> resources = const {},
});
