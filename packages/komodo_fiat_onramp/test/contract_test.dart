import 'dart:convert';
import 'dart:io';

import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:test/test.dart';

import 'fixtures.dart';
import 'transak/fake_transak_proxy.dart';

typedef _Json = Map<String, dynamic>;

final _Json _contract =
    jsonDecode(File('contract/transak_proxy.json').readAsStringSync()) as _Json;

_Json _route() => _contract['route'] as _Json;

_Json _endpoint(String path) => (_contract['endpoints'] as List<dynamic>)
    .cast<_Json>()
    .singleWhere((endpoint) => endpoint['path'] == path);

_Json _environment(String name) =>
    (_contract['environments'] as _Json)[name] as _Json;

/// Receive addresses as the wallet gives them, by ticker.
const _addresses = {
  'BTC': 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq',
  'ETH': '0x71C7656EC7ab88b098defB751B7401B5f6d8976F',
  'USDT-TRC20': 'TJRabPrwbZy45sbavfcjinPJC18kjpRTv8',
  'USDC-SOL': '7EcDhSYGxXyscszYEp35KHN8vvw3svAuLKTzXwCFLtV',
  'ATOM': 'cosmos1zg69v7ys40x77y352eufp27daufrg4ncnjqz7q',
};

const _amounts = ['100', '100.5', '0.01', '999999999.99'];

/// Checks [value] of [field] against its [rule] in the contract.
void _expectSatisfies(String field, Object? value, _Json rule) {
  final reason = '$field = $value';
  switch (rule['type']) {
    case 'string':
      expect(value, isA<String>(), reason: reason);
      if (rule['pattern'] case final String pattern) {
        expect(
          RegExp(pattern).hasMatch(value! as String),
          isTrue,
          reason: '$reason, against $pattern',
        );
      }
    case 'const':
      expect(value, rule['value'], reason: reason);
    case 'number':
      expect(value, isA<num>(), reason: reason);
      final number = value! as num;
      if (rule['exclusiveMinimum'] case final num min) {
        expect(number, greaterThan(min), reason: reason);
      }
      if (rule['minimum'] case final num min) {
        expect(number, greaterThanOrEqualTo(min), reason: reason);
      }
      if (rule['maximum'] case final num max) {
        expect(number, lessThanOrEqualTo(max), reason: reason);
      }
      if (rule['exclusiveMaximum'] case final num max) {
        expect(number, lessThan(max), reason: reason);
      }
    case 'oneOf':
      // The allowed values are in the deployment file, so only the shape is
      // checked here.
      expect(value, isA<String>(), reason: reason);
      expect(value, isNotEmpty, reason: reason);
    default:
      fail('$field has a rule this test does not check: $rule');
  }
}

