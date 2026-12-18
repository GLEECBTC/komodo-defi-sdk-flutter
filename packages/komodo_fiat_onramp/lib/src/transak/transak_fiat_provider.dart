import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:http/http.dart' as http;
import 'package:komodo_defi_types/komodo_defi_type_utils.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_asset_listing.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_checkout.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_currency.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_offer.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_onramp_failure.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_payment_method.dart';
import 'package:komodo_fiat_onramp/src/provider/fiat_onramp_provider.dart';
import 'package:komodo_fiat_onramp/src/provider/fiat_onramp_proxy_client.dart';
import 'package:komodo_fiat_onramp/src/transak/transak_order_channel.dart';
import 'package:komodo_fiat_onramp/src/transak/transak_order_status.dart';
import 'package:komodo_fiat_onramp/src/transak/transak_responses.dart';
import 'package:logging/logging.dart';
import 'package:uuid/uuid.dart';

/// Transak, through the host's on-ramp proxy.
///
/// The proxy's route is described in `contract/transak_proxy.json`. Checkout
/// runs on Transak's own page, which needs the platform browser: Transak's
/// identity checks fail inside embedded web views.
class TransakFiatProvider implements FiatOnrampProvider {
  /// Creates the provider, reached through the host's proxy at [proxy].
  ///
  /// [referrerDomain] is the domain or app id Transak knows the host by: the
  /// page's host on the web, the app's package name or bundle id on mobile.
  /// An injected [httpClient] stays the caller's to close.
  TransakFiatProvider({
    required FiatOnrampProxyConfig proxy,
    required this.referrerDomain,
    http.Client? httpClient,
    TransakOrderChannel? orderChannel,
    String Function()? newOrderId,
  }) : _client = FiatOnrampProxyClient(proxy, httpClient: httpClient),
       _orderChannel = orderChannel ?? TransakOrderChannel(),
       _newOrderId = newOrderId ?? const Uuid().v4;

  /// The proxy route for Transak.
  static const route = '/api/v1/transak';

  /// Transak's fiat catalogue.
  static const fiatCurrenciesEndpoint =
      '/fiat/public/v1/currencies/fiat-currencies';

  /// Transak's crypto catalogue.
  static const cryptoCurrenciesEndpoint =
      '/cryptocoverage/api/v1/public/crypto-currencies';

  /// Transak's price quotes.
  static const quotesEndpoint = '/api/v1/pricing/public/quotes';

  /// Transak's checkout sessions.
  static const sessionEndpoint = '/api/v2/auth/session';

  /// The checkout host in Transak's sandbox.
  static const stagingWidgetHost = 'global-stg.transak.com';

  /// The checkout host in production.
  static const productionWidgetHost = 'global.transak.com';

  /// The domain or app id the checkout says it comes from.
  final String referrerDomain;

  final FiatOnrampProxyClient _client;
  final TransakOrderChannel _orderChannel;
  final String Function() _newOrderId;

  Future<List<TransakFiat>>? _fiats;
  Future<List<FiatAssetListing>>? _listings;

  static final _log = Logger('TransakFiatProvider');

  @override
  String get id => transakProviderId;

  @override
  String get name => 'Transak';

  /// The checkout host for the proxy's environment.
  String get widgetHost =>
      _client.config.testMode ? stagingWidgetHost : productionWidgetHost;

  @override
  Future<List<FiatCurrency>> fiatCurrencies() async => [
    for (final fiat in await _fiatCatalogue())
      FiatCurrency(code: fiat.symbol, name: fiat.name),
  ];

  @override
  Future<List<Asset>> purchasableAssets(Iterable<Asset> walletAssets) async {
    final assets = walletAssets.toList();
    final listings = (await _listingCatalogue()).listingsFor(assets);
    return [
      for (final asset in assets)
        if (listings.containsKey(asset.id)) asset,
    ];
  }

  @override
  Future<List<FiatPaymentMethod>> paymentMethods({
    required FiatCurrency fiat,
    required Asset asset,
  }) async {
    final fiats = await _fiatCatalogue();
    final options = [
      for (final entry in fiats)
        if (entry.symbol == fiat.code) ...entry.paymentOptions,
    ];
    return [
      for (final option in options)
        FiatPaymentMethod(
          providerId: id,
          providerName: name,
          id: option.id,
          name: option.name,
          limit: option.limitIn(fiat.code),
        ),
    ];
  }

