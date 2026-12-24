import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';

/// Downloads file contents for the build steps.
///
/// The GitHub token is sent only to GitHub's own hosts over HTTPS, so a CDN
/// mirror, an absolute URL or a redirect elsewhere never receives it. Rate
/// limits, server errors and dropped connections are retried.
class GitHubContentClient {
  /// Creates a client that authenticates with `token` when there is one.
  /// Tests replace `wait` to skip the pauses between attempts.
  GitHubContentClient({this._token, this._wait = Future<void>.delayed});

  /// How often one file is requested before the download fails.
  ///
  /// The pauses add up to at least 135 seconds: GitHub asks clients to wait a
  /// minute or more, and in CI a refused icon downloaded again 129 seconds
  /// later.
  static const maxAttempts = 6;

  /// The longest `Retry-After` that is waited for. A longer one fails at once.
  static const maxRetryAfter = Duration(minutes: 2);

  static const _firstPause = Duration(seconds: 5);
  static const _longestPause = Duration(minutes: 1);
  static const _tokenHosts = {'raw.githubusercontent.com', 'api.github.com'};
  static final _log = Logger('GitHubContentClient');

  final String? _token;
  final Future<void> Function(Duration) _wait;
  final _random = math.Random();

  /// Returns the `200 OK` response for [url], or throws an
  /// [http.ClientException] once the download has failed for good.
  Future<http.Response> get(Uri url) async {
    for (var attempt = 1; ; attempt++) {
      http.Response? response;
      String problem;
      try {
        response = await _send(url);
        if (response.statusCode == HttpStatus.ok) return response;
        problem = _describe(response);
      } on http.ClientException catch (error) {
        problem = error.message;
      } on IOException catch (error) {
        problem = '$error';
      }

      final pause = _pauseBeforeRetry(response, attempt);
      if (pause == null) {
        throw http.ClientException(
          'Download failed on attempt $attempt of $maxAttempts: $problem',
          url,
        );
      }
      _log.warning(
        'Download of $url failed: $problem. Attempt ${attempt + 1} of '
        '$maxAttempts follows in ${pause.inSeconds} s.',
      );
      await _wait(pause);
    }
  }

  Future<http.Response> _send(Uri url) async {
    var target = url;
    for (var redirects = 0; ; redirects++) {
      final sendsToken = _mayReceiveToken(target);
      // A redirect of an authenticated request is followed here, not by the
      // HTTP client, so that the next host is checked before it gets a token.
      final request = http.Request('GET', target)
        ..followRedirects = !sendsToken;
      if (sendsToken) request.headers['Authorization'] = 'Bearer $_token';

      final client = http.Client();
      final http.Response response;
      try {
        response = await http.Response.fromStream(await client.send(request));
      } finally {
        client.close();
      }

      final location = response.headers['location'];
      if (request.followRedirects ||
          !response.isRedirect ||
          location == null ||
          redirects == request.maxRedirects) {
        return response;
      }
      target = target.resolve(location);
    }
  }

  bool _mayReceiveToken(Uri url) =>
      (_token?.isNotEmpty ?? false) &&
      url.isScheme('https') &&
      url.port == 443 &&
      _tokenHosts.contains(url.host);

  /// Leaves out the reason phrase and body, which could echo the token.
  static String _describe(http.Response response) {
    final sentToken =
        response.request?.headers.containsKey('Authorization') ?? false;
    final requested = _retryAfter(response);
    return [
      'HTTP ${response.statusCode}',
      if (sentToken) 'with a GitHub token' else 'without a GitHub token',
      if (requested > Duration.zero) '(asked to wait ${requested.inSeconds} s)',
      if (sentToken && response.statusCode == HttpStatus.notFound)
        '(GitHub also answers this when it does not accept the token)',
    ].join(' ');
  }

  /// How long to pause before the next attempt, or null to give up.
  /// A null [response] means that the connection failed.
  Duration? _pauseBeforeRetry(http.Response? response, int attempt) {
    if (attempt >= maxAttempts) return null;
    if (response != null && !_isTemporary(response)) return null;

    final requested = response == null ? Duration.zero : _retryAfter(response);
    if (requested > maxRetryAfter) return null;

    var pause = _firstPause * math.pow(2, attempt - 1);
    if (pause > _longestPause) pause = _longestPause;
    if (pause < requested) pause = requested;
    // Concurrent downloads are refused together; don't retry them together.
    return pause * (1 + _random.nextDouble() / 5);
  }

  static bool _isTemporary(http.Response response) =>
      response.statusCode == HttpStatus.tooManyRequests ||
      response.statusCode >= HttpStatus.internalServerError ||
      // GitHub reports some rate limits as 403 and adds this header.
      (response.statusCode == HttpStatus.forbidden &&
          response.headers.containsKey('retry-after'));

  static Duration _retryAfter(http.Response response) {
    final value = response.headers['retry-after'];
    if (value == null) return Duration.zero;
    final seconds = int.tryParse(value);
    if (seconds != null) return Duration(seconds: seconds);
    try {
      return HttpDate.parse(value).difference(DateTime.now());
    } on HttpException {
      return Duration.zero;
    }
  }
}
