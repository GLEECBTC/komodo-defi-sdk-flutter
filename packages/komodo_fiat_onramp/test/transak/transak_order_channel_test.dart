import 'dart:async';
import 'dart:convert';

import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:test/test.dart';

import 'fake_web_socket.dart';

const _channel = 'partnerApiKey_8b2e1f04-4a3c-4d5e-9f60-718293a4b5c6';

Map<String, Object?> _established() => {
  'event': 'pusher:connection_established',
  'data': jsonEncode({'socket_id': '123.456', 'activity_timeout': 120}),
};

Map<String, Object?> _subscribed() => {
  'event': 'pusher_internal:subscription_succeeded',
  'channel': _channel,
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

  TransakOrderChannel newChannel({int maxReconnects = 5}) =>
      TransakOrderChannel(
        connect: connector.connect,
        maxReconnects: maxReconnects,
        reconnectDelay: Duration.zero,
      );

  /// Listens to [channel] and lets Pusher establish the first connection.
  Future<(_Received<String>, FakeWebSocket)> listenTo(
    TransakOrderChannel channel,
  ) async {
    final received = _Received(channel.statuses(_channel));
    await pumpEventQueue();
    final socket = connector.sockets.last..receive(_established());
    await pumpEventQueue();
    return (received, socket);
  }

  setUp(() {
    connector = FakeWebSocketConnector();
  });

  // A reader that is still running gives up once its sockets end and new
  // ones are refused.
  tearDown(() async {
    connector.shutDown();
    await pumpEventQueue();
  });

  group('connecting', () {
    test("connects to Transak's Pusher app", () async {
      _Received(newChannel().statuses(_channel));
      await pumpEventQueue();

      expect(connector.uris, [TransakOrderChannel.endpoint]);
      final endpoint = TransakOrderChannel.endpoint;
      expect(endpoint.scheme, 'wss');
      expect(endpoint.host, 'ws-ap2.pusher.com');
      expect(endpoint.pathSegments, ['app', '1d9ffac87de599c61283']);
      expect(endpoint.queryParameters['protocol'], '7');
    });

    test('subscribes once Pusher has established the connection', () async {
      final received = _Received(newChannel().statuses(_channel));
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

    test('answers pusher:ping with pusher:pong', () async {
      final (_, socket) = await listenTo(newChannel());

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
        'data', () async {
      final (received, socket) = await listenTo(newChannel());

      socket
        ..receive(_orderEvent(jsonEncode({'id': 'o1', 'status': 'PROCESSING'})))
        ..receive(_orderEvent({'status': 'PENDING_DELIVERY_FROM_TRANSAK'}))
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
        'PROCESSING',
        'PENDING_DELIVERY_FROM_TRANSAK',
        'COMPLETED',
        'FAILED',
      ]);
      expect(received.errors, isEmpty);
    });

    test('ignore other channels', () async {
      final (received, socket) = await listenTo(newChannel());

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
      final (received, socket) = await listenTo(newChannel());

      socket
        ..receive(_subscribed())
        ..receive(_orderEvent('{}'))
        ..receive(_orderEvent({'status': 3}))
        ..receive(_orderEvent('not json'))
        ..receiveRaw('not json either')
        ..receiveRaw([1, 2, 3])
        ..receive(_orderEvent({'status': 'PROCESSING'}));
      await pumpEventQueue();

      expect(received.events, ['PROCESSING']);
      expect(received.errors, isEmpty);
      expect(received.isDone, isFalse);
    });
  });

  group('when the connection fails', () {
    for (final code in [4000, 4001, 4099]) {
      test('stops for good on Pusher error $code', () async {
        final (received, socket) = await listenTo(newChannel());

        socket.receive(_pusherError(code));
        await pumpEventQueue();

        expect(received.isDone, isTrue);
        expect(received.errors, isEmpty);
        expect(connector.sockets, hasLength(1));
        expect(socket.isClosed, isTrue);
      });
    }

    test('reads a Pusher error whose data is JSON text', () async {
      final (received, socket) = await listenTo(newChannel());

      socket.receive({
        'event': 'pusher:error',
        'data': jsonEncode({'code': 4003, 'message': 'App disabled'}),
      });
      await pumpEventQueue();

      expect(received.isDone, isTrue);
      expect(connector.sockets, hasLength(1));
    });

    test('keeps reading after a Pusher error that a reconnection fixes, and '
        'reconnects once Pusher closes the connection', () async {
      final (received, first) = await listenTo(newChannel());

      first
        ..receive(_pusherError(4200))
        ..receive(_orderEvent({'status': 'PROCESSING'}));
      await pumpEventQueue();
      expect(received.events, ['PROCESSING']);
      expect(connector.sockets, hasLength(1));

      first.end();
      await pumpEventQueue();

      expect(connector.sockets, hasLength(2));
      expect(first.isClosed, isTrue);
      expect(received.isDone, isFalse);
    });

    test('reconnects and subscribes again after the socket drops', () async {
      final (received, first) = await listenTo(newChannel());

      first.drop();
      await pumpEventQueue();
      expect(first.isClosed, isTrue);
      expect(connector.uris, [
        TransakOrderChannel.endpoint,
        TransakOrderChannel.endpoint,
      ]);

      final second = connector.sockets.last
        ..receive(_established())
        ..receive(_orderEvent({'status': 'COMPLETED'}));
      await pumpEventQueue();

      expect(second.sent, [
        {
          'event': 'pusher:subscribe',
          'data': {'channel': _channel},
        },
      ]);
      expect(received.events, ['COMPLETED']);
      expect(received.errors, isEmpty);
    });

    test('reconnects after a refused connection', () async {
      connector = FakeWebSocketConnector(
        (index) => index == 0 ? FakeWebSocket.refused() : FakeWebSocket(),
      );
      final received = _Received(newChannel().statuses(_channel));
      await pumpEventQueue();

      expect(connector.sockets, hasLength(2));
      connector.sockets.last
        ..receive(_established())
        ..receive(_orderEvent({'status': 'PROCESSING'}));
      await pumpEventQueue();

      expect(received.events, ['PROCESSING']);
      expect(received.errors, isEmpty);
    });

    test(
      'ends without an error after maxReconnects failures in a row',
      () async {
        connector = FakeWebSocketConnector((_) => FakeWebSocket.refused());
        final received = _Received(
          newChannel(maxReconnects: 3).statuses(_channel),
        );
        await pumpEventQueue();

        expect(received.isDone, isTrue);
        expect(received.errors, isEmpty);
        // The first connection and three reconnections.
        expect(connector.sockets, hasLength(4));
      },
    );

    test('reconnects five times by default', () async {
      connector = FakeWebSocketConnector((_) => FakeWebSocket.refused());
      final received = _Received(
        TransakOrderChannel(
          connect: connector.connect,
          reconnectDelay: Duration.zero,
        ).statuses(_channel),
      );
      await pumpEventQueue();

      expect(received.isDone, isTrue);
      expect(connector.sockets, hasLength(6));
    });

    test('counts a closed connection as a failure', () async {
      final (received, first) = await listenTo(newChannel(maxReconnects: 1));

      first.end();
      await pumpEventQueue();
      expect(connector.sockets, hasLength(2));
      connector.sockets.last.end();
      await pumpEventQueue();

      expect(received.isDone, isTrue);
      expect(connector.sockets, hasLength(2));
    });

    test('starts counting failures again after a subscription '
        'succeeds', () async {
      connector = FakeWebSocketConnector(
        (index) => index == 1 ? FakeWebSocket() : FakeWebSocket.refused(),
      );
      final received = _Received(
        newChannel(maxReconnects: 1).statuses(_channel),
      );
      await pumpEventQueue();
      // The first connection was refused; the second is open.
      expect(connector.sockets, hasLength(2));

      connector.sockets[1]
        ..receive(_established())
        ..receive(_subscribed());
      await pumpEventQueue();
      connector.sockets[1].end();
      await pumpEventQueue();

      // Without the reset, the second failure in a row would have ended it
      // here. With it, the channel reconnects once more.
      expect(connector.sockets, hasLength(3));
      expect(received.isDone, isTrue);
      expect(received.errors, isEmpty);
    });
  });

  group('closes', () {
    test('every socket it gave up on', () async {
      connector = FakeWebSocketConnector((_) => FakeWebSocket.refused());
      _Received(newChannel(maxReconnects: 2).statuses(_channel));
      await pumpEventQueue();

      expect(connector.sockets, hasLength(3));
      expect(connector.sockets.every((socket) => socket.isClosed), isTrue);
    });

    test('the socket when the listener cancels on a status', () async {
      final channel = newChannel();
      late final StreamSubscription<String> subscription;
      subscription = channel.statuses(_channel).listen((_) {
        unawaited(subscription.cancel());
      });
      await pumpEventQueue();
      final socket = connector.sockets.single
        ..receive(_established())
        ..receive(_orderEvent({'status': 'COMPLETED'}));
      await pumpEventQueue();

      expect(socket.isClosed, isTrue);
      expect(connector.sockets, hasLength(1));
    });

    test('the socket when the listener cancels while it waits for the next '
        'status', () async {
      final (received, socket) = await listenTo(newChannel());
      socket.receive(_orderEvent({'status': 'PROCESSING'}));
      await pumpEventQueue();

      received.cancel();
      await pumpEventQueue();

      expect(socket.isClosed, isTrue);
    });

    test('for good: nothing reconnects after the listener cancels', () async {
      final (received, socket) = await listenTo(newChannel());

      received.cancel();
      await pumpEventQueue();
      // Pusher closes the connection after the listener has gone.
      socket.end();
      await pumpEventQueue();

      expect(connector.sockets, hasLength(1));
    });
  });
}
