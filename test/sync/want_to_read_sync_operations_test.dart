import 'dart:async';

import 'package:chopper/chopper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/sync/want_to_read_sync_operations.dart';

void main() {
  test('add and remove skip empty lists', () async {
    final requests = <http.BaseRequest>[];
    final chopper = ChopperClient(
      baseUrl: Uri.parse('https://kavita.example'),
      client: MockClient.streaming((request, _) async {
        requests.add(request);
        return http.StreamedResponse(const Stream<List<int>>.empty(), 200);
      }),
      converter: $JsonSerializableConverter(),
    );
    final ops = WantToReadSyncOperations(
      client: Openapi.create(client: chopper),
      serverInstanceId: 1,
    );

    await ops.add([]);
    await ops.remove([]);

    expect(requests, isEmpty);
  });
}
