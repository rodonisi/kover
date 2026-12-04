import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_widget_from_html/flutter_widget_from_html.dart';
import 'package:html/dom.dart' as dom;
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/factories/paginated_epub_widget_factory.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/measure/epub_probe.dart';
import 'package:kover/utils/constants/html_constants.dart';

/// A [WidgetFactory] used for measuring the epub content.
/// Wraps blocks, text and images in probes that report their size and position.
class MeasuringPaginatedEpubWidgetFactory({
  super.viewport,
  super.removeParagraphIndent,
  super.resources,
  super.annotations,
  final void Function()? onChanged,
}) extends PaginatedEpubWidgetFactory {
  var _isBuildComplete = false;
  int _pendingImages = 0;

  bool get isBuildComplete => _isBuildComplete;
  int get pendingImages => _pendingImages;

  final BuildOp epubBlockProbeOp = .v2(
    alwaysRenderBlock: false,
    debugLabel: 'epub-block-probe',
    priority: 9999,
    onRenderBlock: (tree, placeholder) {
      final nodeIndex = _nodeIndex(tree.element);
      if (nodeIndex == null) return placeholder;

      return EpubBlockProbe(
        nodeIndex: nodeIndex,
        element: tree.element,
        child: placeholder,
      );
    },
  );

  @override
  void parse(BuildTree meta) {
    meta.register(epubBlockProbeOp);

    super.parse(meta);
  }

  @override
  Widget buildBodyWidget(BuildContext context, Widget child) {
    final built = super.buildBodyWidget(context, child);
    _markBuildComplete();
    return built;
  }

  @override
  Widget? onErrorBuilder(
    BuildContext context,
    BuildTree tree, [
    dynamic error,
    dynamic data,
  ]) {
    final built = super.onErrorBuilder(context, tree, error, data);
    _markBuildComplete();
    return built;
  }

  void _markBuildComplete() {
    if (_isBuildComplete) return;
    _isBuildComplete = true;
    onChanged?.call();
  }

  @override
  Widget? buildPadding(
    BuildTree tree,
    Widget child,
    EdgeInsetsGeometry padding,
  ) {
    final built = super.buildPadding(tree, child, padding);
    if (built == null) return null;

    return EpubPaddingProbe(padding: padding, child: built);
  }

  @override
  Widget? buildText(
    BuildTree tree,
    InheritedProperties resolved,
    InlineSpan text,
  ) {
    final child = super.buildText(tree, resolved, text);
    final nodeIndex = _nodeIndex(tree.element);

    // Bare WidgetSpans (such as empty inline anchors between blocks under a
    // non-start text-align) are not text runs and must not probe their wrapper.
    if (child == null || nodeIndex == null || text is WidgetSpan) return child;

    return EpubTextProbe(
      nodeIndex: nodeIndex,
      element: tree.element,
      whitespace: resolved.get<CssWhitespace>() ?? CssWhitespace.normal,
      child: child,
    );
  }

  @override
  Widget? buildImageWidget(BuildTree meta, ImageSource src) {
    final child = super.buildImageWidget(meta, src);
    final nodeIndex = _nodeIndex(meta.element);
    if (nodeIndex == null) return child;

    var tracked = child ?? const SizedBox.shrink();
    if (child is Image) {
      tracked = _EpubImageLoadTracker(
        key: ValueKey(child.image),
        provider: child.image,
        onEnter: () => _pendingImages++,
        onExit: _onPendingImageSettled,
        child: child,
      );
    } else if (child is SvgPicture) {
      tracked = _EpubSvgLoadTracker(
        key: ValueKey(child.bytesLoader),
        bytesLoader: child.bytesLoader,
        fit: child.fit,
        onEnter: () => _pendingImages++,
        onExit: _onPendingImageSettled,
      );
    }

    return EpubLeafProbe(
      nodeIndex: nodeIndex,
      element: meta.element,
      child: tracked,
    );
  }

  void _onPendingImageSettled() {
    _pendingImages--;
    if (_pendingImages == 0) onChanged?.call();
  }

  static int? _nodeIndex(dom.Element element) {
    final indexAttr =
        element.attributes[HtmlConstants.nodeIndexAttribute] ?? '';
    return int.tryParse(indexAttr);
  }
}

class _EpubImageLoadTracker extends StatefulWidget {
  final ImageProvider provider;
  final void Function() onEnter;
  final void Function() onExit;
  final Widget child;

  const new({
    super.key,
    required this.provider,
    required this.onEnter,
    required this.onExit,
    required this.child,
  });

  @override
  State<_EpubImageLoadTracker> createState() => _EpubImageLoadTrackerState();
}

class _EpubImageLoadTrackerState extends State<_EpubImageLoadTracker> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  var _settled = false;

  @override
  void initState() {
    super.initState();
    widget.onEnter();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_settled || _stream != null) return;

    final stream = widget.provider.resolve(
      createLocalImageConfiguration(context),
    );
    final listener = ImageStreamListener(
      (_, _) => _settle(),
      onError: (_, _) => _settle(),
    );

    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  void _settle() {
    if (_settled) return;
    _settled = true;
    _removeListener();
    widget.onExit();
  }

  void _removeListener() {
    final stream = _stream;
    final listener = _listener;
    if (stream != null && listener != null) {
      stream.removeListener(listener);
    }
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _removeListener();
    if (!_settled) {
      _settled = true;
      widget.onExit();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}

class _EpubSvgLoadTracker extends StatefulWidget {
  final BytesLoader bytesLoader;
  final BoxFit fit;
  final void Function() onEnter;
  final void Function() onExit;

  const new({
    super.key,
    required this.bytesLoader,
    required this.fit,
    required this.onEnter,
    required this.onExit,
  });

  @override
  State<_EpubSvgLoadTracker> createState() => _EpubSvgLoadTrackerState();
}

class _EpubSvgLoadTrackerState extends State<_EpubSvgLoadTracker> {
  var _settled = false;

  @override
  void initState() {
    super.initState();
    widget.onEnter();
  }

  void _settle() {
    if (_settled) return;
    _settled = true;
    widget.onExit();
  }

  @override
  void dispose() {
    _settle();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SvgPicture(
      widget.bytesLoader,
      fit: widget.fit,
      imageBuilder: (_, child) {
        _settle();
        return child;
      },
      errorBuilder: (_, _, _) {
        _settle();
        return widget0;
      },
    );
  }
}
