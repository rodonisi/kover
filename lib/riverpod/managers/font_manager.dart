import 'package:flutter/services.dart';
import 'package:kover/models/font_face.dart';
import 'package:kover/riverpod/providers/connectivity.dart';
import 'package:kover/riverpod/repository/font_repository.dart';
import 'package:kover/riverpod/repository/server_fonts_repository.dart';
import 'package:kover/utils/logging.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'font_manager.g.dart';

/// Loads fonts into the Flutter engine, pulling their bytes from local storage
/// or the server on demand, and ensuring each unique font family is only
/// registered once per session.
@Riverpod(keepAlive: true)
class FontManager extends _$FontManager {
  @override
  Set<String> build() => {};

  /// Registers the server font family [family] with the engine if it has not
  /// already been registered.
  Future<void> ensureServerFontLoaded(String family) async {
    final data = await _loadFamilyBytes(family);
    if (data == null || data.isEmpty) return;

    await _register(family, data);
  }

  /// Registers every font face in [fonts] for [chapterId] with the engine.
  Future<void> ensureLoaded(int chapterId, List<FontFace> fonts) async {
    final grouped = <String, List<Uint8List>>{};

    for (final face in fonts) {
      final data = await _loadFaceBytes(chapterId, face);
      if (data == null || data.isEmpty) continue;

      grouped.putIfAbsent(face.family, () => []).add(data);
    }

    await Future.wait([
      for (final entry in grouped.entries) _register(entry.key, entry.value),
    ]);
  }

  Future<List<Uint8List>?> _loadFamilyBytes(String family) async {
    final provider = fontFamilyProvider(family: family);
    try {
      final bytes = await ref.read(provider.future);
      if (bytes.isNotEmpty) return bytes;
    } catch (e) {
      log.debug(
        'failed to load server font family, ignoring',
        attributes: {'family': family, 'error': e},
      );
    }
    if (ref.mounted) ref.invalidate(provider);
    return null;
  }

  Future<Uint8List?> _loadFaceBytes(int chapterId, FontFace face) async {
    final provider = fontFaceProvider(chapterId: chapterId, face: face);
    try {
      final bytes = await ref.read(provider.future);
      if (bytes != null && bytes.isNotEmpty) return bytes;
    } catch (e) {
      log.debug(
        'failed to load font face, ignoring',
        attributes: {'chapter_id': chapterId, 'url': face.url, 'error': e},
      );
    }
    if (ref.mounted) ref.invalidate(provider);
    return null;
  }

  Future<void> _register(String family, List<Uint8List> datas) async {
    final key = '$family:${Object.hashAll(datas.map(Object.hashAll))}';
    if (state.contains(key)) return;

    try {
      final loader = FontLoader(family);
      for (final data in datas) {
        loader.addFont(Future.value(ByteData.sublistView(data)));
      }
      await loader.load();
    } catch (e) {
      log.debug(
        'failed to register font family, ignoring',
        attributes: {'family': family, 'count': datas.length, 'error': e},
      );
      return;
    }

    if (!ref.mounted) return;

    state = {...state, key};

    log.debug(
      'registered font family',
      attributes: {'family': family, 'count': datas.length},
    );
  }
}

@Riverpod(keepAlive: true)
Future<Uint8List?> fontFace(
  Ref ref, {
  required int chapterId,
  required FontFace face,
}) async {
  final repository = ref.watch(fontRepositoryProvider);
  final hasConnection = await ref.read(hasConnectionProvider.future);
  return repository.getFontData(
    chapterId: chapterId,
    font: face,
    allowFetch: hasConnection,
  );
}

@Riverpod(keepAlive: true)
Future<List<Uint8List>> fontFamily(Ref ref, {required String family}) async {
  final repository = ref.watch(serverFontsRepositoryProvider);
  final hasConnection = await ref.read(hasConnectionProvider.future);
  return repository.getBytesByFamily(family, allowFetch: hasConnection);
}
