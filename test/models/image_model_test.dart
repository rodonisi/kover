import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart';
import 'package:kover/models/encoded_bytes.dart';
import 'package:kover/models/image_model.dart';
import 'package:kover/models/page_content.dart';
import 'package:kover/models/pdf_model.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page/paginated_epub_page_settings.dart';
import 'package:kover/pages/reader/epub_reader/paginated_epub_page_provider.dart';
import 'package:kover/utils/extensions/image_model.dart';
import 'package:kover/utils/extensions/pdf_model.dart';
import 'package:pdfrx/pdfrx.dart';

const _epubSettings = PaginatedEpubPageSettings(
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

void main() {
  test('compares sampled bytes across empty and mutated positions', () {
    final emptyA = EncodedBytes(Uint8List(0));
    final emptyB = EncodedBytes(Uint8List(0));
    final base = EncodedBytes(Uint8List.fromList([10, 20, 30, 40, 50]));
    final same = EncodedBytes(Uint8List.fromList([10, 20, 30, 40, 50]));
    final startDiff = EncodedBytes(Uint8List.fromList([99, 20, 30, 40, 50]));
    final midDiff = EncodedBytes(Uint8List.fromList([10, 20, 99, 40, 50]));
    final endDiff = EncodedBytes(Uint8List.fromList([10, 20, 30, 40, 99]));
    final lenDiff = EncodedBytes(Uint8List.fromList([10, 20, 30, 40]));

    expect(emptyA, equals(emptyB));
    expect(emptyA.hashCode, equals(emptyB.hashCode));
    expect(base, equals(same));
    expect(base.hashCode, equals(same.hashCode));
    expect(base, isNot(equals(startDiff)));
    expect(base, isNot(equals(midDiff)));
    expect(base, isNot(equals(endDiff)));
    expect(base, isNot(equals(lenDiff)));
  });

  test('compares image and pdf variants and builds providers and refs', () {
    final payload = EncodedBytes(Uint8List.fromList([1, 2, 3, 4]));
    final imgBytes = ImageModel(data: payload);
    const imgFile = ImageModel.file(path: 'chapters/1/0');
    final pdfBytes = PdfModel(data: payload);
    const pdfFile = PdfModel.file(path: 'chapters/2/0');

    expect(
      imgBytes,
      ImageModel(data: EncodedBytes(Uint8List.fromList([1, 2, 3, 4]))),
    );
    expect(imgFile, const ImageModel.file(path: 'chapters/1/0'));
    expect(imgFile, isNot(const ImageModel.file(path: 'chapters/1/1')));
    expect(imgBytes, isNot(equals(imgFile)));
    expect(imgBytes.imageProvider(), isA<MemoryImage>());
    expect(imgFile.imageProvider(cacheWidth: 200), isA<ResizeImage>());
    expect(pdfBytes, isNot(equals(pdfFile)));
    expect(pdfBytes.documentRef(sourceName: '2'), isA<PdfDocumentRefData>());
    expect(pdfFile.documentRef(sourceName: '2'), isA<PdfDocumentRefFile>());
  });

  test('builds uri pdf document ref with redacted key and headers', () {
    final uri = Uri.parse(
      'https://kavita.example/api/Reader/pdf?chapterId=2&apiKey=secret',
    );
    final rotated = Uri.parse(
      'https://kavita.example/api/Reader/pdf?chapterId=2&apiKey=next',
    );
    final model = PdfModel.uri(
      uri: uri,
      headers: const {'x-api-key': 'secret', 'X-Proxy': 'a'},
    );
    final sameCase = PdfModel.uri(
      uri: uri,
      headers: const {'X-Api-Key': 'secret', 'x-proxy': 'a'},
    );
    final rotatedModel = PdfModel.uri(
      uri: rotated,
      headers: const {'x-api-key': 'next', 'X-Proxy': 'a'},
    );

    final ref = model.documentRef(sourceName: '2') as PdfDocumentRefUri;
    final sameRef = sameCase.documentRef(sourceName: '2') as PdfDocumentRefUri;
    final rotatedRef =
        rotatedModel.documentRef(sourceName: '2') as PdfDocumentRefUri;
    final noHeadersRef = PdfModel.uri(
      uri: uri,
    ).documentRef(sourceName: '2') as PdfDocumentRefUri;

    expect(ref.uri, uri);
    expect(ref.preferRangeAccess, isTrue);
    expect(ref.headers, const {'x-api-key': 'secret', 'X-Proxy': 'a'});
    expect(noHeadersRef.headers, isNull);
    expect(ref.key.sourceName, '2');
    expect(ref.key.toString(), isNot(contains('secret')));
    expect(ref.key, sameRef.key);
    expect(ref.key, isNot(rotatedRef.key));
  });

  test('preserves resource map identity on page content models', () {
    final root = DocumentFragment();
    final resources = Map<String, EncodedBytes>.unmodifiable({
      'img/a.bin': EncodedBytes(Uint8List.fromList([1, 2, 3])),
    });
    final content = PageContent(
      root: root,
      fonts: const [],
      resources: resources,
    );
    final pageModel = PaginatedEpubPageModel(
      html: root,
      settings: _epubSettings,
      resumeScrollId: null,
      resources: resources,
    );

    expect(identical(content.resources, resources), isTrue);
    expect(identical(content.resources, content.resources), isTrue);
    expect(identical(pageModel.resources, resources), isTrue);
    expect(identical(pageModel.resources, pageModel.resources), isTrue);
    expect(
      content,
      PageContent(
        root: root,
        fonts: const [],
        resources: {
          'img/a.bin': EncodedBytes(Uint8List.fromList([1, 2, 3])),
        },
      ),
    );
    expect(
      content,
      isNot(
        PageContent(
          root: root,
          fonts: const [],
          resources: {
            'img/a.bin': EncodedBytes(Uint8List.fromList([1, 9, 3])),
          },
        ),
      ),
    );
  });
}
