import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:kover/models/auth_exceptions.dart';
import 'package:kover/models/font_face.dart';
import 'package:kover/riverpod/providers/client.dart';
import 'package:kover/riverpod/providers/server_registry.dart';
import 'package:kover/riverpod/providers/storage.dart';
import 'package:kover/sync/book_sync_operations.dart';
import 'package:kover/utils/cancellation_token.dart';
import 'package:kover/utils/epub_resource_normalizer.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'font_repository.g.dart';

@Riverpod(keepAlive: true)
FontRepository fontRepository(Ref ref) {
  final serverInstanceId = ref.watch(activeServerInstanceIdProvider);
  if (serverInstanceId == null) throw NoCredentialsException();
  return FontRepository(
    storage: ref.watch(storageAdapterProvider),
    client: BookSyncOperations(
      client: ref.watch(restClientProvider),
      apiKey: ref.watch(apiKeyProvider)!,
      serverInstanceId: serverInstanceId,
    ),
  );
}

class const FontRepository({
  required final StorageAdapter _storage,
  required final BookSyncOperations _client,
}) {
  /// Returns the bytes of [font] for [chapterId], reading from chapter resource
  /// storage first and fetching from the server when missing.
  Future<Uint8List?> getFontData({
    required int chapterId,
    required FontFace font,
    bool allowFetch = true,
  }) async {
    if (!isLocalBookResource(font.url)) return null;

    final key = StorageAdapter.chapterResourceKey(
      chapterId,
      sha256.convert(utf8.encode(font.url)).toString(),
    );
    final cached = await _storage.readBytes(key);
    if (cached != null && cached.isNotEmpty) return cached;
    if (!allowFetch) return null;

    return _client.getBookResource(
      chapterId: chapterId,
      file: font.url,
    );
  }

  /// Fetches any missing local font in [fonts] for [chapterId] and writes its
  /// bytes into chapter resource storage.
  Future<void> saveFonts({
    required int chapterId,
    required List<FontFace> fonts,
    CancellationToken? cancellationToken,
  }) async {
    final seen = <String>{};
    for (final font in fonts) {
      cancellationToken?.throwIfCancelled();
      if (!isLocalBookResource(font.url) || !seen.add(font.url)) continue;

      final key = StorageAdapter.chapterResourceKey(
        chapterId,
        sha256.convert(utf8.encode(font.url)).toString(),
      );
      if (await _storage.exists(key)) continue;

      final fetched = await _client.getBookResource(
        chapterId: chapterId,
        file: font.url,
        cancellationToken: cancellationToken,
      );
      cancellationToken?.throwIfCancelled();
      if (fetched == null || fetched.isEmpty) continue;

      await _storage.writeBytes(key, fetched);
    }
  }
}
