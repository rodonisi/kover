import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart';
import 'package:kover/utils/epub_font_parser.dart';
import 'package:kover/utils/epub_resource_normalizer.dart';

void main() {
  test('rewrites img book-resources urls and strips malformed ones', () {
    final fragment = parseFragment('''
      <img alt="missing-src">
      <img src="api/Book/12/book-resources?file=OEBPS%2FImages%2Fcover+1%2B2.png&amp;apiKey=sec-1">
      <img src="https://kavita.example.com/sub/api/Book/12/book-resources?apiKey=sec-2&amp;file=..%2FImages%2F%E6%97%A5%E6%9C%AC%E8%AA%9E+%F0%9F%93%96.webp">
      <img src="//cdn.kavita.local:5000/api/Book/12/book-resources?file=OEBPS/icon.svg%23id&amp;apiKey=sec-3">
      <img src="https://kavita.example.com/api/Book/12/book-resources?apiKey=sec-leak">
      <img src="https://kavita.example.com/api/Book/12/book-resources?file=%ZZ&amp;apiKey=sec-badpct">
      <img src="https://kavita.example.com/api/Book/12/book-resources?file=OEBPS%2Fbad%22.png&amp;apiKey=sec-ocf">
      <img src="https://kavita.example.com/api/Book/12/book-resources?file=OEBPS%2Ftag%3C1%3E.png&amp;apiKey=sec-angle">
      <img src="https://publisher.example.org/logo.png">
    ''');

    EpubResourceNormalizer.normalize(fragment);
    final imgs = fragment.querySelectorAll('img');

    expect(imgs.map((e) => e.attributes['src']).toList(), [
      null,
      'OEBPS/Images/cover 1+2.png',
      '../Images/\u65e5\u672c\u8a9e \u{1F4D6}.webp',
      'OEBPS/icon.svg#id',
      null,
      null,
      null,
      null,
      'https://publisher.example.org/logo.png',
    ]);
    expect(fragment.outerHtml, isNot(contains('kavita')));
    expect(fragment.outerHtml, isNot(contains('sec-')));
  });

  test('unwraps single-image svgs and normalizes bare image tags', () {
    final fragment = parseFragment('''
      <svg class="bleed" style="background: url(api/Book/1/book-resources?file=OEBPS/wrap.png&amp;apiKey=sec-w)"><image xlink:href="api/Book/1/book-resources?file=p1.jpg&amp;apiKey=sec-a" width="600" height="800" class="fit" style="border: 0"/></svg>
      <div><svg><title>Cover</title><image href="api/Book/1/book-resources?file=cover.jpg&amp;apiKey=sec-b"/></svg></div>
      <svg viewBox="0 0 100 50"><rect width="100" height="50"/><path d="M0 0L10 10"/></svg>
      <svg viewBox="0 0 100 50"><rect width="10" height="10"/><path d="M0 0L5 5"/><image href="api/Book/1/book-resources?file=tex.png&amp;apiKey=sec-c" xlink:href="https://kavita.local/api/Book/1/book-resources?apiKey=sec-d"/></svg>
      <svg><image width="50" height="50"/></svg>
      <image xlink:href="api/Book/1/book-resources?file=standalone.png&amp;apiKey=sec-e" width="50"/>
      <image href="api/Book/1/book-resources?file=top-href.png&amp;apiKey=sec-f" xlink:href="https://kavita.local/api/Book/1/book-resources?apiKey=sec-g"/>
      <image xlink:href="https://kavita.local/api/Book/1/book-resources?apiKey=sec-h"/>
    ''');

    final once = EpubResourceNormalizer.normalize(fragment).outerHtml;
    final twice = EpubResourceNormalizer.normalize(
      parseFragment(once),
    ).outerHtml;
    final reparsed = parseFragment(once);

    final imgs = reparsed.querySelectorAll('img');
    expect(twice, once);
    expect(imgs.map((e) => e.attributes['src']).toList(), [
      'p1.jpg',
      'cover.jpg',
      'standalone.png',
      'top-href.png',
      null,
    ]);
    expect(
      imgs.any(
        (e) =>
            e.attributes.containsKey('href') ||
            e.attributes.containsKey('xlink:href'),
      ),
      isFalse,
    );
    expect(imgs.first.parent?.attributes['class'], 'bleed');
    expect(
      imgs.first.parent?.attributes['style'],
      contains('url("OEBPS/wrap.png")'),
    );

    final svgs = reparsed.querySelectorAll('svg');
    expect(svgs, hasLength(3));
    expect(svgs[0].querySelectorAll('rect, path'), hasLength(2));
    expect(svgs[1].querySelector('image')?.attributes['href'], 'tex.png');
    expect(once, isNot(contains('sec-')));
  });

  test('unwraps single backdrop-rect svgs and normalizes svg styles', () {
    final fragment = parseFragment('''
      <svg><rect/><image href="api/Book/2/book-resources?file=OEBPS/bare-rect.jpg&amp;apiKey=sec-1"/></svg>
      <svg viewBox="0 0 600 800"><title>Part 1</title><rect fill="#000007" height="100%" width="600" x="0" y="0"/><desc>Bleed</desc><image height="800" width="600" xlink:href="api/Book/2/book-resources?file=OEBPS/part1.jpg&amp;apiKey=sec-2"/></svg>
      <svg viewBox="0 0 100 100"><rect width="50" height="50"/><rect x="50" width="50" height="50"/><image href="api/Book/2/book-resources?file=OEBPS/two-rects.png&amp;apiKey=sec-3"/></svg>
      <svg viewBox="0 0 100 100"><rect width="100" height="100"/><circle cx="50" cy="50" r="20"/><image href="api/Book/2/book-resources?file=OEBPS/rect-circle.png&amp;apiKey=sec-4"/></svg>
      <svg viewBox="0 0 100 100"><image href="api/Book/2/book-resources?file=OEBPS/callout.png&amp;apiKey=sec-5"/><rect x="10" y="10" width="20" height="20" fill="none" stroke="red"/></svg>
      <svg viewBox="0 0 100 100"><style>.svg-bg { background-image: url("api/Book/2/book-resources?apiKey=sec-6&amp;file=OEBPS%2Fsvg%26bg.png"); }</style><path d="M0 0L10 10"/></svg>
    ''');

    EpubResourceNormalizer.normalize(fragment);

    expect(
      fragment.querySelectorAll('img').map((e) => e.attributes['src']),
      ['OEBPS/bare-rect.jpg', 'OEBPS/part1.jpg'],
    );
    final svgs = fragment.querySelectorAll('svg');
    expect(svgs, hasLength(4));
    expect(
      svgs.take(3).map((s) => s.querySelector('image')?.attributes['href']),
      ['OEBPS/two-rects.png', 'OEBPS/rect-circle.png', 'OEBPS/callout.png'],
    );
    expect(
      EpubResourceNormalizer.collectEpubImageKeys(fragment),
      {'OEBPS/bare-rect.jpg', 'OEBPS/part1.jpg', 'OEBPS/svg&bg.png'},
    );
    expect(fragment.outerHtml, isNot(contains('sec-')));
  });

  test('preserves non-kavita urls and strips nested book-resources', () {
    final fragment = parseFragment('''
      <style>
        .cite::after { content: "api/Book/4/book-resources?file=OEBPS/fig.png"; }
        .ext-bg { background-image: url("https://publisher.example.org/book-resources?file=promo.png"); }
      </style>
      <img src="https://publisher.example.org/book-resources">
      <img src="https://publisher.example.org/catalog/book-resources?file=promo.png">
      <img src="//cdn.publisher.example.org/book-resources/">
      <img src="/book-resources?id=1">
      <img src="api/Book/4/book-resources?file=OEBPS%2Fbook-resources%2Fnested.svg%3Fv%3D1%23layer&amp;apiKey=sec-seg">
      <img src="api/Book/4/book-resources?file=api%2FBook%2F4%2Fbook-resources%3Ffile%3DOEBPS%2Fnested.png%26apiKey%3Dsec-nest&amp;apiKey=sec-outer">
    ''');

    final once = EpubResourceNormalizer.normalize(fragment).outerHtml;
    final twice = EpubResourceNormalizer.normalize(
      parseFragment(once),
    ).outerHtml;
    final reparsed = parseFragment(once);
    final imgs = reparsed.querySelectorAll('img');

    expect(twice, once);
    expect(imgs.take(5).map((e) => e.attributes['src']), [
      'https://publisher.example.org/book-resources',
      'https://publisher.example.org/catalog/book-resources?file=promo.png',
      '//cdn.publisher.example.org/book-resources/',
      '/book-resources?id=1',
      'OEBPS/book-resources/nested.svg?v=1#layer',
    ]);
    expect(imgs[5].attributes.containsKey('src'), isFalse);
    expect(
      reparsed.querySelector('style')!.text,
      contains('content: "api/Book/4/book-resources?file=OEBPS/fig.png"'),
    );
    expect(
      reparsed.querySelector('style')!.text,
      contains(
        'url("https://publisher.example.org/book-resources?file=promo.png")',
      ),
    );
    expect(once, isNot(contains('sec-')));
  });

  test('normalizes styles and strips import rules', () {
    final fragment = parseFragment('''
      <style>
        @import url("https://kavita.example.com/api/Book/9/book-resources?file=OEBPS/dead.css&apiKey=sec-imp");
        @import "https://kavita.example.com/api/Book/9/book-resources?apiKey=sec-imp2";
        @font-face {
          font-family: "Chapter Serif";
          src: url('https://kavita.example.com/api/Book/9/book-resources?apiKey=sec-font&file=..%2FFonts%2FSerif+Regular.otf'),
               url('https://kavita.example.com/api/Book/9/book-resources?apiKey=sec-badfont'),
               url('https://kavita.example.com/api/Book/9/book-resources?file=Fonts%2Fbad%3C1%3E.otf&apiKey=sec-anglefont');
        }
        .banner {
          background-image: url("https://kavita.example.com/api/Book/9/book-resources?file=OEBPS%2Fkid%27s+(1).png&apiKey=sec-bg");
        }
        .broken {
          color: red;
          background: #fff url("https://kavita.example.com/api/Book/9/book-resources?apiKey=sec-broken") no-repeat;
          background-image: url("https://kavita.example.com/api/Book/9/book-resources?file=OEBPS%2Fbad%22%5C%0A.png&apiKey=sec-ocf"),
                            url("https://kavita.example.com/api/Book/9/book-resources?file=OEBPS%2Fa%3Cb%3Ec.png&apiKey=sec-anglebg");
        }
      </style>
      <div class="banner">text</div>
      <div class="broken">fallback</div>
      <div id="inline" style="background: url('api/Book/9/book-resources?file=OEBPS%2Finline+bg.svg&amp;apiKey=sec-inl') center"></div>
    ''');

    EpubResourceNormalizer.normalize(fragment);

    expect(fragment.outerHtml, isNot(contains('@import')));
    expect(fragment.outerHtml, isNot(contains('kavita')));
    expect(fragment.outerHtml, isNot(contains('sec-')));

    final fonts = EpubFontParser.parse(fragment.querySelectorAll('style'));
    expect(fonts.map((f) => f.url), ['../Fonts/Serif Regular.otf']);
    expect(
      fragment.querySelector('#inline')?.attributes['style'],
      contains('url("OEBPS/inline bg.svg")'),
    );
    expect(
      EpubResourceNormalizer.collectEpubImageKeys(fragment),
      {"OEBPS/kid's (1).png", 'OEBPS/inline bg.svg'},
    );
  });

  test('collects local image and background keys only', () {
    final fragment = parseFragment('''
      <style>
        @font-face {
          font-family: Body;
          src: url("api/Book/3/book-resources?file=Fonts/Body.ttf&apiKey=sec-1");
        }
        .card {
          background-image: url("api/Book/3/book-resources?file=Images%2Fbg+%271%27+(a).png&apiKey=sec-2");
          list-style-image: url("Images/bullet.png");
        }
        .ext {
          background: url("https://cdn.example.org/remote.png"),
                      url("//cdn.example.org/proto.png"),
                      url("data:image/png;base64,AAAA"),
                      url("api/Book/3/book-resources?file=Images%2Fbad%5C.png&apiKey=sec-bad");
        }
      </style>
      <img src="api/Book/3/book-resources?file=Images/hero+1.jpg&amp;apiKey=sec-3">
      <img src="api/Book/3/book-resources?file=Images/hero+1.jpg&amp;apiKey=sec-4">
      <img src="https://cdn.example.org/ext.jpg">
      <img src="data:image/gif;base64,R0lGODlhAQABAAAAACw=">
      <div style="background: #000 url('api/Book/3/book-resources?file=../Images/inline.svg%23top&amp;apiKey=sec-5')"></div>
    ''');

    EpubResourceNormalizer.normalize(fragment);
    final keys = EpubResourceNormalizer.collectEpubImageKeys(fragment);

    expect(keys.toList(), [
      'Images/hero 1.jpg',
      "Images/bg '1' (a).png",
      '../Images/inline.svg#top',
    ]);
  });

  test('wraps inline svg images in a span inside paragraphs', () {
    final fragment = EpubResourceNormalizer.normalize(
      parseFragment(
        '<p class="body">Before '
        '<svg viewBox="0 0 20 20"><image xlink:href="api/Book/1/book-resources?file=OEBPS%2Fgaiji.png&amp;apiKey=sec-g"/></svg>'
        ' after</p>'
        '<svg viewBox="0 0 20 20"><image xlink:href="api/Book/1/book-resources?file=OEBPS%2Fblock.png&amp;apiKey=sec-b"/></svg>',
      ),
    );

    expect(
      fragment.querySelector('p > span > img')?.attributes['src'],
      'OEBPS/gaiji.png',
    );
    expect(fragment.querySelector('p > div'), isNull);
    expect(
      fragment.querySelector('div > img')?.attributes['src'],
      'OEBPS/block.png',
    );
  });

  test('preserves svg and distinct image ids when unwrapping', () {
    final fragment = EpubResourceNormalizer.normalize(
      parseFragment('''
        <svg id="svg-only"><image xlink:href="api/Book/1/book-resources?file=a.jpg&amp;apiKey=k"/></svg>
        <svg><image id="img-only" xlink:href="api/Book/1/book-resources?file=b.jpg&amp;apiKey=k"/></svg>
        <p><svg id="wrap-id"><image id="inner-id" href="api/Book/1/book-resources?file=c.jpg&amp;apiKey=k"/></svg></p>
        <svg id="same-id"><image id="same-id" href="api/Book/1/book-resources?file=d.jpg&amp;apiKey=k"/></svg>
      '''),
    );

    final wrappers = fragment.children;
    expect(wrappers[0].attributes['id'], 'svg-only');
    expect(
      wrappers[0].querySelector('img')?.attributes.containsKey('id'),
      isFalse,
    );

    expect(wrappers[1].attributes.containsKey('id'), isFalse);
    expect(wrappers[1].querySelector('img')?.attributes['id'], 'img-only');

    expect(fragment.querySelector('p > span')?.attributes['id'], 'wrap-id');
    expect(
      fragment.querySelector('p > span > img')?.attributes['id'],
      'inner-id',
    );

    expect(wrappers[3].attributes['id'], 'same-id');
    expect(
      wrappers[3].querySelector('img')?.attributes.containsKey('id'),
      isFalse,
    );
  });
}