void main() {
  test("the route is the provider's", () {
    final route = _route();

    expect(route['path'], TransakFiatProvider.route);
    expect(route['endpointParameter'], 'endpoint');
    expect(route['testModeParameter'], 'is_test_mode');
    expect(route['testModeValues'], {'true': 'staging', 'false': 'production'});
    expect(route['defaultEnvironment'], 'production');
  });

  test('the proxy never answers its own refusals with the status a client '
      "reads as Transak refusing the proxy's credentials", () {
    final statuses = (_contract['proxyErrors'] as _Json)['statuses'] as _Json;

    expect(statuses.values, isNot(contains(401)));
    for (final status in statuses.values) {
      expect(status, inInclusiveRange(400, 599));
    }
  });

  test('the client waits longer than the proxy spends on Transak', () {
    final client = (_contract['client'] as _Json)['timeoutSeconds'] as int;
    final limits = _contract['limits'] as _Json;

    expect(
      FiatOnrampProxyConfig(baseUrl: Uri.parse('https://proxy.test')).timeout,
      Duration(seconds: client),
    );
    expect(limits['upstreamTimeoutSeconds'] as int, lessThan(client));
  });

  test('every endpoint the provider calls is in the contract, with the '
      'method it uses', () async {
    final proxy = FakeTransakProxy();
    final transak = transakOver(proxy);
    final btc = registryAssets['BTC'];

    await transak.fiatCurrencies();
    await transak.purchasableAssets([btc]);
    final method = (await transak.paymentMethods(fiat: eur, asset: btc)).first;
    final quote = await transak.quote(
      method: method,
      fiat: eur,
      asset: btc,
      amount: dec('100'),
    );
    await transak.createCheckout(quote: quote, address: _addresses['BTC']!);

    final contracted = {
      for (final endpoint
          in (_contract['endpoints'] as List<dynamic>).cast<_Json>())
        endpoint['path'] as String: endpoint['method'] as String,
    };
    final called = {
      for (final request in proxy.requests)
        request.url.queryParameters['endpoint']!: request.method,
    };
    expect(called, contracted);
    expect(contracted.keys, {
      TransakFiatProvider.fiatCurrenciesEndpoint,
      TransakFiatProvider.cryptoCurrenciesEndpoint,
      TransakFiatProvider.quotesEndpoint,
      TransakFiatProvider.sessionEndpoint,
    });
    for (final request in proxy.requests) {
      expect(request.url.path, TransakFiatProvider.route);
    }
  });

  test('the provider asks for the sandbox the way the route says', () async {
    for (final testMode in [true, false]) {
      final proxy = FakeTransakProxy();
      await transakOver(proxy, testMode: testMode).fiatCurrencies();

      final sent = proxy.requests.single.url.queryParameters['is_test_mode'];
      final environments = _route()['testModeValues'] as _Json;
      expect(environments[sent], testMode ? 'staging' : 'production');
    }
  });

  test('the quote query is exactly what the contract allows', () async {
    final contract = _endpoint(TransakFiatProvider.quotesEndpoint);
    final rules = contract['query'] as _Json;
    final required = (contract['required'] as List<dynamic>).cast<String>();
    final injected = (contract['injectQuery'] as _Json).keys;
    final proxy = FakeTransakProxy();
    final transak = transakOver(proxy);

    for (final ticker in _addresses.keys) {
      for (final amount in _amounts) {
        await transak.quote(
          method: paymentMethod('credit_debit_card'),
          fiat: eur,
          asset: registryAssets[ticker],
          amount: dec(amount),
        );
      }
    }

    final requests = proxy.requestsTo(TransakFiatProvider.quotesEndpoint);
    expect(requests, hasLength(_addresses.length * _amounts.length));
    for (final request in requests) {
      final query = {...request.url.queryParameters}
        ..remove(_route()['endpointParameter'])
        ..remove(_route()['testModeParameter']);
      expect(query.keys, unorderedEquals(rules.keys));
      expect(query.keys, containsAll(required));
      for (final key in injected) {
        expect(query, isNot(contains(key)));
      }
      for (final MapEntry(key: field, :value) in query.entries) {
        _expectSatisfies(field, value, rules[field] as _Json);
      }
    }
  });

  group('the session body', () {
    final contract = _endpoint(TransakFiatProvider.sessionEndpoint);
    final widgetParams = (contract['body'] as _Json)['widgetParams'] as _Json;
    final rules = widgetParams['fields'] as _Json;
    final required = (widgetParams['required'] as List<dynamic>).cast<String>();
    final injected = (widgetParams['inject'] as _Json).keys;

    void expectAllowed(String body) {
      final decoded = jsonDecode(body) as _Json;
      expect(decoded.keys, ['widgetParams']);
      final params = decoded['widgetParams'] as _Json;
      expect(params.keys, unorderedEquals(rules.keys));
      expect(params.keys, containsAll(required));
      for (final key in injected) {
        expect(params, isNot(contains(key)));
      }
      for (final MapEntry(key: field, :value) in params.entries) {
        _expectSatisfies(field, value, rules[field] as _Json);
      }
    }

    test('is exactly what the contract allows', () async {
      final proxy = FakeTransakProxy();
      final transak = transakOver(
        proxy,
        newOrderId: () => '3f2504e0-4f89-41d3-9a0c-0305e82c3301',
      );

      for (final MapEntry(key: ticker, value: address) in _addresses.entries) {
        for (final amount in _amounts) {
          final quote = quoteOf(
            paymentMethod('credit_debit_card'),
            asset: registryAssets[ticker],
            fiatAmount: amount,
            crypto: '1',
          );
          await transak.createCheckout(quote: quote, address: address);
        }
      }

      final requests = proxy.requestsTo(TransakFiatProvider.sessionEndpoint);
      expect(requests, hasLength(_addresses.length * _amounts.length));
      for (final request in requests) {
        expect(request.url.queryParameters.keys, {
          _route()['endpointParameter'],
          _route()['testModeParameter'],
        });
        expectAllowed(request.body);
      }
    });

    test('carries order ids from the default generator that the contract '
        'allows', () async {
      final proxy = FakeTransakProxy();
      final transak = transakOver(proxy);
      final quote = quoteOf(
        paymentMethod('credit_debit_card'),
        asset: registryAssets['BTC'],
        fiatAmount: '100',
        crypto: '0.001',
      );

      final orderIds = <String>{};
      for (var i = 0; i < 20; i++) {
        final checkout = await transak.createCheckout(
          quote: quote,
          address: _addresses['BTC']!,
        );
        orderIds.add(checkout.orderId);
      }

      expect(orderIds, hasLength(20));
      for (final request in proxy.requestsTo(
        TransakFiatProvider.sessionEndpoint,
      )) {
        expectAllowed(request.body);
      }
    });
  });

  test("the contract's checkout hosts are the provider's", () {
    expect(_environment('staging')['widgetHosts'], [
      TransakFiatProvider.stagingWidgetHost,
    ]);
    expect(_environment('production')['widgetHosts'], [
      TransakFiatProvider.productionWidgetHost,
    ]);
  });

  test('no environment carries values that belong to a deployment', () {
    final environments = _contract['environments'] as _Json;

    expect(environments.keys, unorderedEquals(['staging', 'production']));
    for (final MapEntry(key: name, value: environment)
        in environments.entries) {
      for (final key in ['apiKeyEnv', 'apiSecretEnv', 'referrerDomains']) {
        expect(environment as _Json, isNot(contains(key)), reason: name);
      }
    }
  });

  test('the fixture assets used above are Transak listings', () {
    for (final ticker in _addresses.keys) {
      expect(transakListingByTicker[ticker], isNotNull, reason: ticker);
      expect(registryAssets[ticker], isA<Asset>());
    }
  });
}
