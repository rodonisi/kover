import 'package:flutter_test/flutter_test.dart';
import 'package:kover/utils/sentry.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

void main() {
  test('scrubs urls, socket hosts, and api keys', () {
    expect(scrubLooseUrls('err http://kavita:5000/a?k=1'), 'err [scrubbed]');
    expect(scrubLooseUrls('wss://[::1]:5000/hub?apiKey=s'), '[scrubbed]');
    expect(
      scrubLooseUrls("Failed host lookup: 'kavita.lan'"),
      "Failed host lookup: '[scrubbed]'",
    );
    expect(
      scrubLooseUrls('reset, address = 10.0.0.2, port = 80'),
      'reset, address = [scrubbed], port = 80',
    );
    expect(scrubLooseUrls('/a?apiKey=sec&p=2'), '/a?apiKey=[scrubbed]&p=2');
    expect(scrubLooseUrls('x-api-key: sec'), 'x-api-key: [scrubbed]');
  });

  test('scrubs userinfo parens, scoped ipv6, and uri errors', () {
    expect(scrubLooseUrls('https://user:p(a)ss@kavita.lan/api'), '[scrubbed]');
    expect(scrubLooseUrls('(https://kavita.lan/a(b)?t=s)'), '([scrubbed])');
    expect(scrubLooseUrls('https://[fe80::1%25en0]:5000/api'), '[scrubbed]');
    expect(
      scrubLooseUrls('No host specified in URI kavita.lan:5000'),
      'No host specified in URI [scrubbed]',
    );
    expect(
      scrubLooseUrls("Unsupported scheme 'ftp' in URI ftp://[::1]:5000/api"),
      "Unsupported scheme 'ftp' in URI [scrubbed]",
    );
    expect(scrubLooseUrls('err, uri=kavita.lan/api'), 'err, uri=[scrubbed]');
    expect(
      scrubLooseUrls('err, uri = 192.168.1.50/a'),
      'err, uri = [scrubbed]',
    );
  });

  test('preserves filenames, versions, and stack frames', () {
    expect(scrubLooseUrls('chapter.cbz'), 'chapter.cbz');
    expect(scrubLooseUrls('v0.19.0'), 'v0.19.0');
    expect(scrubLooseUrls('0.9.1.4'), '0.9.1.4');
    expect(scrubLooseUrls('OEBPS/Images/cover.png'), 'OEBPS/Images/cover.png');
    expect(scrubLooseUrls('package:kover/a.dart:8'), 'package:kover/a.dart:8');
    expect(scrubLooseUrls('error in uri parser'), 'error in uri parser');
  });

  test('scrubs event exceptions, request headers, and cookies', () async {
    final options = SentryFlutterOptions();
    await sentryOptionsConfiguration(options);
    final event = SentryEvent(
      exceptions: [
        SentryException(type: 'Err', value: 'err http://127.0.0.1:13350/api'),
        SentryException(type: 'StateError', value: null),
      ],
      message: SentryMessage('failed https://kavita.internal/api'),
      request: SentryRequest(
        url: 'http://kavita:5000/api',
        cookies: 'session=abc; theme=dark',
        queryString: 'apiKey=sec&page=1',
        headers: {'Authorization': 'Bearer t', 'Cookie': 's=1', 'accept': '*'},
      ),
      contexts: Contexts()
        ..['flutter_error_details'] = {'url': 'https://kavita.internal/a'},
    );

    final out = (await options.beforeSend!(event, Hint()))!;
    expect(out.exceptions!.first.value, 'err [scrubbed]');
    expect(out.exceptions!.last.value, isNull);
    expect(out.message!.formatted, 'failed [scrubbed]');
    expect(out.request!.url, '[scrubbed]');
    expect(out.request!.cookies, '[scrubbed]');
    expect(out.request!.queryString, 'apiKey=[scrubbed]&page=1');
    expect(out.request!.headers, {
      'Authorization': '[scrubbed]',
      'Cookie': '[scrubbed]',
      'accept': '*',
    });
    expect(out.contexts['flutter_error_details'], {'url': '[scrubbed]'});
  });

  test('scrubs sentry breadcrumbs and structured logs', () async {
    final options = SentryFlutterOptions();
    await sentryOptionsConfiguration(options);
    final crumb = options.beforeBreadcrumb!(
      Breadcrumb(
        message: 'get http://localhost:5000/api',
        data: {'set-cookie': 's=1', 'u': Uri.parse('https://a.b/c')},
      ),
      Hint(),
    )!;
    final sentLog = (await options.beforeSendLog!(
      SentryLog(
        timestamp: DateTime.utc(2026),
        traceId: SentryId.newId(),
        level: SentryLogLevel.error,
        body: 'sync http://10.0.0.1:5000/api',
        attributes: {
          'proxy-authorization': .string('Basic abc'),
          'urls': .stringArray(['http://kavita:5000/1', 'v0.19.0']),
          'id': .int(9),
        },
      ),
      Hint(),
    ))!;

    expect(options.beforeBreadcrumb!(null, Hint()), isNull);
    expect(crumb.message, 'get [scrubbed]');
    expect(crumb.data, {'set-cookie': '[scrubbed]', 'u': '[scrubbed]'});
    expect(sentLog.body, 'sync [scrubbed]');
    expect(sentLog.attributes['proxy-authorization']?.value, '[scrubbed]');
    expect(sentLog.attributes['urls']?.value, ['[scrubbed]', 'v0.19.0']);
    expect(sentLog.attributes['id']?.value, 9);
  });
}
