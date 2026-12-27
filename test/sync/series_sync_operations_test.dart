import 'dart:convert';

import 'package:chopper/chopper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/sync/series_sync_operations.dart';

void main() {
  SeriesSyncOperations buildOps(
    Future<http.StreamedResponse> Function(http.BaseRequest request) handler,
  ) {
    final chopper = ChopperClient(
      baseUrl: Uri.parse('https://kavita.example'),
      client: MockClient.streaming((request, _) => handler(request)),
      converter: $JsonSerializableConverter(),
    );
    return SeriesSyncOperations(
      client: Openapi.create(client: chopper),
      serverInstanceId: 1,
      userId: 1,
    );
  }

  http.StreamedResponse jsonResponse(Object body) {
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(body))),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }

  test('fetches volumes missing from the series detail response', () async {
    final volumeRequests = <String?>[];
    final ops = buildOps((request) async {
      switch (request.url.path) {
        case '/api/Series/series-detail':
          // Chapters 10 and 11 share volume 112, which Kavita omits from
          // `volumes` because it is a loose-leaf volume.
          return jsonResponse({
            'specials': <Object>[],
            'storylineChapters': <Object>[],
            'volumes': <Object>[],
            'chapters': [
              {
                'id': 10,
                'volumeId': 112,
                'minNumber': 1,
                'maxNumber': 1,
                'pages': 5,
              },
              {
                'id': 11,
                'volumeId': 112,
                'minNumber': 2,
                'maxNumber': 2,
                'pages': 5,
              },
            ],
          });
        case '/api/Series/volume':
          volumeRequests.add(request.url.queryParameters['volumeId']);
          return jsonResponse({
            'id': 112,
            'seriesId': 33,
            'minNumber': -100000,
            'maxNumber': -100000,
            'wordCount': 0,
            'pages': 10,
            'chapters': <Object>[],
          });
        default:
          throw StateError('unexpected request: ${request.url}');
      }
    });

    final detail = await ops.getSeriesDetail(33);

    expect(detail.seriesId, 33);
    expect(detail.volumes.map((v) => v.volume.id.value), equals([112]));
    expect(volumeRequests, equals(['112']));
  });

  test('maps recently updated series sync flags', () async {
    final ops = buildOps((request) async {
      if (request.url.path != '/api/Series/recently-updated-series') {
        throw StateError('unexpected request: ${request.url}');
      }
      return jsonResponse([
        {'seriesId': 7, 'libraryId': 1, 'seriesName': 'Updated'},
      ]);
    });

    final result = await ops.getRecentlyUpdated();
    final entry = result.single;

    expect(entry.series.id.value, 7);
    expect(entry.isRecentlyUpdated, isTrue);
    expect(entry.isRecentlyAdded, isFalse);
    expect(entry.remoteLastRead, isNull);
  });

  test('maps recently added series remote last read and flags', () async {
    final ops = buildOps((request) async {
      if (request.url.path != '/api/Series/recently-added-v2') {
        throw StateError('unexpected request: ${request.url}');
      }
      return jsonResponse([
        {
          'id': 9,
          'name': 'Added',
          'sortName': 'Added',
          'libraryId': 1,
          'format': 3,
          'pages': 12,
          'latestReadDate': '2026-01-02T03:04:05Z',
        },
      ]);
    });

    final result = await ops.getRecentlyAdded();
    final entry = result.single;

    expect(entry.series.id.value, 9);
    expect(entry.isRecentlyAdded, isTrue);
    expect(entry.isRecentlyUpdated, isFalse);
    expect(entry.remoteLastRead, DateTime.utc(2026, 1, 2, 3, 4, 5));
  });
}
