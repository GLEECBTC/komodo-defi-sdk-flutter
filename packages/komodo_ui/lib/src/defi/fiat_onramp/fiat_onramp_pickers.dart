import 'package:flutter/material.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:komodo_ui/src/defi/asset/asset_logo.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_format.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_strings.dart';

/// Builds a fiat currency's icon, such as its flag, or returns null for the
/// default.
typedef FiatIconBuilder = Widget? Function(BuildContext context, String code);

/// Lets the buyer choose one of [assets], and returns it, or null when they
/// close the sheet.
Future<Asset?> showFiatAssetPicker({
  required BuildContext context,
  required List<Asset> assets,
  AssetId? selected,
  FiatOnrampStrings strings = const FiatOnrampStrings(),
}) => _showPicker<Asset>(
  context: context,
  title: strings.chooseAsset,
  searchHint: strings.search,
  items: assets,
  matches: (asset, query) =>
      _contains(asset.id.id, query) ||
      _contains(asset.id.name, query) ||
      _contains(fiatAssetTitle(asset, strings), query),
  itemBuilder: (context, asset, onTap) => ListTile(
    onTap: onTap,
    leading: AssetLogo(asset, size: 36),
    title: Text(fiatAssetTitle(asset, strings)),
    subtitle: Text(asset.id.id),
    selected: asset.id == selected,
  ),
);

/// Lets the buyer choose one of [currencies], and returns it, or null when
/// they close the sheet.
Future<FiatCurrency?> showFiatCurrencyPicker({
  required BuildContext context,
  required List<FiatCurrency> currencies,
  FiatCurrency? selected,
  FiatIconBuilder? iconBuilder,
  FiatOnrampStrings strings = const FiatOnrampStrings(),
}) => _showPicker<FiatCurrency>(
  context: context,
  title: strings.chooseCurrency,
  searchHint: strings.search,
  items: currencies,
  matches: (fiat, query) =>
      _contains(fiat.code, query) || _contains(fiat.name, query),
  itemBuilder: (context, fiat, onTap) => ListTile(
    onTap: onTap,
    leading:
        iconBuilder?.call(context, fiat.code) ??
        CircleAvatar(child: Text(fiatSymbol(fiat.code))),
    title: Text(fiat.code),
    subtitle: Text(fiat.name),
    selected: fiat == selected,
  ),
);

typedef _ItemBuilder<T> = Widget Function(
  BuildContext context,
  T item,
  VoidCallback onTap,
);

bool _contains(String text, String query) =>
    text.toLowerCase().contains(query.toLowerCase());

Future<T?> _showPicker<T>({
  required BuildContext context,
  required String title,
  required String searchHint,
  required List<T> items,
  required bool Function(T item, String query) matches,
  required _ItemBuilder<T> itemBuilder,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  constraints: const BoxConstraints(maxWidth: 560),
  builder: (context) => _PickerSheet<T>(
    title: title,
    searchHint: searchHint,
    items: items,
    matches: matches,
    itemBuilder: itemBuilder,
  ),
);

class _PickerSheet<T> extends StatefulWidget {
  const _PickerSheet({
    required this.title,
    required this.searchHint,
    required this.items,
    required this.matches,
    required this.itemBuilder,
  });

  final String title;
  final String searchHint;
  final List<T> items;
  final bool Function(T item, String query) matches;
  final _ItemBuilder<T> itemBuilder;

  @override
  State<_PickerSheet<T>> createState() => _PickerSheetState<T>();
}

class _PickerSheetState<T> extends State<_PickerSheet<T>> {
  var _query = '';

  @override
  Widget build(BuildContext context) {
    final query = _query.trim();
    final shown = query.isEmpty
        ? widget.items
        : [
            for (final item in widget.items)
              if (widget.matches(item, query)) item,
          ];
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text(
              widget.title,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              autofocus: widget.items.length > 8,
              onChanged: (text) => setState(() => _query = text),
              decoration: InputDecoration(
                hintText: widget.searchHint,
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(16)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              itemCount: shown.length,
              itemBuilder: (context, index) {
                final item = shown[index];
                return widget.itemBuilder(
                  context,
                  item,
                  () => Navigator.of(context).pop(item),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
