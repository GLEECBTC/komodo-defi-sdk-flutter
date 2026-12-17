import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:komodo_fiat_onramp/src/provider/fiat_onramp_proxy_client.dart'
    show fiatStatusCode, safeProviderCode;
import 'package:test/test.dart';

const _route = '/api/v1/transak';
const _endpoint = '/api/v1/pricing/public/quotes';
const _providerId = 'transak';
const _outage = FiatProviderUnavailable(providerId: _providerId);
final Uri _base = Uri.parse('https://proxy.example.com');

/// A proxy that answers each request with [respond] and records them.
class _Proxy {
  _Proxy(this.respond);

  final Future<http.Response> Function(http.Request request) respond;
  final List<http.Request> requests = [];

  late final http.Client client = MockClient((request) {
    requests.add(request);
    return respond(request);
  });
}

_Proxy _answering(int status, Object? body) =>
    _Proxy((_) async => http.Response(jsonEncode(body), status));

_Proxy _answeringText(int status, String body) =>
    _Proxy((_) async => http.Response(body, status));

FiatOnrampProxyClient _clientFor(
  _Proxy proxy, {
  FiatOnrampProxyConfig? config,
}) => FiatOnrampProxyClient(
  config ?? FiatOnrampProxyConfig(baseUrl: _base),
  httpClient: proxy.client,
);

Future<Map<String, dynamic>> _get(
  _Proxy proxy, {
  FiatRefusalReader? readRefusal,
}) => _clientFor(
  proxy,
).get(_route, _endpoint, providerId: _providerId, readRefusal: readRefusal);

