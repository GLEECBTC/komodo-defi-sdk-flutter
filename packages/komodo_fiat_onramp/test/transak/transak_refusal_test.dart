import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:komodo_fiat_onramp/src/transak/transak_responses.dart';
import 'package:test/test.dart';

const _minimum = 'Minimum purchase is 30 EUR';

void main() {
  group('transakRefusalIn', () {
    test("reads Transak's nested error", () {
      expect(
        transakRefusalIn(400, {
          'error': {
            'statusCode': 400,
            'name': 'Bad Request',
            'message': _minimum,
          },
        }),
        const FiatProviderRejected(
          providerId: 'transak',
          message: _minimum,
          statusCode: 400,
        ),
      );
    });

    test('reads an error at the top level', () {
      expect(
        transakRefusalIn(422, {'statusCode': 422, 'message': _minimum}),
        const FiatProviderRejected(
          providerId: 'transak',
          message: _minimum,
          statusCode: 422,
        ),
      );
    });

    test('joins a message given as a list', () {
      final refusal = transakRefusalIn(400, {
        'error': {
          'statusCode': 400,
          'message': ['fiatAmount is too low', 3, 'network is unsupported'],
        },
      });

      expect(
        refusal,
        isA<FiatProviderRejected>().having(
          (refusal) => refusal.message,
          'message',
          'fiatAmount is too low; network is unsupported',
        ),
      );
    });

    test('reads a status code given as text', () {
      expect(
        transakRefusalIn(400, {
          'error': {'statusCode': '400', 'message': _minimum},
        }),
        isA<FiatProviderRejected>(),
      );
    });

    test('is an outage when the refusal says nothing', () {
      for (final message in ['', '   ', null, <Object?>[]]) {
        expect(
          transakRefusalIn(400, {
            'error': {'statusCode': 400, 'message': message},
          }),
          const FiatProviderUnavailable(providerId: 'transak', statusCode: 400),
          reason: '$message',
        );
      }
    });

    test('is null for a status that refuses nothing', () {
      for (final status in [200, 204, 302, 500, 502, 503, null]) {
        expect(
          transakRefusalIn(200, {
            'error': {'statusCode': status, 'message': 'Something'},
          }),
          isNull,
          reason: '$status',
        );
        expect(
          transakRefusalIn(200, {'statusCode': status, 'message': 'Something'}),
          isNull,
          reason: '$status at the top level',
        );
      }
    });

    test("is null for the proxy's own refusal", () {
      expect(
        transakRefusalIn(400, {'error': 'Unknown endpoint or method'}),
        isNull,
      );
      expect(
        transakRefusalIn(503, {
          'error': 'Transak production is not configured',
        }),
        isNull,
      );
    });

    test('cuts a message over 300 characters', () {
      final long = 'x' * 400;

      final refusal = transakRefusalIn(400, {
        'error': {'statusCode': 400, 'message': long},
      });

      expect(
        refusal,
        isA<FiatProviderRejected>().having(
          (refusal) => refusal.message,
          'message',
          '${'x' * 300}…',
        ),
      );
    });

    test('keeps a message of exactly 300 characters', () {
      final message = 'y' * 300;

      expect(
        transakRefusalIn(400, {
          'error': {'statusCode': 400, 'message': message},
        }),
        isA<FiatProviderRejected>().having(
          (refusal) => refusal.message,
          'message',
          message,
        ),
      );
    });

    group('reads refused proxy credentials', () {
      // Both replies were observed live from Transak's API.
      const accountLimited =
          'There are some limitation in your partner account, Please contact '
          'us at support@transak.com.';
      for (final message in [
        'partnerApiKey is a required argument',
        accountLimited,
      ]) {
        test('from "$message"', () {
          expect(
            transakRefusalIn(400, {
              'error': {
                'statusCode': 400,
                'name': 'Bad Request',
                'message': message,
              },
            }),
            const FiatProviderUnavailable(
              providerId: 'transak',
              statusCode: 400,
              credentialsRejected: true,
              providerCode: '400',
            ),
          );
        });
      }
    });
  });
}
