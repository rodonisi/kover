import 'dart:math' as math;
import 'dart:typed_data';

import 'package:csslib/parser.dart' as css;
import 'package:csslib/visitor.dart' as css;
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_widget_from_html/flutter_widget_from_html.dart';
import 'package:html/dom.dart' as dom;
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/epub_anchor_target.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/paginated_epub_annotation.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/selection/epub_selection_registry.dart';
import 'package:kover/utils/constants/html_constants.dart';
import 'package:kover/widgets/util/link_hit_region.dart';

final _svgUrlRegExp = RegExp(r'^[^?#]*\.svg(?:[?#]|$)', caseSensitive: false);

/// A [WidgetFactory] that adjusts rendering for paginated EPUB content.
class PaginatedEpubWidgetFactory({
  final Size viewport = const Size(double.infinity, double.infinity),
  final bool removeParagraphIndent = false,
  final Map<String, Uint8List> resources = const {},
  final void Function(EpubAnchorTarget)? onAnchorTap,
  Iterable<PaginatedEpubAnnotation> annotations = const [],
  final void Function(PaginatedEpubAnnotation)? onAnnotationTap,

  /// Receives every rendered text block, so selections can be annotated.
  final EpubSelectionRegistry? selectionRegistry,
  final int subpageIndex = 0,
}) extends WidgetFactory {
  // Runs after background styling so the saved slot color wins.
  static const _annotationPriority = 9007199254740991;

  final Map<int, PaginatedEpubAnnotation> _annotations = {
    for (final annotation in annotations) annotation.id: annotation,
  };

  late final BuildOp _textIndentOp = BuildOp(
    alwaysRenderBlock: false,
    debugLabel: 'epub-text-indent',
    onParsed: (tree) {
      _applyTextIndent(tree);
      return tree;
    },
  );

  late final BuildOp _annotationOp = BuildOp(
    alwaysRenderBlock: false,
    debugLabel: 'epub-annotation',
    onParsed: _applyAnnotation,
    onRenderInline: _applyAnnotationColor,
    priority: _annotationPriority,
    onRenderBlock: (tree, placeholder) {
      final annotation = _annotationFor(tree.element);
      final recognizer = tree.getNonInherited<GestureRecognizer>();
      if (annotation == null && recognizer == null) return placeholder;

      return placeholder.wrapWith((context, child) {
        var built = child;
        if (annotation != null) {
          built =
              super.buildDecoration(tree, built, color: annotation.color) ??
              built;
        }
        if (recognizer == null || built == widget0) return built;

        final detector = super.buildGestureDetector(tree, built, recognizer);
        return detector == null ? built : LinkHitRegion(child: detector);
      });
    },
  );

  @override
  void parse(BuildTree meta) {
    meta.register(_textIndentOp);
    if (meta.element.localName == HtmlConstants.kavitaHighlightElementTag) {
      meta.register(_annotationOp);
    }

    super.parse(meta);
  }

  @override
  GestureRecognizer? buildGestureRecognizer(
    BuildTree tree, {
    GestureTapCallback? onTap,
  }) {
    if (onAnchorTap != null) {
      final target = EpubAnchorTarget.fromElement(tree.element);
      if (target != null) {
        return super.buildGestureRecognizer(
          tree,
          onTap: () => onAnchorTap!(target),
        );
      }
    }

    return super.buildGestureRecognizer(tree, onTap: onTap);
  }

  @override
  Widget? buildGestureDetector(
    BuildTree tree,
    Widget child,
    GestureRecognizer recognizer,
  ) {
    final built = super.buildGestureDetector(tree, child, recognizer);
    if (built == null ||
        onAnchorTap == null ||
        EpubAnchorTarget.fromElement(tree.element) == null) {
      return built;
    }

    return LinkHitRegion(child: built);
  }

  @override
  Widget? buildText(
    BuildTree tree,
    InheritedProperties resolved,
    InlineSpan text,
  ) {
    final child = super.buildText(tree, resolved, text);
    final registry = selectionRegistry;
    if (child == null || registry == null) return child;

    return EpubSelectableBlock(
      registry: registry,
      element: tree.element,
      subpageIndex: subpageIndex,
      child: child,
    );
  }

  @override
  String? urlFull(String url) {
    if (resources.containsKey(url)) return url;
    return super.urlFull(url);
  }

  @override
  ImageProvider? imageProviderFromNetwork(String url) {
    if (_isSvgUrl(url)) return null;
    if (resources[url] case final bytes?) {
      return bytes.isEmpty ? null : MemoryImage(bytes);
    }

    final uri = Uri.tryParse(url);
    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }

    return super.imageProviderFromNetwork(url);
  }

  @override
  Widget? buildImageWidget(BuildTree meta, ImageSource src) {
    if (resources[src.url] case final bytes?) {
      if (bytes.isEmpty) return null;
      if (_isSvgUrl(src.url)) {
        final semanticLabel = src.image?.alt ?? src.image?.title;
        return SvgPicture.memory(
          bytes,
          fit: viewport.height.isFinite ? .contain : .fill,
          semanticsLabel: semanticLabel,
          excludeFromSemantics: semanticLabel == null,
          errorBuilder: (_, _, _) => widget0,
        );
      }
    }

    final image = super.buildImageWidget(meta, src);
    if (image is! Image || !viewport.height.isFinite) return image;

    return Image(
      key: image.key,
      image: image.image,
      frameBuilder: image.frameBuilder,
      loadingBuilder: image.loadingBuilder,
      errorBuilder: image.errorBuilder,
      semanticLabel: image.semanticLabel,
      excludeFromSemantics: image.excludeFromSemantics,
      width: image.width,
      height: image.height,
      color: image.color,
      opacity: image.opacity,
      colorBlendMode: image.colorBlendMode,
      fit: .contain,
      alignment: image.alignment,
      repeat: image.repeat,
      centerSlice: image.centerSlice,
      matchTextDirection: image.matchTextDirection,
      gaplessPlayback: image.gaplessPlayback,
      isAntiAlias: image.isAntiAlias,
      filterQuality: image.filterQuality,
    );
  }

  @override
  StylesMap? customStylesBuilder(dom.Element element) {
    final styles = Map<String, String>.of(
      super.customStylesBuilder(element) ?? const {},
    );

    if (element.classes.contains(HtmlConstants.koverWrapperClass)) {
      return styles..removeWhere(
        (key, _) =>
            key.startsWith('margin') ||
            key.startsWith('padding') ||
            key == 'width' ||
            key == 'min-width' ||
            key == 'max-width',
      );
    }

    if (element.attributes.containsKey(
      HtmlConstants.trimStartAttribute,
    )) {
      styles['margin-top'] = '0';
      element.attributes['style'] = _appendStyle(
        element.attributes['style'],
        'margin-top: 0',
      );
    }

    if (element.attributes.containsKey(HtmlConstants.trimEndAttribute)) {
      styles['margin-bottom'] = '0';
      element.attributes['style'] = _appendStyle(
        element.attributes['style'],
        'margin-bottom: 0',
      );
    }

    if (element.localName != 'img') return styles;

    if (viewport.height.isFinite) {
      styles['max-height'] = '${viewport.height}px';
    }

    final width = double.tryParse(element.attributes['width'] ?? '');
    final height = double.tryParse(element.attributes['height'] ?? '');
    if (width == null || height == null) return styles;

    final fitted = _fit(Size(width, height));
    return styles
      ..['width'] = '${fitted.width}px'
      ..['height'] = '${fitted.height}px';
  }

  BuildTree _applyAnnotation(BuildTree tree) {
    final annotation = _annotationFor(tree.element);
    final onAnnotationTap = this.onAnnotationTap;
    if (annotation == null ||
        onAnnotationTap == null ||
        _insideLink(tree.element)) {
      return tree;
    }

    final recognizer = super.buildGestureRecognizer(
      tree,
      onTap: () => onAnnotationTap(annotation),
    );
    if (recognizer == null) return tree;

    return tree
      ..inherit(_annotationRecognizer, recognizer)
      ..setNonInherited(recognizer);
  }

  /// Link navigation wins for text inside a link.
  static bool _insideLink(dom.Element element) {
    for (var parent = element.parent; parent != null; parent = parent.parent) {
      if (parent.localName == 'a' && parent.attributes.containsKey('href')) {
        return true;
      }
    }

    return false;
  }

  void _applyAnnotationColor(BuildTree tree) {
    final annotation = _annotationFor(tree.element);
    if (annotation == null) return;
    tree.inherit(_annotationHighlight, annotation.color);
  }

  PaginatedEpubAnnotation? _annotationFor(dom.Element element) {
    if (element.localName != HtmlConstants.kavitaHighlightElementTag) {
      return null;
    }

    final id = int.tryParse(
      element.attributes[HtmlConstants.koverAnnotationIdAttribute]?.trim() ??
          '',
    );
    return id == null ? null : _annotations[id];
  }

  static InheritedProperties _annotationHighlight(
    InheritedProperties resolving,
    Color color,
  ) => resolving.copyWith<TextStyleBackground>(
    value: TextStyleBackground(CssColor.value(color)),
  );

  static InheritedProperties _annotationRecognizer(
    InheritedProperties resolving,
    GestureRecognizer recognizer,
  ) => resolving.copyWith<GestureRecognizer>(value: recognizer);

  void _applyTextIndent(BuildTree tree) {
    if (removeParagraphIndent ||
        tree.isInline != false ||
        tree.children.any((child) => child.isInline == false) ||
        tree.element.attributes.containsKey(
          HtmlConstants.startsMidBlockAttribute,
        ) ||
        tree.element.attributes.containsKey(
          HtmlConstants.textIndentAttribute,
        )) {
      return;
    }

    final indent = _effectiveTextIndent(tree);
    if (indent == null || !indent.isPositive) return;

    tree.element.attributes[HtmlConstants.textIndentAttribute] = '';
    tree.prepend(
      WidgetBit.inline(
        tree,
        WidgetPlaceholder(
          builder: (context, _) {
            final width = _resolveIndent(tree, indent, context);
            return width != null && width > 0
                ? SizedBox(width: width)
                : widget0;
          },
          debugLabel: '${tree.element.localName}--textIndent',
        ),
        alignment: .bottom,
      ),
    );
  }

  /// Returns the first valid `text-indent` declaration on [tree] or its
  /// ancestors. CSS inheritance applies to the block's first line.
  CssLength? _effectiveTextIndent(BuildTree tree) {
    for (BuildTree? current = tree; current != null;) {
      final parsed = _parseLength(current.getStyle('text-indent')?.value);
      if (parsed != null) return parsed;

      current = current.hasParent ? current.parent : null;
    }

    return null;
  }

  double? _resolveIndent(
    BuildTree tree,
    CssLength indent,
    BuildContext context,
  ) {
    return indent.getValue(tree.inheritanceResolvers.resolve(context));
  }

  static CssLength? _parseLength(css.Expression? expression) =>
      switch (expression) {
        css.EmTerm(:final value) => CssLength(
          (value as num).toDouble(),
          .em,
        ),
        css.LengthTerm(:final value, :final unit) => switch (unit) {
          css.TokenKind.UNIT_LENGTH_PX => CssLength(
            (value as num).toDouble(),
          ),
          css.TokenKind.UNIT_LENGTH_PT => CssLength(
            (value as num).toDouble(),
            .pt,
          ),
          _ => null,
        },
        css.PercentageTerm(:final value) => CssLength(
          (value as num).toDouble(),
          .percentage,
        ),
        css.NumberTerm(:final number) when number == 0 => CssLength.zero,
        _ => null,
      };

  /// Adds [declaration] to an inline style attribute without dropping the
  /// element's own declarations.
  String _appendStyle(String? existing, String declaration) {
    final current = existing?.trim() ?? '';
    if (current.isEmpty) return declaration;
    final separator = current.endsWith(';') ? ' ' : '; ';
    return '$current$separator$declaration';
  }

  Size _fit(Size size) {
    if (size.isEmpty) return size;

    final widthLimit = viewport.width.isFinite ? viewport.width : size.width;
    final heightLimit = viewport.height.isFinite
        ? viewport.height
        : size.height;

    final scale = math.min(
      1.0,
      math.min(widthLimit / size.width, heightLimit / size.height),
    );

    return Size(size.width * scale, size.height * scale);
  }
}

bool _isSvgUrl(String url) => _svgUrlRegExp.hasMatch(url);
