import 'dart:async';

import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import '../fixtures.dart';
import 'onramp_mocks.dart';

const _refusal = FiatProviderRejected(
  providerId: 'transak',
  message: 'Invalid wallet address',
  statusCode: 400,
);

/// What one wallet starts is dropped once another wallet, or none, signs in:
/// a purchase pays into the address of the wallet that was signed in when it
/// started.
void main() {
  late OnrampMocks mocks;

  setUpAll(registerFallbacks);
  setUp(() {
    mocks = OnrampMocks();
    addTearDown(mocks.orders.dispose);
  });

  /// A signed-in buyer ready to pay, whose checkout opens when the test
  /// completes [opening].
  Future<FiatOnrampBloc> submitting(Completer<FiatCheckout> opening) async {
    // Like the repository, it records the order once the checkout opens.
    when(mocks.createCheckout).thenAnswer(
      (_) => opening.future.then((checkout) {
        mocks.orders.open(checkout);
        return checkout;
      }),
    );
    final bloc = mocks.bloc()
      ..add(const FiatOnrampStarted(signedIn: true))
      ..add(const FiatOnrampAmountChanged('100'));
    await pumpEventQueue();
    expect(bloc.state.canSubmit, isTrue);
    bloc.add(const FiatOnrampSubmitted());
    await pumpEventQueue();
    expect(bloc.state.submitting, isTrue);
    return bloc;
  }

  group('a checkout that opens after the wallet changed stays shut, and '
      'its order is forgotten,', () {
    for (final signedIn in [true, false]) {
      final change = signedIn ? 'another wallet signs in' : 'it signs out';
      test('when $change', () async {
        final opening = Completer<FiatCheckout>();
        final bloc = await submitting(opening);

        bloc.add(FiatOnrampSignInChanged(signedIn: signedIn));
        await pumpEventQueue();
        opening.complete(checkout);
        await pumpEventQueue();

        expect(bloc.state.submitting, isFalse);
        expect(bloc.state.checkout, isNull);
        expect(bloc.state.signedIn, signedIn);
        expect(bloc.state.order, isNull);
        expect(mocks.orders.current, isEmpty);
        expect(mocks.provider.feeds.single.hasListener, isFalse);
        await bloc.close();
      });
    }

    test('and its failure is not shown to the next wallet', () async {
      final opening = Completer<FiatCheckout>();
      final bloc = await submitting(opening);

      bloc.add(const FiatOnrampSignInChanged(signedIn: true));
      await pumpEventQueue();
      opening.completeError(_refusal);
      await pumpEventQueue();

      expect(bloc.state.submitting, isFalse);
      expect(bloc.state.checkoutFailure, isNull);
      await bloc.close();
    });
  });

  test('addresses that load after the wallet signed out are dropped', () async {
    final loading = Completer<AssetPubkeys>();
    when(() => mocks.wallet.addressesFor(eth)).thenAnswer(
      (_) => loading.future,
    );
    final bloc = mocks.bloc()..add(const FiatOnrampStarted(signedIn: true));
    await pumpEventQueue();
    bloc.add(FiatOnrampAssetSelected(eth.id));
    await pumpEventQueue();
    expect(bloc.state.addressesStatus, FiatOnrampLoadStatus.loading);

    bloc.add(const FiatOnrampSignInChanged(signedIn: false));
    await pumpEventQueue();
    loading.complete(addressesOf(eth));
    await pumpEventQueue();

    expect(bloc.state.signedIn, isFalse);
    expect(bloc.state.addressesStatus, FiatOnrampLoadStatus.initial);
    expect(bloc.state.addresses, isNull);
    expect(bloc.state.address, isNull);
    await bloc.close();
  });

  test('an address the wallet does not hold is never selected', () async {
    final bloc = mocks.bloc()..add(const FiatOnrampStarted(signedIn: true));
    await pumpEventQueue();
    final own = bloc.state.address;
    expect(own, isNotNull);

    bloc.add(
      FiatOnrampAddressSelected(
        pubkeysOf(btc, ['not-this-wallet']).keys.single,
      ),
    );
    await pumpEventQueue();

    expect(bloc.state.address, own);
    await bloc.close();
  });

  // The book decides what becomes of the order: these books keep one list
  // for every wallet.
  group('the bloc drops the checkout and leaves its order to the book '
      'when', () {
    final ends = <String, FiatOnrampEvent>{
      'the buyer dismisses it': const FiatOnrampOrderDismissed(),
      'the wallet signs out': const FiatOnrampSignInChanged(signedIn: false),
      'another wallet signs in': const FiatOnrampSignInChanged(signedIn: true),
    };
    for (final MapEntry(key: label, value: end) in ends.entries) {
      test(label, () async {
        final opening = Completer<FiatCheckout>();
        final bloc = await submitting(opening);
        opening.complete(checkout);
        await pumpEventQueue();
        expect(bloc.state.checkout, checkout);
        expect(mocks.provider.feeds.single.hasListener, isTrue);

        bloc.add(end);
        await pumpEventQueue();

        expect(bloc.state.checkout, isNull);
        expect(mocks.provider.feeds.single.hasListener, isTrue);
        await bloc.close();
      });
    }
  });
}
