import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:komodo_wallet_build_transformer/src/steps/fetch_coin_assets_build_step.dart';
import 'package:komodo_wallet_build_transformer/src/steps/github/github_api_provider.dart';
import 'package:komodo_wallet_build_transformer/src/steps/github/github_content_client.dart';
import 'package:komodo_wallet_build_transformer/src/steps/github/github_file_downloader.dart';
import 'package:komodo_wallet_build_transformer/src/steps/models/api/api_build_config.dart';
import 'package:komodo_wallet_build_transformer/src/steps/models/build_config.dart';
import 'package:komodo_wallet_build_transformer/src/steps/models/coin_assets/coin_build_config.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

const _token = 'secret-test-token';
const _commit = '43c696e9bb2626ebdd24c5b0a4e7e14c5dd9c4a7';
const _raw = 'https://raw.githubusercontent.com/GLEECBTC/coins';
final _icon = Uri.parse('$_raw/$_commit/icons/kmd.png');

void main() {
  late List<http.BaseRequest> requests;
  late List<Duration> pauses;
  late List<LogRecord> records;
  late StreamSubscription<LogRecord> subscription;
  late Level rootLevel;

  setUp(() {
    requests = [];
    pauses = [];
    records = [];
    rootLevel = Logger.root.level;
    Logger.root.level = Level.ALL;
    subscription = Logger.root.onRecord.listen(records.add);
  });

  tearDown(() async {
    await subscription.cancel();
    Logger.root.level = rootLevel;
  });

  GitHubContentClient client({String? token = _token}) => GitHubContentClient(
    token: token,
    wait: (pause) async => pauses.add(pause),
  );

  /// Runs [body] while [answer] replies to every request it sends.
  Future<T> withServer<T>(
    Future<T> Function() body,
    FutureOr<http.Response> Function(http.Request request) answer,
  ) => http.runWithClient(
    body,
    () => MockClient((request) async {
      requests.add(request);
      final response = await answer(request);
      // The real client links each response to its request; MockClient doesn't.
      return http.Response.bytes(
        response.bodyBytes,
        response.statusCode,
        request: request,
        headers: response.headers,
        isRedirect: response.isRedirect,
        reasonPhrase: response.reasonPhrase,
      );
    }),
  );

  /// Answers with [answers] in order, repeating the last one.
  FutureOr<http.Response> Function(http.Request) inOrder(
    List<http.Response> answers,
  ) =>
      (_) => answers[(requests.length - 1).clamp(0, answers.length - 1)];

  Future<http.ClientException> failure(
    Uri url,
    FutureOr<http.Response> Function(http.Request request) answer, {
    String? token = _token,
  }) async {
    try {
      await withServer(() => client(token: token).get(url), answer);
    } on http.ClientException catch (error) {
      return error;
    }
    fail('Expected the download of $url to fail');
  }

  List<String?> sentTokens() => [
    for (final request in requests) request.headers['Authorization'],
  ];

  group('GitHub token', () {
    for (final url in [
      '$_raw/$_commit/coins',
      'https://api.github.com/repos/GLEECBTC/coins/contents/coins',
    ]) {
      test('is sent to $url', () async {
        await withServer(
          () => client().get(Uri.parse(url)),
          (_) => http.Response('[]', 200),
        );

        expect(sentTokens(), ['Bearer $_token']);
      });
    }

    for (final url in [
      'https://gleecbtc.github.io/coins/coins',
      'https://cdn.jsdelivr.net/gh/GLEECBTC/coins@master/coins',
      'https://example.com/raw.githubusercontent.com/coins',
      'https://raw.githubusercontent.com.example.com/coins',
      'https://raw.githubusercontent.com@example.com/coins',
      'https://raw.githubusercontent.com:8443/GLEECBTC/coins/master/coins',
      'http://raw.githubusercontent.com/GLEECBTC/coins/master/coins',
      'http://raw.githubusercontent.com:443/GLEECBTC/coins/master/coins',
    ]) {
      test('is not sent to $url', () async {
        await withServer(
          () => client().get(Uri.parse(url)),
          (_) => http.Response('[]', 200),
        );

        expect(sentTokens(), [null]);
      });
    }

    for (final token in [null, '']) {
      test('is optional (${token == null ? 'null' : 'empty'})', () async {
        await withServer(
          () => client(token: token).get(_icon),
          (_) => http.Response('icon', 200),
        );

        expect(sentTokens(), [null]);
        expect(requests.single.followRedirects, isTrue);
      });
    }

    test('does not follow a redirect to another host', () async {
      final response = await withServer(
        () => client().get(_icon),
        (request) => request.url == _icon
            ? http.Response(
                '',
                302,
                headers: {'location': 'https://cdn.example.com/kmd.png'},
                isRedirect: true,
              )
            : http.Response('icon', 200),
      );

      expect(response.body, 'icon');
      // Following it automatically would leave the header to the HTTP client.
      expect(requests.first.followRedirects, isFalse);
      expect(requests.last.url.host, 'cdn.example.com');
      expect(sentTokens(), ['Bearer $_token', null]);
    });

    test('follows a redirect within GitHub', () async {
      await withServer(
        () => client().get(_icon),
        (request) => request.url == _icon
            ? http.Response(
                '',
                301,
                headers: {'location': '/GLEECBTC/coins/moved.png'},
                isRedirect: true,
              )
            : http.Response('icon', 200),
      );

      expect(requests.last.url.toString(), '$_raw/moved.png');
      expect(sentTokens(), ['Bearer $_token', 'Bearer $_token']);
    });

    test('stops at a redirect loop', () async {
      final error = await failure(
        _icon,
        (_) => http.Response(
          '',
          302,
          headers: {'location': '$_icon'},
          isRedirect: true,
        ),
      );

      expect(error.message, contains('HTTP 302'));
      expect(requests, hasLength(6));
    });

    test(
      'stays out of logs and errors, even when a server echoes it',
      () async {
        final error = await failure(
          _icon,
          (_) => http.Response(
            'Rejected Bearer $_token',
            429,
            reasonPhrase: 'Rejected Bearer $_token',
          ),
        );

        final logged = records.map((r) => '${r.message} ${r.error}').join('\n');
        expect(logged, contains('HTTP 429 with a GitHub token'));
        expect(logged, isNot(contains(_token)));
        expect('$error', isNot(contains(_token)));
      },
    );
  });

  group('retries', () {
    for (final status in [429, 500, 502, 503]) {
      test('HTTP $status, then succeeds', () async {
        final response = await withServer(
          () => client().get(_icon),
          inOrder([http.Response('', status), http.Response('icon', 200)]),
        );

        expect(response.body, 'icon');
        expect(requests, hasLength(2));
        expect(sentTokens(), everyElement('Bearer $_token'));
      });
    }

    for (final dropped in <Exception>[
      http.ClientException('Connection closed while receiving data', _icon),
      const SocketException('Connection reset by peer'),
      const HandshakeException('Connection terminated during handshake'),
    ]) {
      test('a dropped connection (${dropped.runtimeType})', () async {
        final response = await withServer(
          () => client().get(_icon),
          (_) =>
              requests.length == 1 ? throw dropped : http.Response('icon', 200),
        );

        expect(response.body, 'icon');
        expect(requests, hasLength(2));
      });
    }

    test('give up after the last attempt', () async {
      final error = await failure(_icon, (_) => http.Response('', 429));

      expect(requests, hasLength(GitHubContentClient.maxAttempts));
      expect(error.message, contains('attempt 6 of 6: HTTP 429'));
      expect(error.uri, _icon);
    });

    test('give up on a connection that keeps dropping', () async {
      final error = await failure(
        _icon,
        (_) => throw const SocketException('Connection reset by peer'),
      );

      expect(requests, hasLength(GitHubContentClient.maxAttempts));
      expect(error.message, contains('Connection reset by peer'));
    });

    test('back off for over two minutes in total', () async {
      await failure(_icon, (_) => http.Response('', 429));

      expect(pauses.map((pause) => pause.inSeconds), [
        for (final shortest in [5, 10, 20, 40, 60])
          inInclusiveRange(shortest, shortest * 1.2),
      ]);
    });

    for (final status in [400, 401, 403, 404, 410]) {
      test('never happen on HTTP $status', () async {
        final error = await failure(_icon, (_) => http.Response('', status));

        expect(requests, hasLength(1));
        expect(pauses, isEmpty);
        expect(error.message, contains('HTTP $status'));
      });
    }

    test('a 404 mentions the token only when one was sent', () async {
      final sent = await failure(_icon, (_) => http.Response('', 404));
      final anonymous = await failure(
        _icon,
        (_) => http.Response('', 404),
        token: null,
      );

      expect(sent.message, contains('does not accept the token'));
      expect(anonymous.message, endsWith('HTTP 404 without a GitHub token'));
    });
  });

  group('Retry-After', () {
    Future<void> refusedOnce(String retryAfter, {int status = 429}) =>
        withServer(
          () => client().get(_icon),
          inOrder([
            http.Response('', status, headers: {'retry-after': retryAfter}),
            http.Response('icon', 200),
          ]),
        );

    test('in seconds is waited for in full', () async {
      await refusedOnce('60');

      expect(pauses.single, greaterThanOrEqualTo(const Duration(minutes: 1)));
    });

    test('as a date is waited for in full', () async {
      final date = DateTime.now().add(const Duration(seconds: 90));
      await refusedOnce(HttpDate.format(date));

      // The header has no fractions of a second.
      expect(pauses.single, greaterThan(const Duration(seconds: 85)));
    });

    for (final value in ['0', '-5', 'soon', 'Thu, 01 Jan 2026 00:00:00 GMT']) {
      test('"$value" falls back to the backoff', () async {
        await refusedOnce(value);

        expect(pauses.single, greaterThanOrEqualTo(const Duration(seconds: 5)));
        expect(pauses.single, lessThan(const Duration(seconds: 10)));
      });
    }

    test('marks a 403 as a rate limit', () async {
      await refusedOnce('30', status: 403);

      expect(requests, hasLength(2));
    });

    test('of an hour fails at once instead of retrying early', () async {
      final error = await failure(
        _icon,
        (_) => http.Response('', 429, headers: {'retry-after': '3600'}),
      );

      expect(requests, hasLength(1));
      expect(error.message, contains('asked to wait 3600 s'));
    });
  });

  group('coin asset downloads', () {
    // Every byte value, as icons are binary.
    final iconBytes = List.generate(256, (i) => i);
    late Directory directory;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('coin_downloads_');
    });

    tearDown(() async => directory.delete(recursive: true));

    http.Response answer(http.Request request) {
      if (request.url.host == 'api.github.com') {
        return http.Response(
          jsonEncode([
            {
              'name': 'kmd.png',
              'path': 'icons/kmd.png',
              'sha': '${sha1.convert(iconBytes)}',
              'size': iconBytes.length,
              'download_url': '$_icon',
              'type': 'file',
            },
          ]),
          200,
        );
      }
      return request.url.path.endsWith('.png')
          ? http.Response.bytes(iconBytes, 200)
          : http.Response('[]', 200);
    }

    /// Downloads one file and one folder, and returns the content requests.
    Future<List<http.BaseRequest>> download(
      GitHubFileDownloader downloader,
      FutureOr<http.Response> Function(http.Request request) answer,
    ) async {
      await withServer(
        () => downloader.downloadSync(
          _commit,
          {'${directory.path}/config/coins.json': 'coins'},
          {'${directory.path}/icons/': 'icons'},
        ),
        answer,
      );
      return requests.where((r) => r.url.host != 'api.github.com').toList();
    }

    GitHubFileDownloader downloader() => GitHubFileDownloader(
      apiProvider: GithubApiProvider.withBaseUrl(
        baseUrl: 'https://api.github.com/repos/GLEECBTC/coins',
        branch: 'master',
      ),
      repoContentUrl: _raw,
      contentClient: client(),
    );

    test('survive a rate limit on a file and on an icon', () async {
      final refused = <Uri>{};
      final sent = await download(
        downloader(),
        (request) =>
            request.url.host != 'api.github.com' && refused.add(request.url)
            ? http.Response('', 429)
            : answer(request),
      );

      expect(sent, hasLength(4));
      expect(
        File('${directory.path}/config/coins.json').readAsStringSync(),
        '[]',
      );
      expect(
        File('${directory.path}/icons/kmd.png').readAsBytesSync(),
        iconBytes,
      );
    });

    test('leave no icon behind when GitHub keeps refusing', () async {
      await expectLater(
        download(
          downloader(),
          (request) => request.url == _icon
              ? http.Response('Too Many Requests', 429)
              : answer(request),
        ),
        throwsA(isA<http.ClientException>()),
      );

      expect(File('${directory.path}/icons/kmd.png').existsSync(), isFalse);
    });

    for (final (source, updateCommit, token) in [
      ('raw.githubusercontent.com', false, 'Bearer $_token'),
      ('gleecbtc.github.io', true, null),
    ]) {
      test('from $source use the token of the build step: '
          '${token != null}', () async {
        final step = FetchCoinAssetsBuildStep.withBuildConfig(
          BuildConfig(
            apiConfig: ApiBuildConfig(
              apiCommitHash: _commit,
              branch: 'dev',
              fetchAtBuildEnabled: true,
              concurrentDownloadsEnabled: false,
              sourceUrls: [],
              platforms: {},
            ),
            coinCIConfig: CoinBuildConfig(
              fetchAtBuildEnabled: true,
              bundledCoinsRepoCommit: _commit,
              updateCommitOnBuild: updateCommit,
              coinsRepoApiUrl: 'https://api.github.com/repos/GLEECBTC/coins',
              coinsRepoContentUrl: _raw,
              coinsRepoBranch: 'master',
              runtimeUpdatesEnabled: true,
              mappedFiles: {},
              mappedFolders: {},
              concurrentDownloadsEnabled: false,
              cdnBranchMirrors: {'master': 'https://gleecbtc.github.io/coins'},
            ),
          ),
          File('${directory.path}/build_config.json'),
          artifactOutputDirectory: directory,
          githubToken: _token,
        );

        final sent = await download(step.downloader, answer);

        expect(sent.map((r) => r.url.host), everyElement(source));
        expect(sent.map((r) => r.headers['Authorization']), [token, token]);
      });
    }
  });
}
