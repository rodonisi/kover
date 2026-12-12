import 'dart:math' as math;

import 'package:csslib/parser.dart' as css;
import 'package:csslib/visitor.dart';
import 'package:html/dom.dart';

final _bookResourcesUrlRegExp = RegExp(
  r'^(?!data:)(?:[^?#]*/)?api/book/[^/?#]+/book-resources/?(?:[?#]|$)',
  caseSensitive: false,
);

final _illegalResourceCharRegExp = RegExp(r'[\x00-\x1f"<>\\\x7f-\x9f]');

const _svgMetadataTags = {'title', 'desc'};
const _copiedSvgImageAttrs = ['width', 'height', 'style', 'class'];

/// Normalizes Kavita `book-resources` URLs in EPUB HTML and CSS into decoded
/// `file` keys and collects chapter-local image keys.
abstract final class EpubResourceNormalizer {
  /// Rewrites Kavita `book-resources` references, unwraps single-image `<svg>`
  /// wrappers into `<img>`, and strips CSS `@import` rules in [fragment] in
  /// place, returning [fragment].
  static DocumentFragment normalize(DocumentFragment fragment) {
    _normalizeSvgImages(fragment);
    _normalizeImgTags(fragment);
    for (final styleTag in fragment.querySelectorAll('style')) {
      styleTag.text = _normalizeStylesheet(styleTag.text);
    }
    for (final styled in fragment.querySelectorAll('[style]')) {
      final raw = styled.attributes['style'];
      if (raw != null && raw.isNotEmpty) {
        styled.attributes['style'] = _normalizeInlineStyle(raw);
      }
    }
    return fragment;
  }

  /// Collects unique chapter-local image resource keys from `<img src>` and
  /// CSS `background*` declarations in [fragment], excluding `@font-face` and
  /// external or `data:` URLs.
  static Set<String> collectEpubImageKeys(DocumentFragment fragment) {
    final keys = <String>{};
    for (final img in fragment.querySelectorAll('img')) {
      final src = img.attributes['src'];
      if (src != null && isLocalBookResource(src)) {
        keys.add(src);
      }
    }

    final visitor = _CssImageKeyVisitor(keys);
    for (final styleTag in fragment.querySelectorAll('style')) {
      final text = styleTag.text;
      if (text.isNotEmpty) {
        css.parse(text).visit(visitor);
      }
    }
    for (final styled in fragment.querySelectorAll('[style]')) {
      final raw = styled.attributes['style'];
      if (raw != null && raw.isNotEmpty) {
        css.parse('*{$raw}').visit(visitor);
      }
    }
    return keys;
  }
}

// Resolves [url] to its decoded `file` target when it is a Kavita
// `book-resources` URL (`null` if malformed), or returns [url] unchanged.
String? _resolveEpubResourceTarget(String url) {
  final trimmed = url.trim();
  if (!_bookResourcesUrlRegExp.hasMatch(trimmed)) return url;
  final file = _extractFileQueryParam(trimmed);
  if (file == null ||
      file.isEmpty ||
      _illegalResourceCharRegExp.hasMatch(file) ||
      _bookResourcesUrlRegExp.hasMatch(file.trim())) {
    return null;
  }
  return file;
}

/// Whether [url] is a valid chapter-local book resource key rather than an
/// empty, malformed, external, or `data:` URL.
bool isLocalBookResource(String url) {
  final trimmed = url.trimLeft();
  if (trimmed.isEmpty ||
      _illegalResourceCharRegExp.hasMatch(trimmed) ||
      trimmed.startsWith('//')) {
    return false;
  }
  final lower = trimmed.toLowerCase();
  return !lower.startsWith('http:') &&
      !lower.startsWith('https:') &&
      !lower.startsWith('data:');
}

String _normalizeStylesheet(String cssText) {
  if (cssText.isEmpty) return cssText;
  final visitor = _CssNormalizationVisitor(cssText, 0, cssText.length);
  css.parse(cssText).visit(visitor);
  return _applySpanEdits(cssText, visitor.edits);
}

String _normalizeInlineStyle(String declarationsText) {
  final wrapped = '*{$declarationsText}';
  final maxOffset = 2 + declarationsText.length;
  final visitor = _CssNormalizationVisitor(wrapped, 2, maxOffset);
  css.parse(wrapped).visit(visitor);
  final spliced = _applySpanEdits(wrapped, visitor.edits);
  return spliced.substring(2, spliced.length - 1);
}

