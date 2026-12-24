import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';

import '../fixtures.dart';

/// A reply from the proxy: an HTTP status and a body, encoded as JSON unless
/// it is a String already.
typedef ProxyReply = (int status, Object? body);

/// Transak's fiat-currencies reply as the proxy relays it.
const Map<String, Object?> transakFiatCurrenciesReply = {
  'response': [
    {
      'symbol': 'EUR',
      'name': 'Euro',
      'isAllowed': true,
      'paymentOptions': [
        {
          'id': 'credit_debit_card',
          'name': 'Card Payment',
          'isActive': true,
          'limitCurrency': 'EUR',
          'minAmount': 30,
          'maxAmount': 3000,
        },
        {
          'id': 'sepa_bank_transfer',
          'name': 'SEPA Bank Transfer',
          'isActive': true,
          'limitCurrency': 'USD',
          'minAmount': 30,
          'maxAmount': 15000,
        },
        {'id': 'apple_pay', 'name': 'Apple Pay', 'isActive': false},
      ],
    },
    {
      'symbol': 'USD',
      'name': 'US Dollar',
      'isAllowed': true,
      'paymentOptions': [
        {
          'id': 'credit_debit_card',
          'name': 'Card Payment',
          'isActive': true,
          'limitCurrency': 'USD',
          'minAmount': '30',
          'maxAmount': '3000',
        },
      ],
    },
    {
      'symbol': 'GBP',
      'name': 'British Pound',
      'isAllowed': false,
      'paymentOptions': [
        {'id': 'credit_debit_card', 'name': 'Card Payment', 'isActive': true},
      ],
    },
  ],
};

/// The crypto amount every echoed quote delivers.
const quotedCryptoAmount = '0.0021';

/// The host's on-ramp proxy for Transak: it answers each endpoint with the
/// handler a test sets, Transak's usual replies by default, and records
/// every request.
class FakeTransakProxy {
  /// Creates a proxy whose sessions open checkout pages on [widgetHost].
  FakeTransakProxy({
    String widgetHost = TransakFiatProvider.productionWidgetHost,
  }) {
    handlers.addAll({
      TransakFiatProvider.fiatCurrenciesEndpoint: (_) =>
          (200, transakFiatCurrenciesReply),
      TransakFiatProvider.cryptoCurrenciesEndpoint: (_) =>
          (200, transakCryptoCurrenciesReply),
      TransakFiatProvider.quotesEndpoint: (request) =>
          (200, echoQuote(request)),
      TransakFiatProvider.sessionEndpoint: (_) => (
        200,
        {
          'data': {
            'widgetUrl':
                'https://$widgetHost?apiKey=partner-key&sessionId=session-1',
          },
        },
      ),
    });
  }

  /// How each endpoint answers, by endpoint.
  final Map<String, FutureOr<ProxyReply> Function(http.Request request)>
  handlers = {};

  /// Every request, in order.
  final List<http.Request> requests = [];

  /// The proxy as an HTTP client.
  late final http.Client client = MockClient((request) async {
    requests.add(request);
    final endpoint = request.url.queryParameters['endpoint'];
    final handler = handlers[endpoint];
    if (handler == null) {
      return http.Response(
        jsonEncode({'error': 'Unknown endpoint or method'}),
        400,
      );
    }
    final (status, body) = await handler(request);
    return http.Response(body is String ? body : jsonEncode(body), status);
  });

  /// The requests to [endpoint].
  List<http.Request> requestsTo(String endpoint) => [
    for (final request in requests)
      if (request.url.queryParameters['endpoint'] == endpoint) request,
  ];

  /// Transak's quote for exactly what [request] asks.
  static Map<String, Object?> echoQuote(
    http.Request request, {
    Map<String, Object?> changes = const {},
  }) {
    final query = request.url.queryParameters;
    return {
      'response': {
        'fiatCurrency': query['fiatCurrency'],
        'cryptoCurrency': query['cryptoCurrency'],
        'network': query['network'],
        'paymentMethod': query['paymentMethod'],
        'fiatAmount': num.parse(query['fiatAmount']!),
        'cryptoAmount': num.parse(quotedCryptoAmount),
        'isBuyOrSell': 'BUY',
        ...changes,
      },
    };
  }
}

/// A Transak provider over [proxy], in production unless [testMode].
TransakFiatProvider transakOver(
  FakeTransakProxy proxy, {
  bool testMode = false,
  TransakOrderChannel? orderChannel,
  String Function()? newOrderId,
  DateTime Function()? now,
}) => TransakFiatProvider(
  proxy: FiatOnrampProxyConfig(
    baseUrl: Uri.parse('https://proxy.example.com'),
    testMode: testMode,
  ),
  referrerDomain: 'wallet.example.com',
  httpClient: proxy.client,
  orderChannel: orderChannel,
  newOrderId: newOrderId,
  now: now,
);