  @override
  Future<FiatQuote> quote({
    required FiatPaymentMethod method,
    required FiatCurrency fiat,
    required Asset asset,
    required Decimal amount,
  }) async {
    final listing = await _listingFor(asset);
    final reply = await _client.get(
      route,
      quotesEndpoint,
      providerId: id,
      readRefusal: transakRefusalIn,
      query: {
        'fiatCurrency': fiat.code,
        'cryptoCurrency': listing.code,
        'network': listing.network,
        'paymentMethod': method.id,
        'fiatAmount': amount.toString(),
      },
    );
    final quote = _parse(reply, TransakQuote.fromReply);
    final quotedMethod = quote.paymentMethod;
    // A quote for anything but the request would put a wrong price in front
    // of the buyer.
    if (quote.fiatCurrency != fiat.code ||
        quote.cryptoCurrency != listing.code ||
        quote.network != listing.network ||
        quote.fiatAmount != amount ||
        (quotedMethod != null && quotedMethod != method.id)) {
      _log.warning('Transak quoted something other than the request');
      throw FiatProviderUnavailable(providerId: id);
    }
    return FiatQuote(
      method: method,
      fiat: fiat,
      asset: asset,
      fiatAmount: quote.fiatAmount,
      cryptoAmount: quote.cryptoAmount,
    );
  }

  @override
  Future<FiatCheckout> createCheckout({
    required FiatQuote quote,
    required String address,
  }) async {
    final listing = await _listingFor(quote.asset);
    final orderId = _newOrderId();
    final reply = await _client.post(
      route,
      sessionEndpoint,
      providerId: id,
      readRefusal: transakRefusalIn,
      body: {
        'widgetParams': {
          'cryptoCurrencyCode': listing.code,
          'network': listing.network,
          'walletAddress': address,
          'disableWalletAddressForm': true,
          'fiatCurrency': quote.fiat.code,
          'fiatAmount': quote.fiatAmount.toDouble(),
          'defaultPaymentMethod': quote.method.id,
          'partnerOrderId': orderId,
          'referrerDomain': referrerDomain,
        },
      },
    );
    final url = _parse(reply, transakWidgetUrlIn);
    if (!isCheckoutUrl(url)) {
      _log.warning('Transak returned a checkout URL off $widgetHost');
      throw FiatProviderUnavailable(providerId: id);
    }
    return FiatCheckout(
      providerId: id,
      providerName: name,
      orderId: orderId,
      url: url,
    );
  }

  /// Whether [url] is a checkout page of the proxy's Transak environment.
  bool isCheckoutUrl(Uri url) =>
      url.scheme == 'https' &&
      url.host == widgetHost &&
      !url.hasPort &&
      url.userInfo.isEmpty &&
      (url.queryParameters['apiKey']?.isNotEmpty ?? false) &&
      (url.queryParameters['sessionId']?.isNotEmpty ?? false);

  @override
  Stream<FiatOrderStatus> watchOrder(FiatCheckout checkout) {
    final apiKey = checkout.url.queryParameters['apiKey'];
    if (apiKey == null || apiKey.isEmpty) return const Stream.empty();
    // A pipeline, not a generator, so that cancelling it reaches the channel
    // at once.
    return _orderChannel
        .statuses('${apiKey}_${checkout.orderId}')
        .map(transakOrderStatus)
        .transform(_untilFinal);
  }

  /// Ends the stream after the first final status, which closes the channel.
  static final _untilFinal =
      StreamTransformer<FiatOrderStatus, FiatOrderStatus>.fromHandlers(
        handleData: (status, sink) {
          sink.add(status);
          if (status.isFinal) sink.close();
        },
      );

  Future<List<TransakFiat>> _fiatCatalogue() => _fiats ??= _catalogue(
    fiatCurrenciesEndpoint,
    TransakFiat.listFrom,
    forget: () => _fiats = null,
  );

  Future<List<FiatAssetListing>> _listingCatalogue() =>
      _listings ??= _catalogue(
        cryptoCurrenciesEndpoint,
        transakListingsIn,
        forget: () => _listings = null,
      );

  /// A catalogue, kept for the provider's life once loaded. A failed load is
  /// forgotten, so the next call tries again.
  Future<T> _catalogue<T>(
    String endpoint,
    T Function(JsonMap reply) parse, {
    required void Function() forget,
  }) => _client
      .get(route, endpoint, providerId: id, readRefusal: transakRefusalIn)
      .then((reply) => _parse(reply, parse))
      .onError<Object>((error, stackTrace) {
        forget();
        Error.throwWithStackTrace(error, stackTrace);
      });

  /// Transak's listing of [asset].
  Future<FiatAssetListing> _listingFor(Asset asset) async {
    final listing = (await _listingCatalogue()).listingFor(asset);
    if (listing == null) throw FiatProviderUnavailable(providerId: id);
    return listing;
  }

  T _parse<T>(JsonMap reply, T Function(JsonMap reply) parse) {
    try {
      return parse(reply);
    } on FormatException {
      _log.warning('Transak sent a reply it could not read');
      throw FiatProviderUnavailable(providerId: id);
    }
  }
}
