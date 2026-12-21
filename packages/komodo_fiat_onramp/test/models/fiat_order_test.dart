import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:test/test.dart';

final _openedAt = DateTime.utc(2026, 12, 21, 15);
final DateTime _later = _openedAt.add(const Duration(minutes: 5));

final _checkout = FiatCheckout(
  providerId: 'transak',
  providerName: 'Transak',
  orderId: '8b2e1f04-4a3c-4d5e-9f60-718293a4b5c6',
  url: Uri.parse('https://global.transak.com?apiKey=key&sessionId=session'),
  trackingRef: 'key_8b2e1f04-4a3c-4d5e-9f60-718293a4b5c6',
);

void main() {
  final opened = FiatOrder.opened(_checkout, _openedAt);

  group('an order opened at a checkout', () {
    test('is known by its id and followed by its tracking reference', () {
      expect(opened.id, _checkout.orderId);
      expect(opened.providerId, 'transak');
      expect(opened.providerName, 'Transak');
      expect(opened.trackingRef, _checkout.trackingRef);
      expect(opened.createdAt, _openedAt);
      expect(opened.updatedAt, _openedAt);
    });

    test('has no status yet, is open, shown and connecting', () {
      expect(opened.status, isNull);
      expect(opened.isOpen, isTrue);
      expect(opened.dismissed, isFalse);
      expect(opened.tracking, FiatOrderTracking.connecting);
    });
  });

  group('a report', () {
    test('moves an open order to the status reported, at the time of the '
        'report', () {
      final reported = opened.reported(FiatOrderStatus.inProgress, _later);

      expect(reported.status, FiatOrderStatus.inProgress);
      expect(reported.updatedAt, _later);
      expect(reported.createdAt, _openedAt);
    });

    test('shows the order live: its status is the latest', () {
      final resumed = opened
          .followed(FiatOrderTracking.interrupted)
          .followed(FiatOrderTracking.live);

      expect(
        resumed.reported(FiatOrderStatus.inProgress, _later).tracking,
        FiatOrderTracking.live,
      );
    });

    test('may move an open order back, as the provider says', () {
      final reported = opened
          .reported(FiatOrderStatus.inProgress, _later)
          .reported(FiatOrderStatus.pendingPayment, _later);

      expect(reported.status, FiatOrderStatus.pendingPayment);
    });

    for (final end in [FiatOrderStatus.success, FiatOrderStatus.failed]) {
      test('that the order ended ${end.name} stops following it, and no '
          'later report changes it', () {
        final ended = opened
            .followed(FiatOrderTracking.live)
            .reported(end, _openedAt);

        expect(ended.isOpen, isFalse);
        expect(ended.tracking, FiatOrderTracking.stopped);
        expect(ended.followed(FiatOrderTracking.live), ended);
        expect(
          ended.reported(FiatOrderStatus.inProgress, _later),
          same(ended),
        );
      });
    }
  });

  group('a feed that opens again after it dropped', () {
    final interrupted = opened
        .reported(FiatOrderStatus.pendingPayment, _later)
        .followed(FiatOrderTracking.interrupted);

    test('leaves the order resumed: a status may have been missed', () {
      final resumed = interrupted.followed(FiatOrderTracking.live);

      expect(resumed.tracking, FiatOrderTracking.resumed);
      expect(resumed.followed(FiatOrderTracking.live), same(resumed));
      expect(
        resumed
            .followed(FiatOrderTracking.interrupted)
            .followed(FiatOrderTracking.live)
            .tracking,
        FiatOrderTracking.resumed,
      );
    });

    test('is live from the start for an order nothing has interrupted', () {
      expect(
        opened.followed(FiatOrderTracking.live).tracking,
        FiatOrderTracking.live,
      );
    });
  });

  test('a dismissed order is still open and followed', () {
    final dismissed = opened.dismiss();

    expect(dismissed.dismissed, isTrue);
    expect(dismissed.isOpen, isTrue);
    expect(dismissed.dismiss(), same(dismissed));
  });

  group('as JSON', () {
    test('reads back what it wrote, as interrupted: nothing followed the '
        'order meanwhile', () {
      final order = opened
          .reported(FiatOrderStatus.pendingPayment, _later)
          .dismiss();

      final read = FiatOrder.fromJson(order.toJson());

      expect(read, order.followed(FiatOrderTracking.interrupted));
    });

    test('reads an order with no status', () {
      expect(
        FiatOrder.fromJson(opened.toJson()),
        opened.followed(FiatOrderTracking.interrupted),
      );
    });

    test('keeps no tracking reference for an order that ended, and reads it '
        'as no longer followed', () {
      final ended = opened.reported(FiatOrderStatus.success, _later);

      final json = ended.toJson();
      final read = FiatOrder.fromJson(json);

      expect(json.containsKey('trackingRef'), isFalse);
      expect(read?.status, FiatOrderStatus.success);
      expect(read?.trackingRef, isEmpty);
      expect(read?.tracking, FiatOrderTracking.stopped);
    });

    final unreadable = <String, Object?>{
      'something not a map': 'order',
      'a map without an id': {...opened.toJson()}..remove('id'),
      'an open order without a tracking reference': {
        ...opened.toJson(),
      }..remove('trackingRef'),
      'an open order with an empty tracking reference': {
        ...opened.toJson(),
        'trackingRef': '',
      },
      'a map with a time that is not one': {
        ...opened.toJson(),
        'createdAt': 'yesterday',
      },
      'a map with a status it does not know': {
        ...opened.toJson(),
        'status': 'teleported',
      },
      'a map with dismissed not a bool': {...opened.toJson(), 'dismissed': 1},
    };
    for (final MapEntry(key: label, value: json) in unreadable.entries) {
      test('reads $label as nothing', () {
        expect(FiatOrder.fromJson(json), isNull);
      });
    }
  });

  test('names the order in logs by part of its id, never its tracking '
      'reference', () {
    final text = '$opened';

    expect(text, contains('8b2e1f04'));
    expect(text, isNot(contains(_checkout.orderId)));
    expect(text, isNot(contains('key_')));
  });
}
