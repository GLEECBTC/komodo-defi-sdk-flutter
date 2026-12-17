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
