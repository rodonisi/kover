import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_widget_from_html/flutter_widget_from_html.dart';
import 'package:html/dom.dart' as dom;
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/css_engine.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/epub_anchor_target.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/factories/paginated_epub_widget_factory.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/paginated_epub_annotation.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/paginated_epub_page_content.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/paginated_epub_page_settings.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/preprocessing/epub_page_preprocessor.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/preprocessing/node_indexing_operation.dart';
import 'package:kover/utils/constants/html_constants.dart';
import 'package:kover/widgets/util/link_hit_region.dart';
import 'package:material_ui/material_ui.dart';

final _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);
final _altPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);
final _svgBytes = Uint8List.fromList(
  utf8.encode(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 50">'
    '<rect width="100" height="50" fill="#336699"/></svg>',
  ),
);
const _contentSettings = PaginatedEpubPageSettings(
  horizontalMarginSize: 0,
  verticalMarginSize: 0,
  fontSize: 14,
  paragraphSpacing: 0,
  lineHeight: 1.5,
  wordSpacing: 0,
  letterSpacing: 0,
  fontFamily: null,
  removeParagraphIndent: false,
  highlightResumePoint: false,
  canScroll: true,
  reduceAnimations: false,
  ignoreSafeArea: false,
  textAlignment: .left,
  mode: .horizontal,
);
const _annotationColor = Color(0xFFFF0000);
final _annotation = PaginatedEpubAnnotation(
  id: 1,
  serverId: 7,
  xpath: '//div/p[1]',
  endXpath: '//div/p[1]',
  selectedText: 'world',
  color: _annotationColor,
);

