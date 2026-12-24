import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:http/http.dart' as http;
import 'package:komodo_defi_types/komodo_defi_type_utils.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_onramp_failure.dart';
import 'package:logging/logging.dart';

/// Where the host's on-ramp proxy is, and whether providers are asked for
/// their sandboxes.
///
/// On-ramp providers need a secret key on every call, so apps never call them
/// directly: a proxy the host runs adds the key. Each provider's route is
/// described in the package's `contract/` folder.
class FiatOnrampProxyConfig extends Equatable {
  /// Creates the configuration for the proxy at [baseUrl].
  const FiatOnrampProxyConfig({
    required this.baseUrl,
    this.testMode = false,
    this.timeout = const Duration(seconds: 30),
  });

  /// The proxy's origin, optionally with a path prefix.
  final Uri baseUrl;

  /// Whether requests ask for the providers' sandboxes, where no real money
  /// moves.
  final bool testMode;

  /// How long a request may take.
  final Duration timeout;

  @override
  List<Object?> get props => [baseUrl, testMode, timeout];
}

/// Reads a provider's refusal from a decoded reply and its HTTP status, or
/// returns null when the reply refuses nothing.
typedef FiatRefusalReader = FiatOnrampFailure? Function(
  int statusCode,
  JsonMap body,
);

/// Calls a provider's route on the host's on-ramp proxy.
///
/// Every failure becomes a `FiatOnrampFailure`; raw bodies, HTML and URLs
/// never reach the caller.
class FiatOnrampProxyClient {
  /// Creates a client for the proxy in [config]. An injected [httpClient]
  /// stays the caller's to close.
  FiatOnrampProxyClient(this.config, {http.Client? httpClient})
    : _http = httpClient;

  /// Where the proxy is.
  final FiatOnrampProxyConfig config;

  final http.Client? _http;

  static final _log = Logger('FiatOnrampProxyClient');

  /// GETs [endpoint] through the proxy [route] for [providerId].
  Future<JsonMap> get(
    String route,
    String endpoint, {
    required String providerId,
    Map<String, String> query = const {},
    FiatRefusalReader? readRefusal,
  }) => _send(
    'GET',
    route,
    endpoint,
    providerId: providerId,
    query: query,
    readRefusal: readRefusal,
  );

  /// POSTs [body] to [endpoint] through the proxy [route] for [providerId].
  Future<JsonMap> post(
    String route,
    String endpoint, {
    required String providerId,
    required JsonMap body,
    FiatRefusalReader? readRefusal,
  }) => _send(
    'POST',
    route,
    endpoint,
    providerId: providerId,
    body: body,
    readRefusal: readRefusal,
  );

  /// The proxy URL for [endpoint] on [route].
  Uri urlFor(String route, String endpoint, [Map<String, String>? query]) {
    final base = config.baseUrl;
    final prefix = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return base.replace(
      path: '$prefix$route',
      queryParameters: {
        'endpoint': endpoint,
        ...?query,
        'is_test_mode': config.testMode ? 'true' : 'false',
      },
    );
  }

  Future<JsonMap> _send(
    String method,
    String route,
    String endpoint, {
    required String providerId,
    Map<String, String> query = const {},
    JsonMap? body,
    FiatRefusalReader? readRefusal,
  }) async {
    final url = urlFor(route, endpoint, query);
    final http.Response response;
    try {
      response = await _request(method, url, body).timeout(config.timeout);
    } on Exception {
      _log.warning('$providerId proxy unreachable for $endpoint');
      throw FiatProviderUnavailable(providerId: providerId);
    }

    final status = response.statusCode;
    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw FiatProviderUnavailable(providerId: providerId, statusCode: status);
    }
    // A JSON string or array is not a provider reply: some networks answer
    // with an HTML block page wrapped in JSON.
    if (decoded is! JsonMap) {
      throw FiatProviderUnavailable(providerId: providerId, statusCode: status);
    }

    final failure =
        _credentialRefusal(providerId, status, decoded) ??
        readRefusal?.call(status, decoded);
    if (failure case FiatProviderUnavailable(credentialsRejected: true)) {
      _log.severe(
        '$providerId refused the on-ramp proxy credentials (HTTP $status, '
        'provider code ${failure.providerCode}). Buying through it is down '
        'for every user until the proxy has working keys.',
      );
    }
    if (failure != null) throw failure;

    if (decoded['error'] case String()) {
      // The proxy's own refusals are its words about the integration, not
      // the provider's about the buyer. Its sentence stays out of the log:
      // a proxy that breaks the contract could repeat the request in it.
      _log.warning('$providerId proxy refused $endpoint (HTTP $status)');
      throw FiatProviderUnavailable(providerId: providerId, statusCode: status);
    }
    if (status < 200 || status >= 300) {
      throw FiatProviderUnavailable(providerId: providerId, statusCode: status);
    }
    return decoded;
  }

  Future<http.Response> _request(String method, Uri url, JsonMap? body) {
    final client = _http;
    if (method == 'GET') {
      return client?.get(url) ?? http.get(url);
    }
    const headers = {'content-type': 'application/json'};
    final encoded = jsonEncode(body);
    return client?.post(url, headers: headers, body: encoded) ??
        http.post(url, headers: headers, body: encoded);
  }

  /// A refusal of the proxy's credentials: HTTP 401, or a 401 in the body,
  /// where a proxy that relays errors inside HTTP 200 puts it.
  static FiatProviderUnavailable? _credentialRefusal(
    String providerId,
    int status,
    JsonMap body,
  ) {
    final nested = body['error'];
    final statuses = [
      body['statusCode'],
      if (nested is JsonMap) nested['statusCode'],
    ];
    final unauthorized =
        status == 401 || statuses.any((value) => fiatStatusCode(value) == 401);
    if (!unauthorized) return null;
    return FiatProviderUnavailable(
      providerId: providerId,
      statusCode: status,
      credentialsRejected: true,
      providerCode: '401',
    );
  }
}

/// [value] as an HTTP status code, or null when it isn't one.
int? fiatStatusCode(Object? value) => switch (value) {
  final int code => code,
  final num code when code.isFinite && code == code.roundToDouble() =>
    code.toInt(),
  final String text => int.tryParse(text),
  _ => null,
};

/// [value] as a provider code fit for logs, or null when it holds anything
/// but letters, digits, `.` and `_`. Some refusals echo the key they
/// refused, which must never reach a log.
String? safeProviderCode(Object? value) {
  final text = value?.toString();
  if (text == null || !RegExp(r'^[A-Za-z0-9_.]{1,64}$').hasMatch(text)) {
    return null;
  }
  return text;
}