String _applySpanEdits(String source, List<_SpanEdit> edits) {
  if (edits.isEmpty) return source;
  edits.sort((a, b) => a.start.compareTo(b.start));
  final out = StringBuffer();
  var cursor = 0;
  for (final edit in edits) {
    if (edit.start < cursor) continue;
    out
      ..write(source.substring(cursor, edit.start))
      ..write(edit.replacement);
    cursor = edit.end;
  }
  out.write(source.substring(cursor));
  return out.toString();
}

// csslib's UriTerm span covers only the inner argument, not url(...).
(int, int) _expandEnclosingUrlFunction(
  String source,
  int start,
  int end,
  int minOffset,
  int maxOffset,
) {
  var left = math.max(start, minOffset);
  while (left > minOffset && _isCssWhitespace(source.codeUnitAt(left - 1))) {
    left--;
  }
  if (left > minOffset && source.codeUnitAt(left - 1) == 0x28) {
    var fnEnd = left - 1;
    while (fnEnd > minOffset &&
        _isCssWhitespace(source.codeUnitAt(fnEnd - 1))) {
      fnEnd--;
    }
    if (fnEnd - minOffset >= 3 &&
        source.substring(fnEnd - 3, fnEnd).toLowerCase() == 'url') {
      left = fnEnd - 3;
    }
  }

  var right = math.min(end, maxOffset);
  if (right <= left || source.codeUnitAt(right - 1) != 0x29) {
    while (right < maxOffset && _isCssWhitespace(source.codeUnitAt(right))) {
      right++;
    }
    if (right < maxOffset && source.codeUnitAt(right) == 0x29) {
      right++;
    }
  }
  return (left, right);
}

bool _isCssWhitespace(int unit) =>
    unit == 0x20 ||
    unit == 0x09 ||
    unit == 0x0A ||
    unit == 0x0D ||
    unit == 0x0C;

class const _SpanEdit(
  final int start,
  final int end,
  final String replacement,
);

class _CssNormalizationVisitor(
  final String _source,
  final int _minOffset,
  final int _maxOffset,
) extends Visitor {
  final List<_SpanEdit> edits = [];

  @override
  void visitImportDirective(ImportDirective node) {
    // csslib's ImportDirective span omits the leading '@' and trailing ';'.
    final span = node.span;
    var start = math.max(span.start.offset, _minOffset);
    if (start > _minOffset && _source.codeUnitAt(start - 1) == 0x40) {
      start--;
    }
    var end = math.min(span.end.offset, _maxOffset);
    while (end < _maxOffset && _isCssWhitespace(_source.codeUnitAt(end))) {
      end++;
    }
    while (end < _maxOffset && _source.codeUnitAt(end) == 0x3B) {
      end++;
    }
    edits.add(_SpanEdit(start, end, ''));
  }

  @override
  void visitUriTerm(UriTerm node) {
    final span = node.span;
    if (span == null) return;
    final (start, end) = _expandEnclosingUrlFunction(
      _source,
      span.start.offset,
      span.end.offset,
      _minOffset,
      _maxOffset,
    );
    final resolved = _resolveEpubResourceTarget(node.text);
    if (resolved == null) {
      edits.add(_SpanEdit(start, end, 'url("")'));
    } else if (!identical(resolved, node.text)) {
      edits.add(_SpanEdit(start, end, 'url("$resolved")'));
    }
  }
}

class _CssImageKeyVisitor(final Set<String> _keys) extends Visitor {
  @override
  void visitFontFaceDirective(FontFaceDirective node) {}

  @override
  void visitDeclaration(Declaration node) {
    if (!node.property.toLowerCase().startsWith('background')) return;
    if (node.expression case final Expressions exprs) {
      for (final term in exprs.expressions.whereType<UriTerm>()) {
        if (isLocalBookResource(term.text)) _keys.add(term.text);
      }
    }
  }
}

void _normalizeImgTags(DocumentFragment fragment) {
  for (final img in fragment.querySelectorAll('img')) {
    _normalizeHrefAttributes(img);
    if (img.attributes['src'] == null) {
      // HTML5 parses <image> outside <svg> as <img> with its href attributes.
      final fallbackSrc = _firstNonEmptyHref(img);
      img.attributes.removeWhere((key, _) => _isHrefKey(key));
      if (fallbackSrc != null) {
        img.attributes['src'] = fallbackSrc;
      }
      continue;
    }
    _rewriteResourceAttr(img, 'src');
  }
}