void main() {
  group('urlFor', () {
    test('puts endpoint first, then the query, then is_test_mode', () {
      final client = FiatOnrampProxyClient(
        FiatOnrampProxyConfig(baseUrl: _base),
      );

      final url = client.urlFor(_route, _endpoint, {
        'fiatCurrency': 'EUR',
        'fiatAmount': '100.5',
      });

      expect(url.origin, 'https://proxy.example.com');
      expect(url.path, _route);
      expect(url.queryParameters.keys.toList(), [
        'endpoint',
        'fiatCurrency',
        'fiatAmount',
        'is_test_mode',
      ]);
      expect(url.queryParameters, {
        'endpoint': _endpoint,
        'fiatCurrency': 'EUR',
        'fiatAmount': '100.5',
        'is_test_mode': 'false',
      });
    });

    test('asks for the sandbox in test mode', () {
      final client = FiatOnrampProxyClient(
        FiatOnrampProxyConfig(baseUrl: _base, testMode: true),
      );

      final url = client.urlFor(_route, _endpoint);

      expect(url.queryParameters, {
        'endpoint': _endpoint,
        'is_test_mode': 'true',
      });
    });

    for (final base in [
      'https://proxy.example.com/onramp',
      'https://proxy.example.com/onramp/',
    ]) {
      test('keeps the path prefix of $base', () {
        final client = FiatOnrampProxyClient(
          FiatOnrampProxyConfig(baseUrl: Uri.parse(base)),
        );

        final url = client.urlFor(_route, _endpoint);

        expect(url.path, '/onramp/api/v1/transak');
      });
    }

    test('keeps the port', () {
      final client = FiatOnrampProxyClient(
        FiatOnrampProxyConfig(baseUrl: Uri.parse('http://localhost:8787')),
      );

      final url = client.urlFor(_route, _endpoint);

      expect(url.scheme, 'http');
      expect(url.host, 'localhost');
      expect(url.port, 8787);
      expect(url.path, _route);
    });
  });

  group('sends', () {
    test('a GET to the URL for the endpoint and query', () async {
      final proxy = _answering(200, {'response': <Object?>[]});
      final client = _clientFor(proxy);

      await client.get(
        _route,
        _endpoint,
        providerId: _providerId,
        query: {'fiatCurrency': 'EUR'},
      );

      final request = proxy.requests.single;
      expect(request.method, 'GET');
      expect(
        request.url,
        client.urlFor(_route, _endpoint, {'fiatCurrency': 'EUR'}),
      );
      expect(request.body, isEmpty);
    });

    test('a POST with a JSON body', () async {
      final proxy = _answering(200, {'data': <String, Object?>{}});
      final client = _clientFor(proxy);
      final body = {
        'widgetParams': {'fiatAmount': 100.5, 'fiatCurrency': 'EUR'},
      };

      await client.post(
        _route,
        '/api/v2/auth/session',
        providerId: _providerId,
        body: body,
      );

      final request = proxy.requests.single;
      expect(request.method, 'POST');
      expect(request.url, client.urlFor(_route, '/api/v2/auth/session'));
      expect(request.headers['content-type'], startsWith('application/json'));
      expect(jsonDecode(request.body), body);
    });
  });

  group('returns', () {
    test('a JSON object from a 2xx reply as it is', () async {
      final reply = {
        'response': [
          {'symbol': 'EUR', 'isAllowed': true},
        ],
      };

      expect(await _get(_answering(200, reply)), reply);
      expect(await _get(_answering(201, reply)), reply);
    });

    test('a 2xx reply that the refusal reader finds nothing in', () async {
      final seen = <(int, Map<String, dynamic>)>[];

      final reply = await _get(
        _answering(200, {'ok': true}),
        readRefusal: (status, body) {
          seen.add((status, body));
          return null;
        },
      );

      expect(reply, {'ok': true});
      expect(seen.single.$1, 200);
      expect(seen.single.$2, {'ok': true});
    });
  });

  group('throws FiatProviderUnavailable', () {
    test('when the proxy is unreachable', () async {
      final proxy = _Proxy(
        (_) async => throw http.ClientException('Connection refused'),
      );

      await expectLater(_get(proxy), throwsA(_outage));
    });

    test('when the proxy takes longer than the timeout', () async {
      final never = Completer<http.Response>();
      final client = _clientFor(
        _Proxy((_) => never.future),
        config: FiatOnrampProxyConfig(
          baseUrl: _base,
          timeout: const Duration(milliseconds: 20),
        ),
      );

      await expectLater(
        client.get(_route, _endpoint, providerId: _providerId),
        throwsA(_outage),
      );
    });

    for (final (status, body) in [
      (502, '<html><body>Bad gateway</body></html>'),
      (200, 'not json'),
      (200, ''),
    ]) {
      test('with the status of a $status reply that is not JSON: '
          '"$body"', () async {
        await expectLater(
          _get(_answeringText(status, body)),
          throwsA(
            FiatProviderUnavailable(
              providerId: _providerId,
              statusCode: status,
            ),
          ),
        );
      });
    }

    for (final body in <Object?>[
      '<html>Blocked</html>',
      [
        {'symbol': 'EUR'},
      ],
      null,
      42,
    ]) {
      test('with the status of a reply that is JSON but not an object: '
          '$body', () async {
        await expectLater(
          _get(_answering(200, body)),
          throwsA(
            const FiatProviderUnavailable(
              providerId: _providerId,
              statusCode: 200,
            ),
          ),
        );
      });
    }

    test('for the proxy refusing with {"error": "<sentence>"}', () async {
      for (final status in [400, 503, 200]) {
        await expectLater(
          _get(
            _answering(status, {'error': 'Unknown endpoint or method'}),
            readRefusal: (_, _) => null,
          ),
          throwsA(
            FiatProviderUnavailable(
              providerId: _providerId,
              statusCode: status,
            ),
          ),
        );
      }
    });

    test('for a non-2xx reply that refuses nothing', () async {
      for (final (status, body) in [
        (500, {'message': 'Internal error'}),
        (404, <String, Object?>{}),
        (
          400,
          {
            'error': {'statusCode': 400, 'message': 'Minimum is 30 EUR'},
          },
        ),
      ]) {
        await expectLater(
          _get(_answering(status, body)),
          throwsA(
            FiatProviderUnavailable(
              providerId: _providerId,
              statusCode: status,
            ),
          ),
        );
      }
    });
  });

  group('reports refused credentials', () {
    FiatProviderUnavailable refusedAt(int status) => FiatProviderUnavailable(
      providerId: _providerId,
      statusCode: status,
      credentialsRejected: true,
      providerCode: '401',
    );

    test('for HTTP 401', () async {
      for (final body in [
        <String, Object?>{},
        {
          'error': {'statusCode': 401, 'message': 'Invalid API key'},
        },
      ]) {
        await expectLater(
          _get(_answering(401, body)),
          throwsA(refusedAt(401)),
        );
      }
    });

    test('for a 401 inside an HTTP 200 reply', () async {
      for (final body in [
        {'statusCode': 401, 'message': 'Unauthorized'},
        {
          'error': {'statusCode': 401, 'message': 'Unauthorized'},
        },
        {
          'error': {'statusCode': '401'},
        },
        {'statusCode': 401.0},
      ]) {
        await expectLater(
          _get(_answering(200, body)),
          throwsA(refusedAt(200)),
        );
      }
    });

    test('rather than what the refusal reader finds', () async {
      await expectLater(
        _get(
          _answering(401, {
            'error': {'statusCode': 401, 'message': 'Unauthorized'},
          }),
          readRefusal: (_, _) => const FiatProviderRejected(
            providerId: _providerId,
            message: 'Unauthorized',
          ),
        ),
        throwsA(refusedAt(401)),
      );
    });
  });

  test('throws the failure the refusal reader finds', () async {
    const refusal = FiatProviderRejected(
      providerId: _providerId,
      message: 'Minimum is 30 EUR',
      statusCode: 400,
    );
    final reply = {
      'error': {'statusCode': 400, 'message': 'Minimum is 30 EUR'},
    };
    final seen = <(int, Map<String, dynamic>)>[];

    await expectLater(
      _get(
        _answering(400, reply),
        readRefusal: (status, body) {
          seen.add((status, body));
          return refusal;
        },
      ),
      throwsA(same(refusal)),
    );
    expect(seen.single.$1, 400);
    expect(seen.single.$2, reply);
  });

  test('turns a reply with a non-finite statusCode into a failure', () async {
    // JSON allows 1e999, which Dart decodes to infinity.
    await expectLater(
      _get(_answeringText(502, '{"statusCode": 1e999}')),
      throwsA(
        const FiatProviderUnavailable(providerId: _providerId, statusCode: 502),
      ),
    );
  });

  group('fiatStatusCode', () {
    test('reads ints, whole doubles and numeric strings', () {
      expect(fiatStatusCode(401), 401);
      expect(fiatStatusCode(401.0), 401);
      expect(fiatStatusCode('401'), 401);
    });

    test('is null for anything else', () {
      for (final value in <Object?>[
        null,
        401.5,
        'abc',
        '',
        true,
        <String, Object?>{},
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        expect(fiatStatusCode(value), isNull, reason: '$value');
      }
    });
  });

  group('safeProviderCode', () {
    test('keeps letters, digits, dots and underscores', () {
      expect(safeProviderCode('400'), '400');
      expect(safeProviderCode(400), '400');
      expect(safeProviderCode('ERR_LIMIT.v2'), 'ERR_LIMIT.v2');
      expect(safeProviderCode('a' * 64), 'a' * 64);
    });

    test('is null for anything a log should not hold', () {
      for (final value in <Object?>[
        null,
        '',
        'abc-def',
        'a b',
        'key=abc',
        'abc\n',
        'ünïcode',
        'a' * 65,
      ]) {
        expect(safeProviderCode(value), isNull, reason: '$value');
      }
    });
  });
}
