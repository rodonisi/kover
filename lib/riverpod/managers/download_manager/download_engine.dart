import 'dart:async';

import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/riverpod/repository/download_repository.dart';
import 'package:kover/riverpod/repository/font_repository.dart';
import 'package:kover/sync/book_sync_operations.dart';
import 'package:kover/sync/chapter_sync_operations.dart';
import 'package:kover/sync/series_sync_operations.dart';
import 'package:kover/sync/volume_sync_operations.dart';
import 'package:kover/utils/cancellation_token.dart';
import 'package:kover/utils/http_client/chopper_client.dart';
import 'package:kover/utils/storage/storage_adapter.dart';

/// Engine class responsible for downloading and storing chapters.
///
/// Runs in the download worker context. Chapter metadata is fetched from the
/// server so downloads do not depend on synced local metadata.
class DownloadEngine({
  required final DownloadRepository downloadRepo,
  final AppDatabase? database,
  final bool ownsDatabase = false,
  final void Function()? disposeClient,
}) {
  bool _closed = false;

  /// Creates a [DownloadEngine] from the given server credentials.
  factory fromCredentials({
    required String url,
    required String apiKey,
    Map<String, String> customHeaders = const {},
    bool ignoreCertificateValidation = false,
    required int serverInstanceId,
    required int userId,
    String? storageNamespace,
    AppDatabase? database,
    StorageAdapter? baseStorage,
  }) {
    final ownsDatabase = database == null;
    final db = database ?? AppDatabase.open();
    try {
      final storage = StorageAdapter.scoped(
        base: baseStorage ?? StorageAdapter(),
        serverInstanceId: serverInstanceId,
        namespace: storageNamespace,
      );
      final chopper = getChopperClient(
        Uri.parse(url),
        apiKey,
        customHeaders: customHeaders,
        ignoreCertificateValidation: ignoreCertificateValidation,
      );
      try {
        final client = Openapi.create(client: chopper);

        final bookClient = BookSyncOperations(
          client: client,
          apiKey: apiKey,
          serverInstanceId: serverInstanceId,
        );
        final fontRepo = FontRepository(
          storage: storage,
          client: bookClient,
        );
        final chapterClient = ChapterSyncOperations(client: client);
        final volumeClient = VolumeSyncOperations(client: client);
        final seriesClient = SeriesSyncOperations(
          client: client,
          serverInstanceId: serverInstanceId,
          userId: userId,
        );

        final downloadRepo = DownloadRepository(
          db: db,
          storage: storage,
          fontsRepository: fontRepo,
          bookClient: bookClient,
          chapterClient: chapterClient,
          volumeClient: volumeClient,
          seriesClient: seriesClient,
          serverInstanceId: serverInstanceId,
        );

        return DownloadEngine(
          downloadRepo: downloadRepo,
          database: db,
          ownsDatabase: ownsDatabase,
          disposeClient: () {
            chopper.dispose();
            chopper.httpClient.close();
          },
        );
      } catch (_) {
        chopper.dispose();
        chopper.httpClient.close();
        rethrow;
      }
    } catch (_) {
      if (ownsDatabase) {
        unawaited(db.close());
      }
      rethrow;
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    disposeClient?.call();
    downloadRepo.dispose();
    if (ownsDatabase) {
      await database?.close();
    }
  }

  Future<void> downloadChapter({
    required int chapterId,
    required CancellationToken cancellationToken,
  }) {
    return downloadRepo.downloadChapter(
      chapterId: chapterId,
      cancellationToken: cancellationToken,
    );
  }
}
