import 'dart:async';
import 'dart:convert';

import 'package:komodo_defi_types/komodo_defi_type_utils.dart';
import 'package:komodo_fiat_onramp/src/provider/fiat_order_feed.dart';
import 'package:komodo_fiat_onramp/src/transak/transak_order_status.dart';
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
    this.pongTimeout = const Duration(seconds: 30),
  }) : _connect = connect ?? WebSocketChannel.connect;

  /// Transak's Pusher app, in Pusher's `ap2` cluster.
  static final Uri endpoint = Uri.parse(
    'wss://ws-ap2.pusher.com/app/1d9ffac87de599c61283'
    '?protocol=7&client=dart&version=1.0&flash=false',
  );

  /// How long a ping on a quiet connection may go unanswered before the
  /// connection counts as dropped.
  final Duration pongTimeout;

  final WebSocketConnector _connect;

  /// The order's feed on [channel], `<apiKey>_<partnerOrderId>`, over one
  /// connection.
  ///
  /// It reports [FiatOrderFeedOpened] once subscribed, then each status
  /// Transak publishes. When the connection drops, the stream fails with
  /// the cause, or ends if Pusher closed it; reopening is the caller's. An
  /// error Pusher says reconnecting won't fix fails it with
  /// [FiatOrderFeedRefused]. A connection that goes quiet is pinged, and
  /// dropped when the ping goes unanswered. Cancelling the subscription
  /// closes the socket at once.
  Stream<FiatOrderUpdate> follow(String channel) =>
      _ChannelReader(this, channel).stream;
}

/// Reads one channel over one connection, as [TransakOrderChannel.follow]
/// describes.
class _ChannelReader {
  _ChannelReader(this._owner, this._channel);

  static final _log = Logger('TransakOrderChannel');

  /// Pusher's default, used until the server names its own.
  static const _defaultActivityTimeout = Duration(seconds: 120);

  final TransakOrderChannel _owner;
  final String _channel;

  late final _controller = StreamController<FiatOrderUpdate>(
    onListen: () => unawaited(_read()),
    onCancel: _close,
  );

  WebSocketChannel? _socket;
  Timer? _quiet;
  Duration _activityTimeout = _defaultActivityTimeout;
  var _pinged = false;

  /// The order's feed.
  Stream<FiatOrderUpdate> get stream => _controller.stream;

  Future<void> _read() async {
    final socket = _socket = _owner._connect(TransakOrderChannel.endpoint);
    try {
      await socket.ready;
      _expectActivity();
      await for (final frame in socket.stream) {
        if (_controller.isClosed) return;
        _expectActivity();
        _handle(socket, _map(frame));
      }
      if (!_controller.isClosed) {
        final code = socket.closeCode;
        _log.info('Pusher closed the connection ($code)');
        if (_refuses(code)) {
          _fail(FiatOrderFeedRefused('Pusher closed the connection: $code'));
        }
      }
    } on Object catch (error, stackTrace) {
      _fail(error, stackTrace);
    }
    _close();
  }

  void _handle(WebSocketChannel socket, JsonMap? message) {
    final channel = message?['channel'];
    final data = message?['data'];
    switch (message?['event']) {
      case 'pusher:connection_established':
        _onEstablished(socket, _map(data));
      case 'pusher_internal:subscription_succeeded' when channel == _channel:
        _controller.add(const FiatOrderFeedOpened());
      case 'pusher:ping':
        _send(socket, 'pusher:pong', const {});
      case 'pusher:error':
        _onPusherError(_map(data));
      case _ when channel == _channel:
        if (_statusIn(data) case final status?) {
          _controller.add(FiatOrderStatusReported(transakOrderStatus(status)));
        }
    }
  }

  /// Keeps the activity timeout Pusher names for [connection], and
  /// subscribes.
  void _onEstablished(WebSocketChannel socket, JsonMap? connection) {
    final timeout = connection?['activity_timeout'];
    if (timeout is int && timeout > 0) {
      _activityTimeout = Duration(seconds: timeout);
      _expectActivity();
    }
    _send(socket, 'pusher:subscribe', {'channel': _channel});
  }

  /// Pusher closes the connection after an error, and a 4000-4099 code says
  /// that reconnecting won't help.
  void _onPusherError(JsonMap? error) {
    final code = error?['code'];
    if (_refuses(code)) {
      _fail(FiatOrderFeedRefused('Pusher error $code'));
      _close();
    }
  }

  /// Whether Pusher's error or close [code] says reconnecting won't help.
  static bool _refuses(Object? code) =>
      code is int && code >= 4000 && code < 4100;

  /// Waits for the next frame: a quiet connection is pinged once, then
  /// dropped.
  void _expectActivity() {
    _pinged = false;
    _quiet?.cancel();
    _quiet = Timer(_activityTimeout, _onQuiet);
  }

  void _onQuiet() {
    final socket = _socket;
    if (socket == null || _controller.isClosed) return;
    if (!_pinged) {
      _pinged = true;
      _send(socket, 'pusher:ping', const {});
      _quiet = Timer(_owner.pongTimeout, _onQuiet);
      return;
    }
    _fail(TimeoutException('Pusher did not answer a ping', _owner.pongTimeout));
    _close();
  }

  void _fail(Object error, [StackTrace? stackTrace]) {
    if (_controller.isClosed) return;
    _log.warning('Transak order channel dropped: ${error.runtimeType}');
    _controller.addError(error, stackTrace);
  }

  /// Closes the socket and ends the feed. Closing the socket also ends the
  /// wait for its next frame.
  void _close() {
    _quiet?.cancel();
    unawaited(_socket?.sink.close());
    if (!_controller.isClosed) unawaited(_controller.close());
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
