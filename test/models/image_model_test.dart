import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/models/image_model.dart';
import 'package:kover/utils/extensions/image_model.dart';
import 'package:path/path.dart' as p;

final _sample2x3Png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAIAAAA2iEnWAAAAEElEQVR42mMwTpsJRAwoFABI/wctc4Pv/QAAAABJRU5ErkJggg==',
);

void main() {
  test('compares sampled bytes and file paths', () {
    final emptyA = ImageModel(data: Uint8List(0));
    final emptyB = ImageModel(data: Uint8List(0));
    final first = ImageModel(data: Uint8List.fromList([10, 20, 30, 40, 50]));
    final same = ImageModel(data: Uint8List.fromList([10, 20, 30, 40, 50]));
    final midDiff = ImageModel(
      data: Uint8List.fromList([10, 20, 99, 40, 50]),
    );
    const fileA = ImageModel.file(path: 'chapters/1/0');
    const fileB = ImageModel.file(path: 'chapters/1/0');
    const fileDiff = ImageModel.file(path: 'chapters/1/1');

    expect(emptyA, equals(emptyB));
    expect(emptyA.hashCode, equals(emptyB.hashCode));
    expect(first, equals(same));
    expect(first.hashCode, equals(same.hashCode));
    expect(first, isNot(equals(midDiff)));
    expect(fileA, equals(fileB));
    expect(fileA.hashCode, equals(fileB.hashCode));
    expect(fileA, isNot(equals(fileDiff)));
    expect(first, isNot(equals(fileA)));
  });

  test(
    'decodes byte and file images and surfaces errors',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final tempDir = await Directory.systemTemp.createTemp('kover_img_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final file = File(p.join(tempDir.path, 'page.png'));
      await file.writeAsBytes(_sample2x3Png);
      final corrupt = File(p.join(tempDir.path, 'corrupt.png'));
      await corrupt.writeAsBytes(const [1, 2, 3, 4]);

      final bytesSize = await ImageModel(data: _sample2x3Png).decodeImage(
        (image) => Size(image.width.toDouble(), image.height.toDouble()),
      );
      final fileSize = await ImageModel.file(path: file.path).decodeImage(
        (image) => Size(image.width.toDouble(), image.height.toDouble()),
      );

      expect(bytesSize, const Size(2, 3));
      expect(fileSize, const Size(2, 3));
      await expectLater(
        ImageModel(
          data: Uint8List.fromList(const [1, 2, 3, 4]),
        ).decodeImage((image) => image.width),
        throwsA(anything),
      );
      await expectLater(
        ImageModel.file(path: corrupt.path).decodeImage((image) => image.width),
        throwsA(anything),
      );
    },
  );
}