void _normalizeSvgImages(DocumentFragment fragment) {
  for (final image in List<Element>.of(fragment.querySelectorAll('image'))) {
    _normalizeHrefAttributes(image);

    final src = _firstNonEmptyHref(image);
    if (src == null) continue;

    if (image.parent case final svg?
        when svg.localName == 'svg' && _isSingleImageSvgWrapper(svg, image)) {
      final wrapper = Element.tag(_hasParagraphAncestor(svg) ? 'span' : 'div');
      final svgId = svg.attributes['id'];
      if (svgId != null) {
        wrapper.attributes['id'] = svgId;
      }
      if (svg.attributes['class'] case final cls?) {
        wrapper.attributes['class'] = cls;
      }
      if (svg.attributes['style'] case final style?) {
        wrapper.attributes['style'] = style;
      }
      wrapper.append(_buildImgFromSvgImage(image, src, svgId: svgId));
      svg.replaceWith(wrapper);
    }
  }
}

bool _hasParagraphAncestor(Element element) {
  for (var cur = element.parent; cur != null; cur = cur.parent) {
    if (cur.localName == 'p') return true;
  }
  return false;
}

void _normalizeHrefAttributes(Element element) {
  final hrefKeys = <Object>[
    for (final key in element.attributes.keys)
      if (_isHrefKey(key)) key,
  ];
  for (final key in hrefKeys) {
    _rewriteResourceAttr(element, key);
  }
}

void _rewriteResourceAttr(Element element, Object key) {
  final raw = element.attributes[key];
  if (raw == null) return;
  final resolved = _resolveEpubResourceTarget(raw);
  if (resolved == null) {
    element.attributes.remove(key);
  } else if (!identical(resolved, raw)) {
    element.attributes[key] = resolved;
  }
}

bool _isHrefKey(Object key) => switch (key) {
  'href' || 'xlink:href' => true,
  AttributeName(:final name) => name == 'href',
  _ => false,
};

String? _firstNonEmptyHref(Element image) {
  final direct = image.attributes['href']?.trim();
  if (direct != null && direct.isNotEmpty) return direct;
  for (final entry in image.attributes.entries) {
    if (_isHrefKey(entry.key) && entry.value.trim().isNotEmpty) {
      return entry.value.trim();
    }
  }
  return null;
}

bool _isSingleImageSvgWrapper(Element svg, Element image) {
  if (image.children.isNotEmpty) return false;
  var seenBackdropRect = false;
  var seenImage = false;
  for (final child in svg.children) {
    if (child == image) {
      seenImage = true;
    } else if (child.localName == 'rect' &&
        !seenImage &&
        !seenBackdropRect &&
        child.children.isEmpty) {
      seenBackdropRect = true;
    } else if (!_svgMetadataTags.contains(child.localName)) {
      return false;
    }
  }
  return seenImage;
}

Element _buildImgFromSvgImage(Element image, String src, {String? svgId}) {
  final img = Element.tag('img')..attributes['src'] = src;
  if (image.attributes['id'] case final id? when id != svgId) {
    img.attributes['id'] = id;
  }
  for (final attr in _copiedSvgImageAttrs) {
    if (image.attributes[attr] case final value?) {
      img.attributes[attr] = value;
    }
  }
  return img;
}

String? _extractFileQueryParam(String trimmed) {
  final queryStart = trimmed.indexOf('?');
  if (queryStart == -1) return null;
  final hashStart = trimmed.indexOf('#', queryStart + 1);
  final query = trimmed.substring(
    queryStart + 1,
    hashStart == -1 ? trimmed.length : hashStart,
  );

  String? resolved;
  for (final pair in query.split('&')) {
    if (pair.isEmpty) continue;
    final eq = pair.indexOf('=');
    final rawKey = eq == -1 ? pair : pair.substring(0, eq);
    if (rawKey.toLowerCase() != 'file') continue;
    if (eq == -1) {
      resolved = '';
      continue;
    }
    final decoded = _tryDecodeQueryComponent(pair.substring(eq + 1));
    if (decoded == null) return null;
    resolved = decoded;
  }
  return resolved;
}

String? _tryDecodeQueryComponent(String input) {
  try {
    return Uri.decodeQueryComponent(input);
  } on ArgumentError {
    return null;
  } on FormatException {
    return null;
  }
}
