import 'dart:async';

import 'package:komodo_defi_types/komodo_defi_type_utils.dart';
import 'package:komodo_fiat_onramp/src/host/fiat_onramp_host.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_order.dart';
import 'package:logging/logging.dart';

/// Keeps the signed-in wallet's orders in a [FiatOrderStore].
///
/// A write replaces what the store holds, so the archive writes only to the
/// wallet whose orders it has read: writing before, or after a read that
/// failed, would lose the orders not read. A read waits for the writes
/// before it, and writes run one after another.
final class FiatOrderArchive {
  /// Creates an archive over a host's store.
  FiatOrderArchive(this._store);

  static final _log = Logger('FiatOrderArchive');

  final FiatOrderStore _store;
  String? _walletKey;
  var _reads = 0;
  Future<void> _writes = Future<void>.value();

  /// Reads the orders of the wallet [walletKey], newest first, and writes to
  /// that wallet from then on. Orders it can't read are left out.
  ///
  /// Until the read ends, nothing is written. If the store can't be read,
  /// or another read or [close] comes first, nothing is read and nothing
  /// more is written.
  Future<List<FiatOrder>> read(String walletKey) async {
    final read = ++_reads;
    _walletKey = null;
    await _writes;
    final List<JsonMap> stored;
    try {
      stored = await _store.read(walletKey);
    } on Object catch (error) {
      _log.warning(
        "The wallet's orders could not be read, so none are written",
        error,
      );
      return const [];
    }
    if (read != _reads) return const [];
    _walletKey = walletKey;
    final orders = [for (final json in stored) ?FiatOrder.fromJson(json)];
    if (orders.length != stored.length) {
      final unreadable = stored.length - orders.length;
      _log.warning('$unreadable kept order(s) could not be read');
    }
    return orders..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  /// Writes nothing more, until a wallet's orders are read again: no wallet
  /// is signed in.
  void close() {
    _reads++;
    _walletKey = null;
  }

  /// Keeps [orders] as the wallet's, once the writes before are done.
  /// Does nothing while no wallet's orders are read.
  void write(List<FiatOrder> orders) {
    final walletKey = _walletKey;
    if (walletKey == null) return;
    final json = [for (final order in orders) order.toJson()];
    // An async closure also turns an error the store throws before it
    // returns into one this catches, so later writes still run.
    _writes = _writes.then((_) async {
      try {
        await _store.write(walletKey, json);
      } on Object catch (error) {
        _log.warning("The wallet's orders could not be kept", error);
      }
    });
  }

  /// Completes once the writes so far are done. It never fails.
  Future<void> get settled => _writes;
}
