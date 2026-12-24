import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:test/test.dart';

import 'fake_web_socket.dart';

const _channel = 'partnerApiKey_8b2e1f04-4a3c-4d5e-9f60-718293a4b5c6';

Map<String, Object?> _established({int activityTimeout = 120}) => {
  'event': 'pusher:connection_established',
  'data': jsonEncode({
    'socket_id': '123.456',
    'activity_timeout': activityTimeout,
  }),
};

Map<String, Object?> _subscribed({String channel = _channel}) => {
  'event': 'pusher_internal:subscription_succeeded',
  'channel': channel,
  'data': '{}',
};

Map<String, Object?> _orderEvent(Object? data, {String channel = _channel}) => {
  'event': 'ORDER_PROCESSING',
  'channel': channel,
  'data': data,
};

Map<String, Object?> _pusherError(int code) => {
  'event': 'pusher:error',
  'data': {'code': code, 'message': 'Pusher error $code'},
};

FiatOrderUpdate _status(FiatOrderStatus status) =>
    FiatOrderStatusReported(status);

/// What a stream delivered.
class _Received<T> {
  _Received(Stream<T> stream) {
    _subscription = stream.listen(
      events.add,
      onError: errors.add,
      onDone: () => isDone = true,
    );
  }

  final List<T> events = [];
  final List<Object> errors = [];
  bool isDone = false;
  late final StreamSubscription<T> _subscription;

  /// Stops listening, without waiting for the stream to let go.
  void cancel() => unawaited(_subscription.cancel());
}

