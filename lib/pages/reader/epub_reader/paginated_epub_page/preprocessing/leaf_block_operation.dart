import 'package:html/dom.dart' as dom;
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/preprocessing/epub_page_preprocessor_operation.dart';
import 'package:kover/utils/constants/html_constants.dart';
import 'package:kover/utils/extensions/document_fragment.dart';

/// Marks leaf text blocks (blocks with visible text and no block-level
/// children) with [HtmlConstants.leafBlockClass].
final class LeafBlockOperation extends EpubPagePreprocessorOperation {
  final _stack = <_ElementState>[];
  var _skipDepth = 0;

  @override
  void start(dom.DocumentFragment root) {
    _stack.clear();
    _skipDepth = 0;
  }

  @override
  void enter(dom.Element element) {
    final localName = element.localName;
    if (localName == 'style' || localName == 'script') {
      _skipDepth++;
      _stack.add(_ElementState());
      return;
    }

    if (_skipDepth == 0 && !_isInline(localName) && _stack.isNotEmpty) {
      _stack.last.hasBlockChild = true;
    }

    _stack.add(_ElementState());
  }

  @override
  void text(dom.Text text) {
    if (_skipDepth > 0 || _stack.isEmpty) return;

    if (text.hasText) {
      _stack.last.hasText = true;
    }
  }

  @override
  void exit(dom.Element element) {
    final state = _stack.removeLast();
    final localName = element.localName;

    if (localName == 'style' || localName == 'script') {
      _skipDepth--;
      return;
    }

    if (_skipDepth > 0) return;

    if (_isInline(localName)) {
      if (_stack.isNotEmpty) {
        if (state.hasText) _stack.last.hasText = true;
        if (state.hasBlockChild) _stack.last.hasBlockChild = true;
      }
      return;
    }

    if (state.hasBlockChild || !state.hasText) return;
    if (element.classes.contains(HtmlConstants.koverWrapperClass)) return;

    element.classes.add(HtmlConstants.leafBlockClass);
  }

  static bool _isInline(String? localName) =>
      localName == 'br' ||
      localName == 'img' ||
      HtmlConstants.inlineTags.contains(localName);
}

final class _ElementState {
  var hasBlockChild = false;
  var hasText = false;
}
