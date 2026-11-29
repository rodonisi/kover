import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/preprocessing/epub_page_preprocessor.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/preprocessing/leaf_block_operation.dart';
import 'package:kover/utils/constants/html_constants.dart';

void main() {
  group('LeafBlockOperation', () {
    test('marks paragraphs and leaf text divs without marking wrappers', () {
      final root = _process(
        '<div class="chapter">'
        '<p>Paragraph <em>text</em></p>'
        '<div>Leaf div<br>second line</div>'
        '<div><span>Inline wrapped</span></div>'
        '<div class="nested"><p>Inside wrapper</p></div>'
        '</div>',
      );

      final leaves = root.querySelectorAll('.${HtmlConstants.leafBlockClass}');
      expect(
        leaves.map((element) => element.text),
        [
          'Paragraph text',
          'Leaf divsecond line',
          'Inline wrapped',
          'Inside wrapper',
        ],
      );
      expect(
        root
            .querySelector('.chapter')!
            .classes
            .contains(HtmlConstants.leafBlockClass),
        isFalse,
      );
      expect(
        root
            .querySelector('.nested')!
            .classes
            .contains(HtmlConstants.leafBlockClass),
        isFalse,
      );
    });

    test('skips empty, image-only, style, and wrapper elements', () {
      final root = _process(
        '<div>'
        '<style>div { color: red; }</style>'
        '<div class="empty">   </div>'
        '<div class="image"><img src="a.png"></div>'
        '<div class="caption"><img src="icon.png"> Caption</div>'
        '</div>',
      );

      final leaves = root.querySelectorAll('.${HtmlConstants.leafBlockClass}');
      expect(leaves.map((element) => element.className), [
        'caption ${HtmlConstants.leafBlockClass}',
      ]);
    });
  });
}

dom.DocumentFragment _process(String html) {
  return EpubPagePreprocessor(
    html: dom.DocumentFragment.html(html),
    operations: [LeafBlockOperation()],
  ).process();
}
