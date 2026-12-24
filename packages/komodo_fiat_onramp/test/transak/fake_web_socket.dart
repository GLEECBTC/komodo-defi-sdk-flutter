import 'dart:async';
import 'dart:convert';

import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// A WebSocket that a test drives: it delivers the frames the test pushes
/// and records what the code under test sends.
class FakeWebSocket
    with StreamChannelMixin<dynamic>
    implements WebSocketChannel {
  /// Creates a socket that connects.
  FakeWebSocket() : _readyError = null;

  /// Creates a socket whose connection is refused.
  FakeWebSocket.refused()
    : _readyError = WebSocketChannelException('Connection refused');

  final Object? _readyError;
  final StreamController<dynamic> _incoming = StreamController<dynamic>();
  final FakeWebSocketSink _sink = FakeWebSocketSink();

  /// The messages sent on the socket, decoded from JSON.
  List<Object?> get sent => [
    for (final frame in _sink.frames) jsonDecode(frame),
  ];

  /// Whether the code under test has closed the socket.
  bool get isClosed => _sink.isClosed;

  /// Delivers [message] as a text frame of JSON.
  void receive(Object? message) => _incoming.add(jsonEncode(message));

  /// Delivers [frame] as it is.
  void receiveRaw(Object frame) => _incoming.add(frame);

  /// Drops the connection with a WebSocket error.
  void drop() =>
      _incoming.addError(WebSocketChannelException('Connection lost'));

  /// Closes the connection from the server's side, with [code] if given.
  void end([int? code]) {
    _closeCode = code;
    unawaited(_incoming.close());
  }

  int? _closeCode;

  @override
  Stream<dynamic> get stream => _incoming.stream;

  @override
  WebSocketSink get sink => _sink;

  @override
  Future<void> get ready {
    final error = _readyError;
    return error == null ? Future<void>.value() : Future<void>.error(error);
  }

  @override
  String? get protocol => null;

  @override
  int? get closeCode => _closeCode;

  @override
  String? get closeReason => null;
}

/// The sending side of a [FakeWebSocket].
class FakeWebSocketSink implements WebSocketSink {
  /// The text frames sent, in order.
  final List<String> frames = [];

  final Completer<void> _done = Completer<void>();

  /// Whether [close] has been called.
  bool get isClosed => _done.isCompleted;

  @override
  void add(dynamic data) {
    if (isClosed) throw StateError('Sent a frame on a closed socket');
    frames.add(data as String);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      throw UnsupportedError('A WebSocket sends no errors');

  @override
  Future<void> addStream(Stream<dynamic> stream) => stream.forEach(add);

  @override
  Future<void> close([int? closeCode, String? closeReason]) {
    if (!_done.isCompleted) _done.complete();
    return _done.future;
  }

  @override
  Future<void> get done => _done.future;
}

/// Opens [FakeWebSocket]s for the code under test and records each one.
class FakeWebSocketConnector {
  /// Creates a connector whose sockets come from [newSocket], which is given
  /// the number of the connection, counting from zero.
  FakeWebSocketConnector([FakeWebSocket Function(int index)? newSocket])
    : _newSocket = newSocket ?? ((_) => FakeWebSocket());

  final FakeWebSocket Function(int index) _newSocket;

  /// The sockets opened, in order.
  final List<FakeWebSocket> sockets = [];

  /// The URIs connected to, in order.
  final List<Uri> uris = [];

  bool _refuseAll = false;

  /// Opens a socket to [uri].
  WebSocketChannel connect(Uri uri) {
    uris.add(uri);
    final socket = _refuseAll
        ? FakeWebSocket.refused()
        : _newSocket(sockets.length);
    sockets.add(socket);
    return socket;
  }

  /// Ends every socket and refuses new ones, so that a reader that is still
  /// running gives up.
  void shutDown() {
    _refuseAll = true;
    for (final socket in sockets) {
      socket.end();
    }
  }
}
