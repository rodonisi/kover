import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/models/font_face.dart';
import 'package:kover/riverpod/repository/font_repository.dart';
import 'package:kover/sync/book_sync_operations.dart';
import 'package:kover/utils/cancellation_token.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import '../../utils/storage/memory_storage_adapter.dart';
import 'font_repository_test.mocks.dart';

@GenerateNiceMocks([MockSpec<BookSyncOperations>()])
void main() {
  late MemoryStorageAdapter storage;
  late MockBookSyncOperations client;
  late FontRepository repository;

  const face = FontFace(family: 'TestFont', url: 'fonts/regular.ttf');
  final fontBytes = Uint8List.fromList([1, 2, 3]);

  setUp(() {
    storage = MemoryStorageAdapter();
    client = MockBookSyncOperations();
    repository = FontRepository(storage: storage, client: client);
  });

  group('FontRepository', () {
    group('getFontData', () {
      test(
        'when the font is cached, then returns the cached bytes',
        () async {
          final key = StorageAdapter.chapterResourceKey(
            7,
            sha256.convert(utf8.encode(face.url)).toString(),
          );
          await storage.writeBytes(key, Uint8List.fromList([9, 9]));

          final data = await repository.getFontData(chapterId: 7, font: face);

          expect(data, Uint8List.fromList([9, 9]));
          verifyNever(
            client.getBookResource(
              chapterId: anyNamed('chapterId'),
              file: anyNamed('file'),
            ),
          );
        },
      );

      test(
        'when the font is cached and offline, then returns the cached bytes without fetching',
        () async {
          final key = StorageAdapter.chapterResourceKey(
            7,
            sha256.convert(utf8.encode(face.url)).toString(),
          );
          await storage.writeBytes(key, Uint8List.fromList([9, 9]));
          final data = await repository.getFontData(
            chapterId: 7,
            font: face,
            allowFetch: false,
          );

          expect(data, Uint8List.fromList([9, 9]));
          verifyNever(
            client.getBookResource(
              chapterId: anyNamed('chapterId'),
              file: anyNamed('file'),
            ),
          );
        },
      );

      test(
        'when the font is missing and offline, then returns null without fetching',
        () async {
          expect(
            await repository.getFontData(
              chapterId: 7,
              font: face,
              allowFetch: false,
            ),
            isNull,
          );
          verifyNever(
            client.getBookResource(
              chapterId: anyNamed('chapterId'),
              file: anyNamed('file'),
            ),
          );
        },
      );

      test(
        'when the font is not cached, then fetches and returns its bytes',
        () async {
          final otherKey = StorageAdapter.chapterResourceKey(
            1,
            sha256.convert(utf8.encode(face.url)).toString(),
          );
          await storage.writeBytes(otherKey, Uint8List.fromList([9, 9]));
          when(
            client.getBookResource(chapterId: 2, file: face.url),
          ).thenAnswer((_) async => fontBytes);

          final data = await repository.getFontData(chapterId: 2, font: face);

          expect(data, fontBytes);
          verify(client.getBookResource(chapterId: 2, file: face.url))
              .called(1);
          expect(
            await storage.exists(
              StorageAdapter.chapterResourceKey(
                2,
                sha256.convert(utf8.encode(face.url)).toString(),
              ),
            ),
            isFalse,
          );
        },
      );

      test(
        'when the fetch fails, then returns null',
        () async {
          when(
            client.getBookResource(chapterId: 7, file: face.url),
          ).thenAnswer((_) async => null);

          expect(
            await repository.getFontData(chapterId: 7, font: face),
            isNull,
          );
        },
      );

      test('skips external font urls', () async {
        for (final url in [
          'https://cdn.example/f.ttf',
          '//cdn.example/f.ttf',
          'data:font/ttf;base64,AAAA',
        ]) {
          expect(
            await repository.getFontData(
              chapterId: 7,
              font: FontFace(family: 'Ext', url: url),
            ),
            isNull,
          );
        }
        verifyNever(
          client.getBookResource(
            chapterId: anyNamed('chapterId'),
            file: anyNamed('file'),
          ),
        );
      });
    });

    group('saveFonts', () {
      test(
        'when a font is new, then fetches and persists it',
        () async {
          when(
            client.getBookResource(
              chapterId: 4,
              file: face.url,
              cancellationToken: anyNamed('cancellationToken'),
            ),
          ).thenAnswer((_) async => fontBytes);

          await repository.saveFonts(chapterId: 4, fonts: [face]);

          final key = StorageAdapter.chapterResourceKey(
            4,
            sha256.convert(utf8.encode(face.url)).toString(),
          );
          expect(await storage.readBytes(key), fontBytes);
        },
      );

      test(
        'when a font is already cached, then does not fetch it again',
        () async {
          final key = StorageAdapter.chapterResourceKey(
            4,
            sha256.convert(utf8.encode(face.url)).toString(),
          );
          await storage.writeBytes(key, fontBytes);

          await repository.saveFonts(chapterId: 4, fonts: [face]);

          verifyNever(
            client.getBookResource(
              chapterId: anyNamed('chapterId'),
              file: anyNamed('file'),
              cancellationToken: anyNamed('cancellationToken'),
            ),
          );
        },
      );

      test(
        'when a fetch fails, then still saves the remaining fonts',
        () async {
          const otherFace = FontFace(
            family: 'OtherFont',
            url: 'fonts/other.ttf',
          );
          const extFace = FontFace(
            family: 'ExtFont',
            url: 'https://cdn.example/ext.ttf',
          );
          when(
            client.getBookResource(
              chapterId: 4,
              file: face.url,
              cancellationToken: anyNamed('cancellationToken'),
            ),
          ).thenAnswer((_) async => null);
          when(
            client.getBookResource(
              chapterId: 4,
              file: otherFace.url,
              cancellationToken: anyNamed('cancellationToken'),
            ),
          ).thenAnswer((_) async => fontBytes);

          await repository.saveFonts(
            chapterId: 4,
            fonts: [extFace, face, otherFace],
          );

          expect(
            await storage.exists(
              StorageAdapter.chapterResourceKey(
                4,
                sha256.convert(utf8.encode(extFace.url)).toString(),
              ),
            ),
            isFalse,
          );
          expect(
            await storage.exists(
              StorageAdapter.chapterResourceKey(
                4,
                sha256.convert(utf8.encode(face.url)).toString(),
              ),
            ),
            isFalse,
          );
          expect(
            await storage.exists(
              StorageAdapter.chapterResourceKey(
                4,
                sha256.convert(utf8.encode(otherFace.url)).toString(),
              ),
            ),
            isTrue,
          );
        },
      );

      test(
        'when two fonts share an url, then only one file and one fetch happen',
        () async {
          when(
            client.getBookResource(
              chapterId: 4,
              file: face.url,
              cancellationToken: anyNamed('cancellationToken'),
            ),
          ).thenAnswer((_) async => fontBytes);

          await repository.saveFonts(
            chapterId: 4,
            fonts: [
              face,
              FontFace(family: 'SameFile', weight: 700, url: face.url),
            ],
          );

          verify(
            client.getBookResource(
              chapterId: 4,
              file: face.url,
              cancellationToken: anyNamed('cancellationToken'),
            ),
          ).called(1);
          expect(
            await storage.exists(
              StorageAdapter.chapterResourceKey(
                4,
                sha256.convert(utf8.encode(face.url)).toString(),
              ),
            ),
            isTrue,
          );
        },
      );

      test('aborts before writing when cancelled', () async {
        final token = CancellationToken();
        when(
          client.getBookResource(
            chapterId: 4,
            file: face.url,
            cancellationToken: token,
          ),
        ).thenAnswer((_) async {
          token.cancel();
          return fontBytes;
        });

        await expectLater(
          repository.saveFonts(
            chapterId: 4,
            fonts: [face],
            cancellationToken: token,
          ),
          throwsA(isA<CancellationException>()),
        );
        expect(
          await storage.exists(
            StorageAdapter.chapterResourceKey(
              4,
              sha256.convert(utf8.encode(face.url)).toString(),
            ),
          ),
          isFalse,
        );
      });
    });
  });
}
