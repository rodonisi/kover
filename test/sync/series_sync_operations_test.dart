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
    return SeriesSyncOperations(client: Openapi.create(client: chopper));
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
}
