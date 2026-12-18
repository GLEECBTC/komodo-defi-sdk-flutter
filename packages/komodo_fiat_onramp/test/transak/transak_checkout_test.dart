import 'dart:async';
import 'dart:convert';

import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:test/test.dart';

import '../fixtures.dart';
import 'fake_transak_proxy.dart';

const _outage = FiatProviderUnavailable(providerId: 'transak');
const _orderId = '3f2504e0-4f89-41d3-9a0c-0305e82c3301';
const _address = 'TJRabPrwbZy45sbavfcjinPJC18kjpRTv8';

/// An order channel whose statuses the test publishes.
class _FakeOrderChannel extends TransakOrderChannel {
  final List<String> channels = [];
  final StreamController<String> published = StreamController<String>();

  @override
  Stream<String> statuses(String channel) {
    channels.add(channel);
    return published.stream;
  }
}

void main() {
  late FakeTransakProxy proxy;
  late TransakFiatProvider transak;
  final card = paymentMethod('credit_debit_card');
  final quote = quoteOf(
    card,
    asset: registryAssets['USDT-TRC20'],
    fiatAmount: '100.5',
    crypto: '99.1',
  );

  void answerSessionsWith(String widgetUrl) {
    proxy.handlers[TransakFiatProvider.sessionEndpoint] = (_) => (
      200,
      {
        'data': {'widgetUrl': widgetUrl},
      },
    );
  }

  setUp(() {
    proxy = FakeTransakProxy();
    transak = transakOver(proxy, newOrderId: () => _orderId);
  });

  group('createCheckout', () {
    test('posts exactly the widget parameters of the quote', () async {
      await transak.createCheckout(quote: quote, address: _address);

      final request = proxy.requestsTo(TransakFiatProvider.sessionEndpoint);
      expect(request.single.method, 'POST');
      expect(request.single.url.queryParameters, {
        'endpoint': TransakFiatProvider.sessionEndpoint,
        'is_test_mode': 'false',
      });
      final body = jsonDecode(request.single.body) as Map<String, dynamic>;
      expect(body, {
        'widgetParams': {
          'cryptoCurrencyCode': 'USDT',
          'network': 'tron',
          'walletAddress': _address,
          'disableWalletAddressForm': true,
          'fiatCurrency': 'EUR',
          'fiatAmount': 100.5,
          'defaultPaymentMethod': 'credit_debit_card',
          'partnerOrderId': _orderId,
          'referrerDomain': 'wallet.example.com',
        },
      });
      final params = body['widgetParams'] as Map<String, dynamic>;
      expect(params['fiatAmount'], isA<num>());
    });

    test('returns the checkout page for the order', () async {
      final checkout = await transak.createCheckout(
        quote: quote,
        address: _address,
      );

      expect(
        checkout,
        FiatCheckout(
          providerId: 'transak',
          providerName: 'Transak',
          orderId: _orderId,
          url: Uri.parse(
            'https://global.transak.com?apiKey=partner-key&sessionId=session-1',
          ),
        ),
      );
    });

    test('opens each order under a new id', () async {
      final ids = ['id-1', 'id-2'];
      transak = transakOver(proxy, newOrderId: () => ids.removeAt(0));

      final first = await transak.createCheckout(
        quote: quote,
        address: _address,
      );
      final second = await transak.createCheckout(
        quote: quote,
        address: _address,
      );

      expect([first.orderId, second.orderId], ['id-1', 'id-2']);
    });

    test("passes Transak's reason for refusing on to the caller", () async {
      proxy.handlers[TransakFiatProvider.sessionEndpoint] = (_) => (
        400,
        {
          'error': {'statusCode': 400, 'message': 'Invalid wallet address'},
        },
      );

      await expectLater(
        transak.createCheckout(quote: quote, address: _address),
        throwsA(
          const FiatProviderRejected(
            providerId: 'transak',
            message: 'Invalid wallet address',
            statusCode: 400,
          ),
        ),
      );
    });

    test('is unavailable for an asset Transak does not list', () async {
      final trx = quoteOf(
        card,
        asset: registryAssets['TRX'],
        fiatAmount: '100',
        crypto: '300',
      );

      await expectLater(
        transak.createCheckout(quote: trx, address: _address),
        throwsA(_outage),
      );
      expect(proxy.requestsTo(TransakFiatProvider.sessionEndpoint), isEmpty);
    });
  });

  group('the checkout page', () {
    test('is on global.transak.com in production and global-stg.transak.com '
        'in test mode', () async {
      expect(transak.widgetHost, 'global.transak.com');
      final staging = transakOver(
        FakeTransakProxy(widgetHost: TransakFiatProvider.stagingWidgetHost),
        testMode: true,
      );
      expect(staging.widgetHost, 'global-stg.transak.com');

      final checkout = await staging.createCheckout(
        quote: quote,
        address: _address,
      );
      expect(checkout.url.host, 'global-stg.transak.com');
    });

    for (final url in [
      'https://global.transak.com?apiKey=k&sessionId=s',
      'https://global.transak.com/?apiKey=k&sessionId=s&themeColor=000000',
      'https://global.transak.com:443/?apiKey=k&sessionId=s',
    ]) {
      test('may be $url', () async {
        answerSessionsWith(url);

        final checkout = await transak.createCheckout(
          quote: quote,
          address: _address,
        );

        expect(checkout.url, Uri.parse(url));
      });
    }

    for (final url in [
      'http://global.transak.com?apiKey=k&sessionId=s',
      'https://global-stg.transak.com?apiKey=k&sessionId=s',
      'https://evil.example.com?apiKey=k&sessionId=s',
      'https://global.transak.com.evil.example.com?apiKey=k&sessionId=s',
      'https://global.transak.com:8443?apiKey=k&sessionId=s',
      'https://user@global.transak.com?apiKey=k&sessionId=s',
      'https://user:pass@global.transak.com?apiKey=k&sessionId=s',
      'https://global.transak.com?sessionId=s',
      'https://global.transak.com?apiKey=&sessionId=s',
      'https://global.transak.com?apiKey=k',
      'https://global.transak.com?apiKey=k&sessionId=',
      'javascript:alert(1)',
    ]) {
      test('may not be $url', () async {
        answerSessionsWith(url);

        await expectLater(
          transak.createCheckout(quote: quote, address: _address),
          throwsA(_outage),
        );
      });
    }

    test('may not be in production when the proxy is in test mode', () async {
      final staging = transakOver(
        FakeTransakProxy(),
        testMode: true,
      );

      await expectLater(
        staging.createCheckout(quote: quote, address: _address),
        throwsA(_outage),
      );
    });

    test('must be in the reply', () async {
      proxy.handlers[TransakFiatProvider.sessionEndpoint] = (_) => (
        200,
        {'data': <String, Object?>{}},
      );

      await expectLater(
        transak.createCheckout(quote: quote, address: _address),
        throwsA(_outage),
      );
    });
  });

  group('watchOrder', () {
    late _FakeOrderChannel orderChannel;

    setUp(() {
      orderChannel = _FakeOrderChannel();
      transak = transakOver(
        proxy,
        orderChannel: orderChannel,
        newOrderId: () => _orderId,
      );
    });

    test('follows <apiKey>_<orderId> until a final status', () async {
      final checkout = await transak.createCheckout(
        quote: quote,
        address: _address,
      );
      final statuses = <FiatOrderStatus>[];
      final done = Completer<void>();
      transak.watchOrder(checkout).listen(statuses.add, onDone: done.complete);

      orderChannel.published
        ..add('AWAITING_PAYMENT_FROM_USER')
        ..add('processing')
        ..add('SOMETHING_NEW')
        ..add('COMPLETED')
        ..add('FAILED');
      await done.future;

      expect(orderChannel.channels, ['partner-key_$_orderId']);
      expect(statuses, [
        FiatOrderStatus.pendingPayment,
        FiatOrderStatus.inProgress,
        FiatOrderStatus.inProgress,
        FiatOrderStatus.success,
      ]);
      expect(orderChannel.published.hasListener, isFalse);
    });

    test('ends at once for a checkout page without an apiKey', () async {
      final checkout = FiatCheckout(
        providerId: 'transak',
        providerName: 'Transak',
        orderId: _orderId,
        url: Uri.parse('https://global.transak.com?sessionId=s'),
      );

      expect(await transak.watchOrder(checkout).toList(), isEmpty);
      expect(orderChannel.channels, isEmpty);
    });
  });
}
