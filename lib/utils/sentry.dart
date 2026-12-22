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

const _urlTail = r'(?:[/?#][^\s"\x27<>(),;]*)?';
const _ipv6 =
    r'(?:(?:[0-9a-f]{1,4}:){7}[0-9a-f]{1,4}'
    r'|(?:[0-9a-f]{1,4}(?::[0-9a-f]{1,4}){0,6})?::'
    r'(?:(?:[0-9a-f]{1,4}:){0,6}\d{1,3}(?:\.\d{1,3}){3}|[0-9a-f]{1,4}(?::[0-9a-f]{1,4}){0,6})?)'
    r'(?:%[0-9a-z._~%+:-]+)?';

final _looseUrlRegExp = RegExp(
  r'(?<![a-z0-9+.-])[a-z][a-z0-9+.-]{0,31}://(?:[^\s"\x27<>(),;]+|\([^\s"\x27<>()]*\))+'
  r'|\['
  '$_ipv6'
  r'\](?::\d+)?'
  '$_urlTail'
  r'|(?<![0-9a-z:])(?=:*[0-9a-f])'
  '$_ipv6'
  r'(?![0-9a-z])'
  '$_urlTail'
  r'|\b\d{1,3}(?:\.\d{1,3}){3}\b(?::\d+)?'
  '$_urlTail'
  r'|(?<![-a-z0-9@:%._+~#=])(?:www\.)?[-a-z0-9@:%._+~#=]{1,256}\.[a-z]{2,63}\b(?::\d+)?'
  '$_urlTail'
  r'|(?<![a-z0-9_:-])(?:[a-z][a-z0-9_-]{0,62}:\d{2,5}(?![0-9a-z]|:[0-9a-z:])|localhost\b)'
  '$_urlTail',
  caseSensitive: false,
);

final _apiKeyRegExp = RegExp(
  r'(api[-_]?key["\x27]?[ \t]*(?:[:=]|%3[ad])[ \t]*["\x27]?)'
  r'(?:(?!%26)[^&#;,\s"\x27<>()\[\]{}])+',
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
  options.beforeSend = (event, hint) {
    _scrubExceptions(event.exceptions ?? []);
    _scrubMessage(event.message);
    event.request?.scrubUrls();
    if (event.contexts['flutter_error_details']
        case final Map<Object?, Object?> details) {
      event.contexts['flutter_error_details'] = scrubMap(details);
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

Map<String, Object?> scrubMap(Map<Object?, Object?> map) => {
  for (final MapEntry(:key, :value) in map.entries)
    scrubLooseUrls('$key'): _isSensitiveKey('$key')
        ? '[scrubbed]'
        : _scrubValue(value),
};

Object? _scrubValue(Object? value) => switch (value) {
  null || bool() || num() || Iterable<bool>() || Iterable<num>() => value,
  String s => scrubLooseUrls(s),
  Iterable<String> items => items.map(scrubLooseUrls).toList(),
  Map<Object?, Object?> map => scrubMap(map),
  Iterable<Object?> items => items.map(_scrubValue).toList(),
  _ => scrubLooseUrls('$value'),
};

String? scrubNullable(String? value) =>
    value == null ? null : scrubLooseUrls(value);

bool _isSensitiveKey(String key) => _sensitiveKeys.contains(key.toLowerCase());

String scrubLooseUrls(String input) => input
    .replaceAllMapped(_apiKeyRegExp, (match) => '${match[1]}[scrubbed]')
    .replaceAll(_looseUrlRegExp, '[scrubbed]');

extension on SentryException {
  void scrubUrls() {
    value = scrubNullable(value);
    if (mechanism case final mechanism? when mechanism.data.isNotEmpty) {
      mechanism.data = Map<String, dynamic>.from(scrubMap(mechanism.data));
    }
  }
}

extension on SentryMessage {
  void scrubUrls() {
    formatted = scrubLooseUrls(formatted);
  }
}

extension on SentryRequest {
  void scrubUrls() {
    url = scrubNullable(url);
    queryString = scrubNullable(queryString);
    fragment = scrubNullable(fragment);
  }
}