void main() {
  group('PaginatedEpubWidgetFactory', () {
    test('fits explicit image dimensions to the viewport', () {
      final element = dom.Element.tag('img')
        ..attributes.addAll({'width': '40', 'height': '100'});

      final styles = PaginatedEpubWidgetFactory(
        viewport: const Size(100, 80),
      ).customStylesBuilder(element);

      expect(styles?['width'], '32.0px');
      expect(styles?['height'], '80.0px');
      expect(styles?['max-height'], '80.0px');
    });

    test('caps images without dimensions at the viewport height', () {
      final element = dom.Element.tag('img')..attributes['src'] = 'image.png';

      final styles = PaginatedEpubWidgetFactory(
        viewport: const Size(100, 80),
      ).customStylesBuilder(element);

      expect(styles?.containsKey('width'), isFalse);
      expect(styles?.containsKey('height'), isFalse);
      expect(styles?['max-height'], '80.0px');
    });

    test('removes outer margins on split page edges', () {
      final start = dom.Element.tag('p')
        ..attributes[HtmlConstants.trimStartAttribute] = '';
      final end = dom.Element.tag('p')
        ..attributes[HtmlConstants.trimEndAttribute] = '';

      final factory = PaginatedEpubWidgetFactory();

      expect(factory.customStylesBuilder(start)?['margin-top'], '0');
      expect(factory.customStylesBuilder(end)?['margin-bottom'], '0');
    });

    testWidgets(
      'ignores wrapper spacing and width while keeping inherited styles',
      (tester) async {
        const html =
            '<style>.book-content { width: 50%; max-width: 200px; '
            'margin: 2em auto; margin-left: 4em; padding: 2em 1em 2em 70px; '
            'color: #123456; text-align: center; }</style>'
            '<p>Hello world</p>';

        await _pumpHtml(tester, html, const Size(800, 600));

        final paragraph = tester.renderObject<RenderParagraph>(
          find.byType(RichText),
        );
        expect(paragraph.size.width, 800);
        expect(tester.getTopLeft(find.byType(RichText)), Offset.zero);
        expect(
          tester.getSize(find.byType(HtmlWidget)).height,
          paragraph.size.height,
        );
        expect(paragraph.textAlign, TextAlign.center);
        expect(paragraph.text.style?.color, const Color(0xFF123456));
      },
    );

    group('resources', () {
      test('resolves bundled resource urls', () {
        final factory = PaginatedEpubWidgetFactory(
          resources: {
            '../Images/cover 1.png': _pngBytes,
            'OEBPS/diagram.svg#layer': _svgBytes,
          },
        );

        expect(
          factory.urlFull('../Images/cover 1.png'),
          '../Images/cover 1.png',
        );
        expect(
          factory.urlFull('OEBPS/diagram.svg#layer'),
          'OEBPS/diagram.svg#layer',
        );
        expect(factory.urlFull('OEBPS/missing.png'), isNull);
      });

      test('skips svg and unknown urls', () {
        final factory = PaginatedEpubWidgetFactory(
          resources: {
            'OEBPS/photo.png': _pngBytes,
            'OEBPS/empty.png': Uint8List(0),
            'OEBPS/icon.SVG?v=1#top': _svgBytes,
          },
        );

        final raster = factory.imageProviderFromNetwork('OEBPS/photo.png');
        expect(raster, isA<MemoryImage>());
        expect((raster! as MemoryImage).bytes, same(_pngBytes));
        expect(factory.imageProviderFromNetwork('OEBPS/empty.png'), isNull);
        expect(
          factory.imageProviderFromNetwork('OEBPS/icon.SVG?v=1#top'),
          isNull,
        );
        expect(
          factory.imageProviderFromNetwork('https://example.com/bg.svg'),
          isNull,
        );
        expect(factory.imageProviderFromNetwork('OEBPS/missing.png'), isNull);
        expect(
          factory.imageProviderFromNetwork('https://example.com/bg.png'),
          isA<NetworkImage>(),
        );
      });

      test('matches svg extension on path only', () {
        final factory = PaginatedEpubWidgetFactory(
          resources: {
            'OEBPS/photo.png?from=cover.svg': _pngBytes,
            '../Images/vec 1.SVG?x=1#id': _svgBytes,
          },
        );

        expect(
          factory.imageProviderFromNetwork('OEBPS/photo.png?from=cover.svg'),
          isA<MemoryImage>(),
        );
        expect(
          factory.imageProviderFromNetwork(
            'https://example.com/bg.png?source=cover.svg#icon.svg',
          ),
          isA<NetworkImage>(),
        );
        expect(
          factory.imageProviderFromNetwork('../Images/vec 1.SVG?x=1#id'),
          isNull,
        );
        expect(
          factory.imageProviderFromNetwork('https://example.com/bg.svg?v=1'),
          isNull,
        );
      });

      testWidgets('renders raster and svg resources', (tester) async {
        const html =
            '<div style="background-image: url(\'OEBPS/bg.svg\'); '
            'width: 80px; height: 40px"></div>'
            '<img src="../Images/fig 1.png" alt="Figure"/>'
            '<img src="../Images/vec 1.SVG?x=1#id" width="1000"/>'
            '<img src="OEBPS/broken.svg"/>';

        await _pumpHtml(
          tester,
          html,
          const Size(300, 600),
          resources: {
            'OEBPS/bg.svg': _svgBytes,
            '../Images/fig 1.png': _pngBytes,
            '../Images/vec 1.SVG?x=1#id': _svgBytes,
            'OEBPS/broken.svg': Uint8List.fromList(utf8.encode('<svg><bad')),
          },
          settleSvg: true,
        );

        expect(tester.takeException(), isNull);
        final image = tester.widget<Image>(find.byType(Image));
        expect(image.image, isA<MemoryImage>());
        expect(image.fit, BoxFit.contain);
        final svgFinder = find.byType(SvgPicture);
        expect(svgFinder, findsNWidgets(2));
        expect(tester.widget<SvgPicture>(svgFinder.first).fit, BoxFit.contain);
        expect(tester.getSize(svgFinder.first), const Size(300, 150));
        expect(tester.getSize(svgFinder.last), Size.zero);
      });

      testWidgets(
        'rebuilds images when resources map changes',
        (tester) async {
          const html =
              '<p>Hello <app-epub-highlight kover-annotation-id="1">'
              'world</app-epub-highlight><img src="OEBPS/fig.png"/></p>';
          final engine = CssEngine(root: dom.DocumentFragment.html(html));

          Future<void> pumpContent(
            Map<String, Uint8List> resources, {
            List<PaginatedEpubAnnotation> annotations = const [],
          }) async {
            await tester.pumpWidget(
              MaterialApp(
                home: Scaffold(
                  body: PaginatedEpubPageContent(
                    html: html,
                    settings: _contentSettings,
                    viewport: const Size(300, 600),
                    cssEngine: engine,
                    resources: resources,
                    annotations: annotations,
                  ),
                ),
              ),
            );
            await tester.pump();
          }

          await pumpContent({'OEBPS/fig.png': _pngBytes});
          final first = tester.widget<Image>(find.byType(Image)).image;
          expect((first as MemoryImage).bytes, same(_pngBytes));

          final updatedResources = {'OEBPS/fig.png': _altPngBytes};
          await pumpContent(updatedResources);
          final updated = tester.widget<Image>(find.byType(Image)).image;
          expect((updated as MemoryImage).bytes, same(_altPngBytes));
          expect(
            _textSpans(
              tester.widget<RichText>(find.byType(RichText)).text,
            ).map((span) => span.style?.background?.color),
            everyElement(isNull),
          );

          await pumpContent(updatedResources, annotations: [_annotation]);
          final highlighted =
              _textSpans(
                tester.widget<RichText>(find.byType(RichText)).text,
              ).firstWhere(
                (span) => span.text?.contains('world') == true,
              );
          expect(highlighted.style?.background?.color, _annotationColor);
        },
      );
    });
  });

  group('text indent', () {
    testWidgets('positive text-indent shifts the first line', (tester) async {
      const viewport = Size(300, 600);
      const html =
          '<p style="margin: 0; font-size: 10px; text-indent: 2em">'
          'Hello world</p>';

      await _pumpHtml(tester, html, viewport);

      final paragraph = tester.renderObject<RenderParagraph>(
        find.byType(RichText),
      );
      expect(paragraph.text.toPlainText().codeUnitAt(0), 0xFFFC);

      final firstGlyph = paragraph.getOffsetForCaret(
        const TextPosition(offset: 1),
        Rect.zero,
      );
      expect(firstGlyph.dx, greaterThanOrEqualTo(18));
    });

    testWidgets('remove paragraph indent suppresses the indent', (
      tester,
    ) async {
      const viewport = Size(300, 600);
      const html =
          '<p style="text-indent: 2em">'
          'Hello world</p>';

      await _pumpHtml(
        tester,
        html,
        viewport,
        removeParagraphIndent: true,
      );

      final paragraph = tester.renderObject<RenderParagraph>(
        find.byType(RichText),
      );
      expect(paragraph.text.toPlainText().codeUnitAt(0), isNot(0xFFFC));
    });
  });

  group('annotations', () {
    testWidgets('renders the configured highlight color', (tester) async {
      await _pumpHtml(
        tester,
        '<p>Hello <app-epub-highlight kover-annotation-id="1" '
        'style="background-color: blue">world</app-epub-highlight></p>',
        const Size(300, 600),
        annotations: [_annotation],
      );

      final richText = tester.widget<RichText>(find.byType(RichText));
      final highlighted = (richText.text as TextSpan).children!
          .whereType<TextSpan>()
          .firstWhere((span) => span.text?.contains('world') == true);
      expect(highlighted.style?.background?.color, _annotationColor);
    });

    testWidgets('leaves unknown annotation ids untouched', (tester) async {
      await _pumpHtml(
        tester,
        '<p>Hello <app-epub-highlight kover-annotation-id="99">'
        'world</app-epub-highlight></p>',
        const Size(300, 600),
        annotations: [_annotation],
      );

      final richText = tester.widget<RichText>(find.byType(RichText));
      expect(
        _textSpans(richText.text).map((span) => span.style?.background?.color),
        everyElement(isNull),
      );
    });

    testWidgets('reports a tap with the matching annotation', (tester) async {
      final tapped = <PaginatedEpubAnnotation>[];
      await _pumpHtml(
        tester,
        '<p>Hello <app-epub-highlight kover-annotation-id="1">'
        'world</app-epub-highlight></p>',
        const Size(300, 600),
        annotations: [_annotation],
        onAnnotationTap: tapped.add,
      );

      await tester.tapOnText(find.textRange.ofSubstring('world'));
      await tester.pumpAndSettle();

      expect(tapped, [_annotation]);
    });

    testWidgets('keeps nested links tappable', (tester) async {
      final tappedAnnotations = <PaginatedEpubAnnotation>[];
      final tappedAnchors = <EpubAnchorTarget>[];
      await _pumpHtml(
        tester,
        '<p>Hello <app-epub-highlight kover-annotation-id="1">'
        '<a href="#note">world</a></app-epub-highlight></p>',
        const Size(300, 600),
        annotations: [_annotation],
        onAnnotationTap: tappedAnnotations.add,
        onAnchorTap: tappedAnchors.add,
      );

      await tester.tapOnText(find.textRange.ofSubstring('world'));
      await tester.pumpAndSettle();

      expect(tappedAnnotations, isEmpty);
      expect(tappedAnchors.single.part, 'note');
    });

    testWidgets('keeps links tappable when they wrap an annotation', (
      tester,
    ) async {
      final tappedAnnotations = <PaginatedEpubAnnotation>[];
      final tappedAnchors = <EpubAnchorTarget>[];
      await _pumpHtml(
        tester,
        '<p><a href="#note"><app-epub-highlight kover-annotation-id="1">'
        'world</app-epub-highlight></a></p>',
        const Size(300, 600),
        annotations: [_annotation],
        onAnnotationTap: tappedAnnotations.add,
        onAnchorTap: tappedAnchors.add,
      );

      await tester.tapOnText(find.textRange.ofSubstring('world'));
      await tester.pumpAndSettle();

      expect(tappedAnnotations, isEmpty);
      expect(tappedAnchors.single.part, 'note');
    });

    testWidgets('renders block highlights as overlay-safe hit regions', (
      tester,
    ) async {
      await _pumpHtml(
        tester,
        '<app-epub-highlight kover-annotation-id="1" '
        'style="display: block; background-color: blue">'
        '<p>world</p></app-epub-highlight>',
        const Size(300, 600),
        annotations: [_annotation],
        onAnnotationTap: (_) {},
      );

      expect(find.byType(LinkHitRegion), findsOneWidget);
      expect(
        tester
            .widgetList<Container>(
              find.descendant(
                of: find.byType(HtmlWidget),
                matching: find.byType(Container),
              ),
            )
            .any(
              (container) => switch (container.decoration) {
                BoxDecoration(color: final color) => color == _annotationColor,
                _ => false,
              },
            ),
        isTrue,
      );
    });
  });

  group('anchors', () {
    testWidgets('reports same-page links to the callback', (tester) async {
      final targets = <EpubAnchorTarget>[];

      await _pumpHtml(
        tester,
        '<p><a href="#note">note</a></p>',
        const Size(300, 600),
        onAnchorTap: targets.add,
      );

      await tester.tapOnText(find.textRange.ofSubstring('note'));
      await tester.pumpAndSettle();

      expect(targets, hasLength(1));
      expect(targets.single.page, isNull);
      expect(targets.single.part, 'note');
    });

    testWidgets('reports backend page anchors to the callback', (tester) async {
      final targets = <EpubAnchorTarget>[];

      await _pumpHtml(
        tester,
        '<p><a href="javascript:void(0)" '
        'kavita-page="8" kavita-part="page_8">chapter</a></p>',
        const Size(300, 600),
        onAnchorTap: targets.add,
      );

      await tester.tapOnText(find.textRange.ofSubstring('chapter'));
      await tester.pumpAndSettle();

      expect(targets, hasLength(1));
      expect(targets.single.page, 8);
      expect(targets.single.part, 'page_8');
    });
  });
}

