import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:komodo_cex_market_data/komodo_cex_market_data.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:logging/logging.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _Feed extends Mock implements CexRepository {}

class _Exchange extends Mock implements CexRepository {}

class _Manager with RepositoryFallbackMixin {
  _Manager(
    this.priceRepositories, {
    this.reportInterval = const Duration(hours: 1),
  });

  final Duration reportInterval;

  @override
  final List<CexRepository> priceRepositories;

  @override
  final RepositorySelectionStrategy selectionStrategy =
      DefaultRepositorySelectionStrategy();

  @override
  Duration get unsupportedReportInterval => reportInterval;
}

AssetId _asset(String ticker) => AssetId(
  id: ticker,
  name: ticker,
  symbol: AssetSymbol(assetConfigId: ticker),
  chainId: AssetChainId(chainId: 0),
  derivationPath: null,
  subClass: CoinSubClass.utxo,
);

void main() {
  late _Feed feed;
  late _Exchange exchange;
  late List<LogRecord> reports;
  late StreamSubscription<LogRecord> subscription;

  setUpAll(() {
    registerFallbackValue(_asset('MCL'));
    registerFallbackValue(Stablecoin.usdt);
    registerFallbackValue(PriceRequestType.currentPrice);
  });

  setUp(() {
    feed = _Feed();
    exchange = _Exchange();
    for (final repo in <CexRepository>[feed, exchange]) {
      when(() => repo.supports(any(), any(), any()))
          .thenAnswer((_) async => false);
    }
    reports = [];
    subscription = Logger.root.onRecord
        .where(
          (record) =>
              record.loggerName == 'RepositoryFallbackMixin' &&
              record.level == Level.INFO,
        )
        .listen(reports.add);
  });

  tearDown(() => subscription.cancel());

  Future<Decimal?> lookUp(
    _Manager manager,
    String ticker, [
    PriceRequestType requestType = PriceRequestType.currentPrice,
  ]) => manager.tryRepositoriesInOrderMaybe(
    _asset(ticker),
    Stablecoin.usdt,
    requestType,
    (repo) => repo.getCoinFiatPrice(_asset(ticker)),
    'maybeFiatPrice',
  );

  group('An asset no repository supports', () {
    test('is reported once at INFO, not on every lookup', () async {
      final manager = _Manager([feed, exchange]);

      expect(await lookUp(manager, 'MCL'), isNull);
      expect(await lookUp(manager, 'MCL'), isNull);

      expect(reports, hasLength(1));
      expect(reports.single.message, contains('MCL/USDT'));
      expect(reports.single.message, contains('currentPrice'));
    });

    test('is reported again once the interval has passed', () async {
      final manager = _Manager([feed, exchange], reportInterval: Duration.zero);

      await lookUp(manager, 'MCL');
      await lookUp(manager, 'MCL');

      expect(reports, hasLength(2));
    });

    test('is reported for each asset and request type', () async {
      final manager = _Manager([feed, exchange]);

      await lookUp(manager, 'MCL');
      await lookUp(manager, 'MCL', PriceRequestType.priceHistory);
      await lookUp(manager, 'ABC');

      expect(reports, hasLength(3));
    });
  });

  group('An asset is not reported as unsupported', () {
    test('while a repository that serves it is in backoff', () async {
      final manager = _Manager([feed, exchange]);
      when(() => feed.supports(any(), any(), any()))
          .thenAnswer((_) async => true);
      when(
        () => feed.getCoinFiatPrice(
          any(),
          fiatCurrency: any(named: 'fiatCurrency'),
        ),
      ).thenThrow(Exception('HTTP 429: Too Many Requests'));

      expect(await lookUp(manager, 'KMD'), isNull);
      expect(await lookUp(manager, 'KMD'), isNull);

      verify(
        () => feed.getCoinFiatPrice(
          any(),
          fiatCurrency: any(named: 'fiatCurrency'),
        ),
      ).called(1);
      expect(reports, isEmpty);
    });

    test('when a repository cannot check its support', () async {
      final manager = _Manager([feed, exchange]);
      when(() => exchange.supports(any(), any(), any()))
          .thenThrow(StateError('Coin list fetch is in cooldown'));

      expect(await lookUp(manager, 'MCL'), isNull);

      expect(reports, isEmpty);
    });
  });
}
