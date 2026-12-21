import 'package:equatable/equatable.dart';
import 'package:komodo_defi_types/komodo_defi_type_utils.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_checkout.dart';

/// Where an order stands, as its provider reports it.
enum FiatOrderStatus {
  /// The provider waits for the buyer to pay.
  pendingPayment,

  /// The payment is being processed or the crypto is on its way.
  inProgress,

  /// The provider has sent the crypto.
  success,

  /// The order ended without a purchase: it failed, expired, was cancelled
  /// or was refunded.
  failed;

  /// Whether the order has ended.
  bool get isFinal => this == success || this == failed;
}

/// How the app follows an order's changes.
enum FiatOrderTracking {
  /// Opening the provider's feed of a new order's changes.
  connecting,

  /// The feed is open, and every change since the order's last status has
  /// arrived.
  live,

  /// The feed dropped, or the app was not following the order, and it is
  /// being reopened. Changes the provider reports in the meantime may never
  /// arrive.
  interrupted,

  /// The feed is open again after it was interrupted. A change reported
  /// while it was closed may be lost, so the status may be out of date until
  /// the provider reports the next one.
  resumed,

  /// The app no longer follows the order: it ended, the provider refused
  /// its feed, or it went without news for too long.
  stopped,
}

/// An order the buyer opened at a provider, as the app keeps and follows
/// it.
///
/// [toJson] keeps what following the order needs after a restart. It leaves
/// out [tracking]: an open order read back is
/// [FiatOrderTracking.interrupted], since nothing followed it while it was
/// away. It leaves out [trackingRef] once the order has ended, since
/// nothing follows it any more.
final class FiatOrder extends Equatable {
  /// Creates the order [id] at [providerId], opened at [createdAt].
  FiatOrder({
    required this.id,
    required this.providerId,
    required this.providerName,
    required this.trackingRef,
    required DateTime createdAt,
    DateTime? updatedAt,
    this.status,
    this.dismissed = false,
    FiatOrderTracking tracking = FiatOrderTracking.connecting,
  }) : createdAt = createdAt.toUtc(),
       updatedAt = (updatedAt ?? createdAt).toUtc(),
       tracking = (status?.isFinal ?? false)
           ? FiatOrderTracking.stopped
           : tracking;

  /// The order whose checkout is [checkout], opened at [at].
  factory FiatOrder.opened(FiatCheckout checkout, DateTime at) => FiatOrder(
    id: checkout.orderId,
    providerId: checkout.providerId,
    providerName: checkout.providerName,
    trackingRef: checkout.trackingRef,
    createdAt: at,
  );

  /// The order [json] describes, as [toJson] wrote it, or null when [json]
  /// is not one.
  static FiatOrder? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final providerId = json['providerId'];
    final providerName = json['providerName'];
    final trackingRef = json['trackingRef'] ?? '';
    final createdAt = _time(json['createdAt']);
    final status = json['status'];
    final dismissed = json['dismissed'];
    if (id is! String ||
        providerId is! String ||
        providerName is! String ||
        trackingRef is! String ||
        createdAt == null ||
        (status != null && status is! String) ||
        (dismissed != null && dismissed is! bool)) {
      return null;
    }
    final statuses = FiatOrderStatus.values.asNameMap();
    if (status != null && !statuses.containsKey(status)) return null;
    final order = FiatOrder(
      id: id,
      providerId: providerId,
      providerName: providerName,
      trackingRef: trackingRef,
      createdAt: createdAt,
      updatedAt: _time(json['updatedAt']),
      status: statuses[status],
      dismissed: dismissed as bool? ?? false,
      tracking: FiatOrderTracking.interrupted,
    );
    // An open order is followed by its tracking reference.
    return order.isOpen && trackingRef.isEmpty ? null : order;
  }

  /// The id the order was created with, which its provider reports it by.
  final String id;

  /// The id of the provider that runs the order.
  final String providerId;

  /// The provider's name, for telling the buyer where the order is.
  final String providerName;

  /// The provider's reference for following the order: see
  /// [FiatCheckout.trackingRef]. Empty for an ended order read back, which
  /// nothing follows.
  final String trackingRef;

  /// When the buyer opened the order.
  final DateTime createdAt;

  /// When the provider last reported on the order, or [createdAt] if it has
  /// not.
  final DateTime updatedAt;

  /// The order's latest status, or null until the provider reports one.
  final FiatOrderStatus? status;

  /// Whether the buyer has moved on from the order. It is still followed
  /// until it ends, but no longer shown.
  final bool dismissed;

  /// How the order is followed now. Nothing follows an order that has
  /// ended: it is [FiatOrderTracking.stopped].
  final FiatOrderTracking tracking;

  /// Whether the order may still change: it has not ended.
  bool get isOpen => !(status?.isFinal ?? false);

  /// This order as its provider reported it at [at]: at [status], and
  /// [FiatOrderTracking.live], since the report arrived. An order that has
  /// ended stays as it is: no later report undoes that.
  FiatOrder reported(FiatOrderStatus status, DateTime at) => isOpen
      ? _copy(status: status, updatedAt: at, tracking: FiatOrderTracking.live)
      : this;

  /// This order, followed as [tracking] says. A feed that opens again after
  /// an interruption leaves the order [FiatOrderTracking.resumed] until the
  /// provider reports its next status.
  FiatOrder followed(FiatOrderTracking tracking) {
    final next = tracking == FiatOrderTracking.live && _mayHaveMissedNews
        ? FiatOrderTracking.resumed
        : tracking;
    return next == this.tracking ? this : _copy(tracking: next);
  }

  /// Whether the provider may have reported a change the app did not hear:
  /// the feed dropped, or nothing followed the order, since its last status.
  bool get _mayHaveMissedNews =>
      tracking == FiatOrderTracking.interrupted ||
      tracking == FiatOrderTracking.resumed;

  /// This order, once the buyer has moved on from it.
  FiatOrder dismiss() => dismissed ? this : _copy(dismissed: true);

  /// The order as JSON, which [fromJson] reads back.
  JsonMap toJson() => {
    'id': id,
    'providerId': providerId,
    'providerName': providerName,
    if (isOpen) 'trackingRef': trackingRef,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'status': status?.name,
    'dismissed': dismissed,
  };

  FiatOrder _copy({
    FiatOrderStatus? status,
    DateTime? updatedAt,
    bool? dismissed,
    FiatOrderTracking? tracking,
  }) => FiatOrder(
    id: id,
    providerId: providerId,
    providerName: providerName,
    trackingRef: trackingRef,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    status: status ?? this.status,
    dismissed: dismissed ?? this.dismissed,
    tracking: tracking ?? this.tracking,
  );

  static DateTime? _time(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;

  @override
  List<Object?> get props => [
    id,
    providerId,
    providerName,
    trackingRef,
    createdAt,
    updatedAt,
    status,
    dismissed,
    tracking,
  ];

  // The id and the tracking reference let anyone read the order's details
  // from the provider, so neither goes into logs whole.
  @override
  String toString() =>
      'FiatOrder($providerId ${id.length > 8 ? id.substring(0, 8) : id}, '
      '${status?.name ?? 'opened'}, ${tracking.name})';
}
