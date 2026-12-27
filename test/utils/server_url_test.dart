import 'package:flutter_test/flutter_test.dart';
import 'package:kover/utils/server_url.dart';

void main() {
  test('normalizes scheme, host, default port and trailing slashes', () {
    expect(
      normalizeServerUrl('  HTTPS://Example.COM:443/kavita/// '),
      'https://example.com/kavita',
    );
    expect(normalizeServerUrl('http://Example.com:80/'), 'http://example.com');
  });

  test('preserves non-default ports, paths and queries', () {
    expect(
      normalizeServerUrl('http://Example.com:5000/Kavita/?x=1'),
      'http://example.com:5000/Kavita?x=1',
    );
  });

  test('rejects invalid or unsupported URLs', () {
    for (final value in [
      '',
      '   ',
      'example.com',
      'ftp://example.com',
      'https://',
    ]) {
      expect(
        () => normalizeServerUrl(value),
        throwsA(isA<FormatException>()),
        reason: value,
      );
    }
  });

  test('normalizes custom headers and drops blank entries', () {
    expect(
      normalizeCustomHeaders({
        ' Authorization ': ' Bearer token ',
        '': 'value',
        'Empty': ' ',
      }),
      {'Authorization': 'Bearer token'},
    );
  });
}