Future<void> _pumpHtml(
  WidgetTester tester,
  String html,
  Size viewport, {
  Map<String, Map<String, String>> additionalStyles = const {},
  Map<String, Uint8List> resources = const {},
  bool removeParagraphIndent = false,
  bool settleSvg = false,
  void Function(EpubAnchorTarget)? onAnchorTap,
  Iterable<PaginatedEpubAnnotation> annotations = const [],
  void Function(PaginatedEpubAnnotation)? onAnnotationTap,
}) async {
  final root = EpubPagePreprocessor(
    html: dom.DocumentFragment.html(html),
    operations: [NodeIndexingOperation()],
  ).process();
  final engine = CssEngine(root: root, additionalStyles: additionalStyles);

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: viewport.width,
          child: HtmlWidget(
            root.outerHtml,
            factoryBuilder: () => PaginatedEpubWidgetFactory(
              viewport: viewport,
              removeParagraphIndent: removeParagraphIndent,
              resources: resources,
              onAnchorTap: onAnchorTap,
              annotations: annotations,
              onAnnotationTap: onAnnotationTap,
            ),
            customStylesBuilder: (element) =>
                engine.stylesFor(element: element),
          ),
        ),
      ),
    ),
  );
  if (settleSvg) {
    for (
      var i = 0;
      i < 20 &&
          find
              .descendant(
                of: find.byType(SvgPicture),
                matching: find.byType(LimitedBox),
              )
              .evaluate()
              .isNotEmpty;
      i++
    ) {
      await tester.runAsync(pumpEventQueue);
      await tester.pump();
    }
  }
  await tester.pumpAndSettle();
}

Iterable<TextSpan> _textSpans(InlineSpan span) sync* {
  if (span is! TextSpan) return;
  yield span;
  for (final child in span.children ?? const <InlineSpan>[]) {
    yield* _textSpans(child);
  }
}
