import 'dart:async';
import 'dart:convert';

import 'package:komodo_defi_types/komodo_defi_type_utils.dart';
import 'package:logging/logging.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Opens a WebSocket. Tests pass a fake.
typedef WebSocketConnector = WebSocketChannel Function(Uri uri);

/// Follows a Transak order on Transak's public Pusher channel, which needs no
/// secret: https://docs.transak.com/docs/websocket
class TransakOrderChannel {
  /// Creates a channel reader that opens sockets with [connect].
  TransakOrderChannel({
    WebSocketConnector? connect,
    this.maxReconnects = 5,
    this.reconnectDelay = const Duration(seconds: 2),
  }) : _connect = connect ?? WebSocketChannel.connect;

  /// Transak's Pusher app, in Pusher's `ap2` cluster.
  static final Uri endpoint = Uri.parse(
    'wss://ws-ap2.pusher.com/app/1d9ffac87de599c61283'
    '?protocol=7&client=dart&version=1.0&flash=false',
  );

  final WebSocketConnector _connect;

  /// How many times in a row the channel reconnects before it gives up.
  final int maxReconnects;

  /// The wait before the first reconnection, which grows by itself after
  /// each further failure.
  final Duration reconnectDelay;

  /// The order statuses Transak publishes on [channel],
  /// `<apiKey>_<partnerOrderId>`.
  ///
  /// A dropped connection is reopened, up to [maxReconnects] times in a row.
  /// After that, or after an error Pusher says reconnecting won't fix, the
  /// stream ends without an error, because a lost channel says nothing about
  /// the payment. Cancelling the subscription closes the socket at once.
  Stream<String> statuses(String channel) =>
      _ChannelReader(this, channel).stream;
}

/// Reads one channel for one listener, as [TransakOrderChannel.statuses]
/// describes.
class _ChannelReader {
  _ChannelReader(this._owner, this._channel);

  static final _log = Logger('TransakOrderChannel');

  final TransakOrderChannel _owner;
  final String _channel;

  late final _controller = StreamController<String>(
    onListen: () => unawaited(_follow()),
    onCancel: () {
      _cancelled = true;
      // Closing the socket ends the wait for its next frame.
      unawaited(_socket?.sink.close());
    },
  );

  WebSocketChannel? _socket;
  var _cancelled = false;
  var _gaveUp = false;
  var _failures = 0;

  /// The statuses read from the channel.
  Stream<String> get stream => _controller.stream;

  bool get _done => _cancelled || _gaveUp;

  Future<void> _follow() async {
    while (!_done) {
      await _readConnection();
      if (_done || ++_failures > _owner.maxReconnects) break;
      await Future<void>.delayed(_owner.reconnectDelay * _failures);
    }
    unawaited(_controller.close());
  }

  /// Reads one connection until it drops or is no longer needed.
  Future<void> _readConnection() async {
    final socket = _socket = _owner._connect(TransakOrderChannel.endpoint);
    try {
      await socket.ready;
      await for (final frame in socket.stream) {
        _handle(socket, _map(frame));
        if (_done) break;
      }
    } on Exception catch (error) {
      if (!_cancelled) {
        _log.warning('Transak order channel dropped: ${error.runtimeType}');
      }
    } finally {
      unawaited(socket.sink.close());
    }
  }

  void _handle(WebSocketChannel socket, JsonMap? message) {
    switch (message?['event']) {
      case 'pusher:connection_established':
        _send(socket, 'pusher:subscribe', {'channel': _channel});
      case 'pusher_internal:subscription_succeeded':
        _failures = 0;
      case 'pusher:ping':
        _send(socket, 'pusher:pong', const {});
      case 'pusher:error':
        // Pusher's 4000-4099 errors say that reconnecting won't help.
        final code = _map(message?['data'])?['code'];
        _gaveUp = code is int && code >= 4000 && code < 4100;
      case _ when message?['channel'] == _channel:
        final status = _statusIn(message?['data']);
        if (status != null && !_cancelled) _controller.add(status);
    }
  }

  static void _send(WebSocketChannel socket, String event, JsonMap data) =>
      socket.sink.add(jsonEncode({'event': event, 'data': data}));

  /// Transak's event data is the order, or `{event, data: order}`.
  static String? _statusIn(Object? data) {
    final payload = _map(data);
    final status = payload?['status'] ?? _map(payload?['data'])?['status'];
    return status is String ? status : null;
  }

  /// [value] as a JSON object. Pusher sends most event data as a string of
  /// JSON.
  static JsonMap? _map(Object? value) {
    if (value is JsonMap) return value;
    if (value is! String) return null;
    try {
      final decoded = jsonDecode(value);
      return decoded is JsonMap ? decoded : null;
    } on FormatException {
      return null;
    }
  }
}
