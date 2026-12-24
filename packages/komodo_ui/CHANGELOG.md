## Unreleased

 - **FEAT**(fiat-onramp): `FiatOnrampView`, a Buy form over
   `komodo_fiat_onramp`'s `FiatOnrampBloc`: amount, currency, asset and
   address pickers, ranked offers and the order's progress. A host supplies
   its texts (`FiatOnrampStrings`), currency icons and an optional wrapper
   around the buy button. Checkout opens in a new tab on the web, an in-app
   browser on iOS and Android, and the default browser on desktop.

## 0.3.4 (2026-10-28)

 - **CHORE**(deps): align SDK 0.9.0 workspace dependency constraints.

## 0.3.3 (unreleased)

 - **CHORE**(deps): require `komodo_defi_types` `^0.6.0` for SDK 0.8.0;
   retain this package version from the earlier preparation milestone.

 - **FEAT**(withdraw): render GasFree fees - provider, transfer fee and optional
   account-activation fee - in `FeeInfoDisplay`.
 - **FEAT**(withdraw): parameterise the withdrawal amount field's labels so host
   applications can localise them, and rework its max/send-maximum controls to
   stay usable at large text scales.
 - **FIX**(addresses): correct address selection and formatting in the address
   select input and recipient/source fields.
 - **CHORE**(analysis): drop two null assertions the analyzer proves are
   no-ops, which `dart pub publish` reports as warnings.

## 0.3.2

 - **FIX**(asset-icons): avoid duplicate icon precache requests (#345).
 - **FIX**(asset-icons): show the correct TRC20 chain badge (#344).
 - **FEAT**(fees): display richer fee information from SDK balance recovery flows (#341).

## 0.3.1

 - **FIX**(ui): detect asset icon precache failures (#326).
 - **FIX**(zhltc): zhltc activation fixes (#227).
 - **FIX**(custom-token-import): refresh asset list on import and use lowercase for custom token import (#220).
 - **FEAT**(coins): Add TRON and TRC20 support (#316).
 - **FEAT**(sdk): typed error handling, trading streams, and activation refactoring (#312).

## 0.3.0+3

 - Update a dependency to the latest release.

## 0.3.0+2

 - Update a dependency to the latest release.

## 0.3.0+1

> Note: This release has breaking changes.

 - **REFACTOR**: improve code quality and documentation.
 - **PERF**: migrate packages to Dart workspace.
 - **PERF**: migrate packages to Dart workspace".
 - **FIX**(ui): make Divided button min width.
 - **FIX**: Fix breaking dependency upgrades.
 - **FIX**(fee-info): update tendermint, erc20, and qrc20 `fee_details` response format (#60).
 - **FIX**: unify+upgrade Dart/Flutter versions.
 - **FIX**(ui): convert error display to stateful widget to toggle detailed error message (#46).
 - **FIX**(withdraw): update amount when isMaxAmount and show dropdown icon (#44).
 - **FEAT**(ui): Address and fee UI enhancements + formatting.
 - **FEAT**(ui): allow customizing SourceAddressField header (#135).
 - **FEAT**: offline private key export (#160).
 - **FEAT**(ui): add helper constructors for AssetLogo from legacy ticker and AssetId (#109).
 - **FEAT**(ui): adjust error display layout for narrow screens (#114).
 - **FEAT**(KDF): Make provision for HD mode signing.
 - **FEAT**(source-address-field): add show balance toggle (#43).
 - **FEAT**: enhance balance and market data management in SDK.
 - **FEAT**(ui): add AssetLogo widget (#78).
 - **FEAT**(transactions): add activations and withdrawal priority features.
 - **FEAT**(ui): update asset components and SDK integrations.
 - **FEAT**(ui): enhance withdrawal form components with better validation and feedback.
 - **FEAT**(ui): add hero support for coin icons (#159).
 - **FEAT**(signing): Implement message signing + format.
 - **FEAT**(dev): Install `melos`.
 - **FEAT**(sdk): Balance manager WIP.
 - **FEAT**(hd): HD withdrawal supporting widgets and (WIP) multi-instance example.
 - **FEAT**: custom token import (#22).
 - **FEAT**(ui): Migrate withdrawal-related widgets from KW.
 - **FEAT**(sdk): Implement remaining SDK withdrawal functionality.
 - **FEAT**(UI): Migrate QR code scanner from KW.
 - **FEAT**(ui): redesign core input components with improved UX.
 - **DOCS**(ui): Document UI package structure.
 - **BREAKING** **FEAT**: add Flutter Web WASM support with OPFS interop extensions (#176).
 - **BREAKING** **FEAT**(sdk): Multi-SDK instance support.

## 0.3.0+0

- docs: README with highlights, usage, and relation to SDK adapters
