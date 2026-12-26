import 'package:chopper/chopper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/sync/reader_sync_operations.dart';

void main() {
  final progress = ReadingProgressData(
    chapterId: 1,
    volumeId: 1,
    seriesId: 1,
    libraryId: 1,
    pagesRead: 5,
    totalReads: 0,
    created: DateTime.utc(2026),
    lastModified: DateTime.utc(2026),
    dirty: true,
  );

  test('write operations throw on 4xx/5xx and succeed on 200', () async {
    for (final status in [400, 500, 200]) {
      final ops = ReaderSyncOperations(
        client: Openapi.create(
          client: ChopperClient(
            baseUrl: Uri.parse('https://kavita.example'),
            client: MockClient((_) async => http.Response('err', status)),
            converter: $JsonSerializableConverter(),
          ),
        ),
      );
      for (final call in [
        () => ops.sendProgress(progress),
        () => ops.markSeriesRead(1),
        () => ops.markSeriesUnread(1),
        () => ops.markVolumeRead(seriesId: 1, volumeId: 2),
        () => ops.markVolumeUnread(seriesId: 1, volumeId: 2),
      ]) {
        await (status == 200 ? call() : expectLater(call(), throwsException));
      }
    }
  });
}
