import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tunli/data/lrclib_client.dart';

void main() {
  test('a rate-limited retry stays local until Retry-After elapses', () async {
    var requests = 0;
    final client = LrclibClient(
      client: MockClient((_) async {
        requests++;
        return http.Response('', 429, headers: {'retry-after': '60'});
      }),
    );
    addTearDown(client.close);
    for (var attempt = 0; attempt < 2; attempt++) {
      await expectLater(
        client.search(trackName: 'Song', artistName: 'Artist'),
        throwsFormatException,
      );
    }
    expect(requests, 1);
  });

  test(
    'search sends only track and artist and selects matching synced lyrics',
    () async {
      final client = LrclibClient(
        client: MockClient((request) async {
          expect(request.method, 'GET');
          expect(request.url.scheme, 'https');
          expect(request.url.host, 'lrclib.net');
          expect(request.url.path, '/api/search');
          expect(request.url.queryParameters, {
            'track_name': 'Song & More',
            'artist_name': 'Mira',
          });
          expect(
            request.headers['user-agent'],
            'Tunli v1.0.0 (https://github.com/maki-sig/Tunli)',
          );
          expect(request.headers['accept'], 'application/json');
          return http.Response.bytes(
            utf8.encode(
              jsonEncode([
                {
                  'trackName': 'Song & More',
                  'artistName': 'Mira',
                  'instrumental': true,
                  'syncedLyrics': '[00:00] Instrumental',
                },
                {
                  'trackName': 'Song & More',
                  'artistName': 'Mira',
                  'plainLyrics': 'Plain',
                },
                {
                  'trackName': 'Other',
                  'artistName': 'Mira',
                  'syncedLyrics': '[00:00] Other',
                },
                {
                  'trackName': ' SONG & MORE ',
                  'artistName': 'mira',
                  'syncedLyrics': '[00:00] Héllo',
                  'plainLyrics': 'Héllo',
                  'albumName': 'Album',
                  'duration': 95.5,
                },
                {
                  'trackName': 'Empty',
                  'artistName': 'Mira',
                  'plainLyrics': ' ',
                },
              ]),
            ),
            200,
          );
        }),
      );
      addTearDown(client.close);

      final results = await client.search(
        trackName: ' Song & More ',
        artistName: ' Mira ',
      );
      expect(results.map((result) => result.usable), [
        false,
        true,
        true,
        true,
        false,
      ]);
      final exact = bestLyricsMatch(
        results,
        trackName: 'Song & More',
        artistName: 'Mira',
      );
      expect(exact, same(results[3]));
      expect(exact!.albumName, 'Album');
      expect(exact.duration, const Duration(milliseconds: 95500));
      final synced = lyricsPayload(exact)!;
      expect(synced.extension, 'lrc');
      expect(utf8.decode(synced.bytes), '[00:00] Héllo');
      expect(lyricsPayload(results[1])!.extension, 'txt');
      expect(lyricsPayload(results.first), isNull);
      expect(
        bestLyricsMatch(
          results.take(3).toList(),
          trackName: 'Song & More',
          artistName: 'Mira',
        ),
        same(results[2]),
      );
      expect(
        bestLyricsMatch(
          results.take(2).toList(),
          trackName: 'Song & More',
          artistName: 'Mira',
        ),
        same(results[1]),
      );
    },
  );

  for (final (status, body, message) in [
    (429, '', 'Too many lyrics searches'),
    (503, '', 'temporarily unavailable'),
    (500, '', 'could not complete'),
    (200, '{', 'unexpected response'),
    (200, '{}', 'unexpected response'),
  ]) {
    test('search reports $status $body', () async {
      final client = LrclibClient(
        client: MockClient((_) async => http.Response(body, status)),
      );
      addTearDown(client.close);
      await expectLater(
        client.search(trackName: 'Song', artistName: 'Artist'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains(message),
          ),
        ),
      );
    });
  }
}
