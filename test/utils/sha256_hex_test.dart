import 'package:flutter_test/flutter_test.dart';
import 'package:kover/utils/sha256_hex.dart';

void main() {
  test('hashes empty, ascii, and utf-8 strings', () {
    expect(
      sha256Hex(''),
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    );
    expect(
      sha256Hex('abc'),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
    expect(
      sha256Hex('../Images/caf\u00e9 \u65e5\u672c\u8a9e \u{1F4D6}.png'),
      '992d31db99dcc00212a074bf540e8e5c78e107c11bcc28c1c32dfdea25fde805',
    );
  });

  test('hashes multi-block inputs across padding boundaries', () {
    expect(
      sha256Hex('a' * 55),
      '9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318',
    );
    expect(
      sha256Hex('a' * 56),
      'b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a',
    );
    expect(
      sha256Hex('a' * 64),
      'ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb',
    );
  });
}
