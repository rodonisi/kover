import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/models/font_face.dart';
import 'package:kover/riverpod/managers/font_manager.dart';
import 'package:kover/riverpod/providers/connectivity.dart';
import 'package:kover/riverpod/repository/font_repository.dart';
import 'package:kover/riverpod/repository/server_fonts_repository.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import 'font_manager_test.mocks.dart';

@GenerateNiceMocks([
  MockSpec<FontRepository>(),
  MockSpec<ServerFontsRepository>(),
])
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('retries failed server font lookups until available', () async {
    final serverFontsRepo = MockServerFontsRepository();
    var calls = 0;
    when(serverFontsRepo.getBytesByFamily('Inter')).thenAnswer((_) async {
      return switch (calls++) {
        0 => const [],
        1 => throw StateError('offline'),
        _ => [
          Uint8List.fromList(const [0, 1, 0, 0]),
        ],
      };
    });

    final container = ProviderContainer.test(
      overrides: [
        hasConnectionProvider.overrideWith((_) => Stream.value(true)),
        serverFontsRepositoryProvider.overrideWithValue(serverFontsRepo),
      ],
    );
    container.listen(hasConnectionProvider, (_, _) {});
    await container.read(hasConnectionProvider.future);
    final notifier = container.read(fontManagerProvider.notifier);

    await notifier.ensureServerFontLoaded('Inter');
    expect(container.read(fontManagerProvider), isEmpty);

    await notifier.ensureServerFontLoaded('Inter');
    expect(container.read(fontManagerProvider), isEmpty);

    await notifier.ensureServerFontLoaded('Inter');
    expect(container.read(fontManagerProvider), hasLength(1));

    await notifier.ensureServerFontLoaded('Inter');
    expect(calls, 3);
  });

  test('retries failed chapter font lookups until available', () async {
    const face = FontFace(family: 'BookSerif', url: 'fonts/serif.ttf');
    final fontRepo = MockFontRepository();
    var calls = 0;
    when(fontRepo.getFontData(chapterId: 7, font: face)).thenAnswer((_) async {
      return switch (calls++) {
        0 => null,
        1 => Uint8List(0),
        2 => throw StateError('offline'),
        _ => Uint8List.fromList(const [0, 1, 0, 0]),
      };
    });

    final container = ProviderContainer.test(
      overrides: [
        hasConnectionProvider.overrideWith((_) => Stream.value(true)),
        fontRepositoryProvider.overrideWithValue(fontRepo),
      ],
    );
    container.listen(hasConnectionProvider, (_, _) {});
    await container.read(hasConnectionProvider.future);
    final notifier = container.read(fontManagerProvider.notifier);

    await notifier.ensureLoaded(7, const [face]);
    expect(container.read(fontManagerProvider), isEmpty);

    await notifier.ensureLoaded(7, const [face]);
    expect(container.read(fontManagerProvider), isEmpty);

    await notifier.ensureLoaded(7, const [face]);
    expect(container.read(fontManagerProvider), isEmpty);

    await notifier.ensureLoaded(7, const [face]);
    expect(container.read(fontManagerProvider), hasLength(1));

    await notifier.ensureLoaded(7, const [face]);
    expect(calls, 4);
  });
}