void main() {
  late FakeWebSocketConnector connector;

  TransakOrderChannel newChannel() =>
      TransakOrderChannel(connect: connector.connect);

  _Received<FiatOrderUpdate> listen() =>
      _Received<FiatOrderUpdate>(newChannel().follow(_channel));

  /// Follows the order and lets Pusher establish the connection.
  Future<(_Received<FiatOrderUpdate>, FakeWebSocket)> follow() async {
    final received = listen();
    await pumpEventQueue();
    final socket = connector.sockets.single..receive(_established());
    await pumpEventQueue();
    return (received, socket);
  }

  setUp(() => connector = FakeWebSocketConnector());

  // Ends the connections a test left open, which stops their timers.
  tearDown(() async {
    connector.shutDown();
    await pumpEventQueue();
  });

  group('connecting', () {
    test("connects to Transak's Pusher app", () async {
      listen();
      await pumpEventQueue();

      expect(connector.uris, [TransakOrderChannel.endpoint]);
      final endpoint = TransakOrderChannel.endpoint;
      expect(endpoint.scheme, 'wss');
      expect(endpoint.host, 'ws-ap2.pusher.com');
      expect(endpoint.pathSegments, ['app', '1d9ffac87de599c61283']);
      expect(endpoint.queryParameters['protocol'], '7');
    });

    test('subscribes once Pusher has established the connection', () async {
      final received = listen();
      await pumpEventQueue();
      final socket = connector.sockets.single;
      expect(socket.sent, isEmpty);

      socket.receive(_established());
      await pumpEventQueue();

      expect(socket.sent, [
        {
          'event': 'pusher:subscribe',
          'data': {'channel': _channel},
        },
      ]);
      expect(received.events, isEmpty);
    });

    test('reports the feed open once the subscription succeeds', () async {
      final (received, socket) = await follow();

      socket
        ..receive(_subscribed(channel: 'key_another-order'))
        ..receive(_subscribed());
      await pumpEventQueue();

      expect(received.events, [const FiatOrderFeedOpened()]);
    });

    test('answers pusher:ping with pusher:pong', () async {
      final (_, socket) = await follow();

      socket
        ..receive({'event': 'pusher:ping', 'data': '{}'})
        ..receive({'event': 'pusher:ping', 'data': <String, Object?>{}});
      await pumpEventQueue();

      final pong = {'event': 'pusher:pong', 'data': <String, Object?>{}};
      expect(socket.sent.skip(1), [pong, pong]);
    });
  });

  group('statuses', () {
    test('come from data sent as JSON text, as an object or nested under '
        'data, as the order statuses they name', () async {
      final (received, socket) = await follow();

      socket
        ..receive(_orderEvent(jsonEncode({'id': 'o1', 'status': 'PROCESSING'})))
        ..receive(_orderEvent({'status': 'AWAITING_PAYMENT_FROM_USER'}))
        ..receive(
          _orderEvent({
            'event': 'ORDER_COMPLETED',
            'data': {'status': 'COMPLETED'},
          }),
        )
        ..receive(
          _orderEvent(
            jsonEncode({
              'event': 'ORDER_FAILED',
              'data': {'status': 'FAILED'},
            }),
          ),
        );
      await pumpEventQueue();

      expect(received.events, [
        _status(FiatOrderStatus.inProgress),
        _status(FiatOrderStatus.pendingPayment),
        _status(FiatOrderStatus.success),
        _status(FiatOrderStatus.failed),
      ]);
      expect(received.errors, isEmpty);
    });

    test('ignore other channels', () async {
      final (received, socket) = await follow();

      socket
        ..receive(
          _orderEvent({'status': 'COMPLETED'}, channel: 'key_another-order'),
        )
        ..receive({
          'event': 'ORDER_COMPLETED',
          'data': {'status': 'COMPLETED'},
        });
      await pumpEventQueue();

      expect(received.events, isEmpty);
    });

    test('skip frames on the channel that carry no status', () async {
      final (received, socket) = await follow();

      socket
        ..receive(_orderEvent('{}'))
        ..receive(_orderEvent({'status': 3}))
        ..receive(_orderEvent('not json'))
        ..receiveRaw('not json either')
        ..receiveRaw([1, 2, 3])
        ..receive(_orderEvent({'status': 'PROCESSING'}));
      await pumpEventQueue();

      expect(received.events, [_status(FiatOrderStatus.inProgress)]);
      expect(received.errors, isEmpty);
      expect(received.isDone, isFalse);
    });
  });

  group('when the connection fails', () {
    for (final code in [4000, 4001, 4099]) {
      test('fails as refused on Pusher error $code, and closes', () async {
        final (received, socket) = await follow();

        socket.receive(_pusherError(code));
        await pumpEventQueue();

        expect(received.errors.single, isA<FiatOrderFeedRefused>());
        expect(received.isDone, isTrue);
        expect(socket.isClosed, isTrue);
      });
    }

    for (final code in [4000, 4099]) {
      test('fails as refused when Pusher closes the connection with code '
          '$code', () async {
        final (received, socket) = await follow();

        socket.end(code);
        await pumpEventQueue();

        expect(received.errors.single, isA<FiatOrderFeedRefused>());
        expect(received.isDone, isTrue);
      });
    }

    test('only ends when Pusher closes the connection with a code that '
        'reconnecting fixes', () async {
      final (received, socket) = await follow();

      socket.end(4200);
      await pumpEventQueue();

      expect(received.errors, isEmpty);
      expect(received.isDone, isTrue);
    });

    test('reads a Pusher error whose data is JSON text', () async {
      final (received, socket) = await follow();

      socket.receive({
        'event': 'pusher:error',
        'data': jsonEncode({'code': 4001, 'message': 'App disabled'}),
      });
      await pumpEventQueue();

      expect(received.errors.single, isA<FiatOrderFeedRefused>());
    });

    test('keeps reading after a Pusher error that reconnecting fixes, until '
        'Pusher closes the connection', () async {
      final (received, socket) = await follow();

      socket
        ..receive(_pusherError(4200))
        ..receive(_orderEvent({'status': 'PROCESSING'}));
      await pumpEventQueue();
      expect(received.events, [_status(FiatOrderStatus.inProgress)]);
      expect(received.isDone, isFalse);

      socket.end();
      await pumpEventQueue();

      expect(received.errors, isEmpty);
      expect(received.isDone, isTrue);
    });

    test('fails with the cause when the socket drops, and ends', () async {
      final (received, socket) = await follow();

      socket.drop();
      await pumpEventQueue();

      expect(received.errors.single, isNot(isA<FiatOrderFeedRefused>()));
      expect(received.isDone, isTrue);
      expect(socket.isClosed, isTrue);
    });

    test('fails when the connection is refused', () async {
      connector = FakeWebSocketConnector((_) => FakeWebSocket.refused());
      final received = listen();
      await pumpEventQueue();

      expect(received.errors, hasLength(1));
      expect(received.isDone, isTrue);
    });

    test(
      "never opens a second connection: reopening is the caller's",
      () async {
        final (_, socket) = await follow();

        socket.drop();
        await pumpEventQueue();

        expect(connector.sockets, hasLength(1));
      },
    );
  });

  group('a quiet connection', () {
    /// Follows the order in [async], with Pusher's activity timeout at
    /// [activityTimeout] seconds.
    (_Received<FiatOrderUpdate>, FakeWebSocket) followIn(
      FakeAsync async, {
      required int activityTimeout,
    }) {
      final received = listen();
      async.flushMicrotasks();
      final socket = connector.sockets.single
        ..receive(_established(activityTimeout: activityTimeout));
      async.flushMicrotasks();
      return (received, socket);
    }

    const ping = {'event': 'pusher:ping', 'data': <String, Object?>{}};

    test('is pinged after the activity timeout Pusher named', () {
      fakeAsync((async) {
        final (_, socket) = followIn(async, activityTimeout: 60);

        async.elapse(const Duration(seconds: 59));
        expect(socket.sent, hasLength(1));
        async.elapse(const Duration(seconds: 1));

        expect(socket.sent.last, ping);
      });
    });

    test('is not pinged while frames keep arriving', () {
      fakeAsync((async) {
        final (_, socket) = followIn(async, activityTimeout: 60);

        for (var i = 0; i < 3; i++) {
          async.elapse(const Duration(seconds: 50));
          socket.receive(_orderEvent('{}'));
          async.flushMicrotasks();
        }

        expect(socket.sent, hasLength(1));
      });
    });

    test('stays open when the ping is answered', () {
      fakeAsync((async) {
        final (received, socket) = followIn(async, activityTimeout: 60);

        async.elapse(const Duration(seconds: 60));
        socket.receive({'event': 'pusher:pong', 'data': '{}'});
        async.elapse(const Duration(seconds: 59));

        expect(received.errors, isEmpty);
        expect(received.isDone, isFalse);
      });
    });

    test('is dropped when the ping goes unanswered', () {
      fakeAsync((async) {
        final (received, socket) = followIn(async, activityTimeout: 60);

        async.elapse(const Duration(seconds: 60 + 29));
        expect(received.isDone, isFalse);
        async.elapse(const Duration(seconds: 1));

        expect(received.errors.single, isA<TimeoutException>());
        expect(received.isDone, isTrue);
        expect(socket.isClosed, isTrue);
      });
    });
  });

  group('closes the socket', () {
    test('when the listener cancels on a status', () async {
      final (received, socket) = await follow();

      socket.receive(_orderEvent({'status': 'PROCESSING'}));
      await pumpEventQueue();
      received.cancel();
      await pumpEventQueue();

      expect(socket.isClosed, isTrue);
    });

    test('when the listener cancels before Pusher answers', () async {
      final received = listen();
      await pumpEventQueue();

      received.cancel();
      await pumpEventQueue();

      expect(connector.sockets.single.isClosed, isTrue);
      expect(connector.sockets, hasLength(1));
    });
  });
}
