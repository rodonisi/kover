import 'dart:async';

import 'package:sentry_flutter/sentry_flutter.dart';

const _sentryDsn = String.fromEnvironment('SENTRY_DSN', defaultValue: '');
const _sensitiveKeys = {
  'apikey',
  'api_key',
  'api-key',
  'x-api-key',
  'authorization',
  'proxy-authorization',
  'cookie',
  'set-cookie',
};

const _urlBody =
    r'(?:[^\s/?#@"\x27<>\[\]{}]+@)?'
    r'(?:\[[0-9a-f:.]+(?:%[0-9a-z._~%+:-]*)?\]|[^\s"\x27<>()\[\]{}.,;:])'
    r'(?:[^\s"\x27<>()\[\]{}]*[^\s"\x27<>()\[\]{}.,;:])?';

final _looseUrlRegExp = RegExp(
  r'(?:https?|wss?)://'
  '$_urlBody'
  r'|(?<=Failed host lookup: \x27)[^\x27\[\]\r\n]+'
  r'|(?<=address = )[^\s,\[\]{})\x27";<>]+'
  r'|(?<=specified in URI |\x27 in URI |, uri=|, uri = )'
  r'(?:(?:[a-z][a-z0-9+.-]*:)?//'
  '$_urlBody'
  r'|[^\s,\[\]{}()\x27";<>]*[^\s,\[\]{}()\x27";<>.])',
  caseSensitive: false,
);

final _apiKeyRegExp = RegExp(
  r'(\b(?:x-)?api[-_]?key["\x27]?[ \t]*[:=][ \t]*["\x27]?)'
  r'[^&#;,\s"\x27<>()\[\]{}]+',
  caseSensitive: false,
);

Future<void> initializeSentry({
  required FutureOr<void> Function() appRunner,
}) async {
  await SentryFlutter.init(
    sentryOptionsConfiguration,
    appRunner: appRunner,
  );
}

FutureOr<void> sentryOptionsConfiguration(SentryFlutterOptions options) {
  options.dsn = _sentryDsn;
  options.sendDefaultPii = false;
  options.enableTombstone = true;
  options.tracesSampleRate = 1.0;
  options.beforeBreadcrumb = (breadcrumb, _) =>
      breadcrumb != null ? _scrubBreadcrumb(breadcrumb) : null;
  options.beforeSendLog = (log, _) => _scrubLog(log);
  options.beforeSend = (event, hint) {
    _scrubExceptions(event.exceptions ?? []);
    _scrubMessage(event.message);
    event.request?.scrubUrls();
    event.breadcrumbs?.forEach(_scrubBreadcrumb);
    if (event.contexts['flutter_error_details']
        case final Map<Object?, Object?> details) {
      event.contexts['flutter_error_details'] = _scrubMap(details);
    }
    return event;
  };
}

void _scrubExceptions(List<SentryException> exceptions) {
  for (final exception in exceptions) {
    exception.scrubUrls();
  }
}

void _scrubMessage(SentryMessage? message) {
  message?.scrubUrls();
}

Breadcrumb _scrubBreadcrumb(Breadcrumb breadcrumb) => breadcrumb
  ..message = _scrubNullable(breadcrumb.message)
  ..data = breadcrumb.data != null ? _scrubMap(breadcrumb.data!) : null;

SentryLog _scrubLog(SentryLog log) => log
  ..body = scrubLooseUrls(log.body)
  ..attributes = {
    for (final MapEntry(:key, :value) in log.attributes.entries)
      scrubLooseUrls(key): switch (value.value) {
        _ when isSensitiveKey(key) => .string('[scrubbed]'),
        String s => .string(scrubLooseUrls(s)),
        List<String> items => .stringArray(items.map(scrubLooseUrls).toList()),
        _ => value,
      },
  };

Map<String, Object?> _scrubMap(Map<Object?, Object?> map) => {
  for (final MapEntry(:key, :value) in map.entries)
    scrubLooseUrls('$key'): isSensitiveKey('$key')
        ? '[scrubbed]'
        : _scrubValue(value),
};

Object? _scrubValue(Object? value) => switch (value) {
  null || bool() || num() => value,
  String s => scrubLooseUrls(s),
  Map<Object?, Object?> map => _scrubMap(map),
  Iterable<Object?> items => items.map(_scrubValue).toList(),
  _ => scrubLooseUrls('$value'),
};

String? _scrubNullable(String? value) =>
    value == null ? null : scrubLooseUrls(value);

bool isSensitiveKey(String key) => _sensitiveKeys.contains(key.toLowerCase());

String scrubLooseUrls(String input) => input
    .replaceAll(_looseUrlRegExp, '[scrubbed]')
    .replaceAllMapped(_apiKeyRegExp, (match) => '${match[1]}[scrubbed]');

extension on SentryException {
  void scrubUrls() {
    value = _scrubNullable(value);
  }
}

extension on SentryMessage {
  void scrubUrls() {
    formatted = scrubLooseUrls(formatted);
  }
}

extension on SentryRequest {
  void scrubUrls() {
    url = url != null ? '[scrubbed]' : null;
    cookies = cookies != null ? '[scrubbed]' : null;
    queryString = _scrubNullable(queryString);
    fragment = _scrubNullable(fragment);
    headers = {
      for (final MapEntry(:key, :value) in headers.entries)
        scrubLooseUrls(key): isSensitiveKey(key)
            ? '[scrubbed]'
            : scrubLooseUrls(value),
    };
  }
}
