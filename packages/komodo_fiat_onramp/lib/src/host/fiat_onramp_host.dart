import 'package:komodo_defi_types/komodo_defi_type_utils.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';

/// What the on-ramp needs from the wallet that hosts it.
abstract interface class FiatOnrampWallet {
  /// The assets the buyer may choose from: those the wallet supports, less
  /// any the host hides. The providers narrow them to what they sell, and
  /// the buyer sees them in this order.
  Future<List<Asset>> assets();

  /// The buyer's receive addresses for [asset], activating it first when the
  /// wallet needs to. Called only while a wallet is signed in.
  Future<AssetPubkeys> addressesFor(Asset asset);
}

/// Keeps the buyer's fiat currency between visits.
abstract interface class FiatPreferenceStore {
  /// The ISO 4217 code of the currency the buyer last chose, or null.
  Future<String?> fiatCode();

  /// Remembers [code] as the buyer's currency.
  Future<void> saveFiatCode(String code);
}

/// Keeps each wallet's orders between runs, so that the app follows them
/// again after a restart.
///
/// The orders arrive as JSON, which the store keeps as it is: reading them
/// back is the on-ramp's work. The on-ramp logs the errors the store
/// throws, so keep the orders out of their messages: an order's references
/// let anyone follow it.
abstract interface class FiatOrderStore {
  /// The orders last written for the wallet [walletKey], or none.
  Future<List<JsonMap>> read(String walletKey);

  /// Keeps [orders] for the wallet [walletKey], in place of those written
  /// before.
  Future<void> write(String walletKey, List<JsonMap> orders);
}

/// A [FiatOrderStore] that keeps orders until the app exits. The default
/// for a host that keeps nothing between runs.
final class InMemoryFiatOrderStore implements FiatOrderStore {
  final _orders = <String, List<JsonMap>>{};

  @override
  Future<List<JsonMap>> read(String walletKey) async =>
      List.of(_orders[walletKey] ?? const <JsonMap>[]);

  @override
  Future<void> write(String walletKey, List<JsonMap> orders) async =>
      _orders[walletKey] = List.of(orders);
}
