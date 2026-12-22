import 'package:flutter_test/flutter_test.dart';
import 'package:kover/models/log_entry.dart';
import 'package:kover/utils/logging.dart';
import 'package:kover/utils/sentry.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

void main() {
  test('scrubs scheme urls and ipv6', () {
    expect(scrubLooseUrls('err http://kavita:5000/a?k=1'), 'err [scrubbed]');
    expect(scrubLooseUrls('wss://[::1]:5000/hub?apiKey=s'), '[scrubbed]');
    expect(scrubLooseUrls('https://user:p(a)ss@kavita.lan/api'), '[scrubbed]');
    expect(scrubLooseUrls('(https://kavita.lan/a(b)?t=s)'), '([scrubbed])');
    expect(scrubLooseUrls('https://[fe80::1%25en0]:5000/api'), '[scrubbed]');
    expect(
      scrubLooseUrls('address = 2001:db8::1, port = 80'),
      'address = [scrubbed], port = 80',
    );
    expect(
      scrubLooseUrls('address = ::ffff:192.168.1.10'),
      'address = [scrubbed]',
    );
  });

  test('scrubs schemeless hosts and api keys', () {
    expect(
      scrubLooseUrls('address = 10.0.0.2, port = 80'),
      'address = [scrubbed], port = 80',
    );
    expect(
      scrubLooseUrls('host kavita.internal:5000/api?apiKey=sec&page=0'),
      'host [scrubbed]',
    );
    expect(scrubLooseUrls('nas:5000/api/Account'), '[scrubbed]');
    expect(scrubLooseUrls('/a?apiKey=sec&p=2'), '/a?apiKey=[scrubbed]&p=2');
    expect(scrubLooseUrls('x-api-key: sec'), 'x-api-key: [scrubbed]');
    expect(scrubLooseUrls('userApiKey=a.bc.sig'), 'userApiKey=[scrubbed]');
    expect(scrubLooseUrls('%26apiKey%3Ds%26p'), '%26apiKey%3D[scrubbed]%26p');
    expect(scrubLooseUrls('v0.19.0 at 12:34:56'), 'v0.19.0 at 12:34:56');
  });

  test('scrubMap redacts sensitive keys and preserves typed iterables', () {
    final result = scrubMap({
      'Authorization': 'Bearer tok',
      'set-cookie': 's=1',
      'url': Uri.parse('https://kavita.internal/api'),
      'ids': [1, 2],
      'hosts': ['http://kavita:5000/1', 'v0.19.0'],
    });

    expect(result, {
      'Authorization': '[scrubbed]',
      'set-cookie': '[scrubbed]',
      'url': '[scrubbed]',
      'ids': [1, 2],
      'hosts': ['[scrubbed]', 'v0.19.0'],
    });
    expect(result['ids'], isA<List<int>>());
    expect(result['hosts'], isA<List<String>>());
  });

  test('scrubs sentry events, requests, and exception mechanisms', () async {
    final options = SentryFlutterOptions();
    await sentryOptionsConfiguration(options);
    final mech = Mechanism(type: 'p', data: {'m': 'https://nas:80/a?apiKey=s'});
    final uri = Uri.parse('http://kavita:5000/api?apiKey=sec#kavita.lan/a');
    final event = SentryEvent(
      exceptions: [
        SentryException(
          type: 'Err',
          value: 'err http://127.0.0.1:13350/api',
          mechanism: mech,
        ),
        SentryException(type: 'StateError', value: null),
      ],
      message: SentryMessage('failed https://kavita.internal/api'),
      request: SentryRequest.fromUri(uri: uri, headers: {'cookie': 's=1'}),
      contexts: Contexts()
        ..['flutter_error_details'] = {'url': 'https://kavita.internal/a'},
    );

    final out = (await options.beforeSend!(event, Hint()))!;
    expect(out.exceptions!.first.value, 'err [scrubbed]');
    expect(out.exceptions!.first.mechanism!.data, {'m': '[scrubbed]'});
    expect(out.exceptions!.last.value, isNull);
    expect(out.message!.formatted, 'failed [scrubbed]');
    expect(out.request!.toJson(), {
      'url': '[scrubbed]',
      'query_string': 'apiKey=[scrubbed]',
      'fragment': '[scrubbed]',
    });
    expect(out.contexts['flutter_error_details'], {'url': '[scrubbed]'});
    expect(options.beforeSendLog, isNull);
    expect(options.beforeBreadcrumb, isNull);
  });

  test('logger scrubs sink entries through scrubMap', () {
    LogEntry? captured;
    final logger = KoverLogger(level: .debug)
      ..sink = (entry) => captured = entry;

    logger.error(
      'sync http://kavita:5000/api',
      error: Exception('failed kavita.lan/api'),
      attributes: {'x-api-key': 'secret', 'host': 'https://kavita.lan'},
    );

    expect(captured!.message, 'sync [scrubbed]');
    expect(captured!.error, 'Exception: failed [scrubbed]');
    expect(captured!.attributes, {
      'x-api-key': '[scrubbed]',
      'host': '[scrubbed]',
    });
  });
}
