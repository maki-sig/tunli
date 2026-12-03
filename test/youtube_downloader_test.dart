import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tunli/data/youtube_downloader.dart';

const _url = 'https://www.youtube.com/watch?v=example';
const _info = YouTubeTrackInfo(
  videoId: 'example',
  title: 'Música',
  pageUrl: 'https://provider.example/track.html',
  sizeBytes: 1234,
);

void main() {
  YouTubeDownloader useClient(http.Client client) {
    final downloader = YouTubeDownloader(client: client);
    addTearDown(downloader.close);
    return downloader;
  }

  final body = {
    'success': true,
    'videoId': _info.videoId,
    'title': _info.title,
    'downloadUrl': _info.pageUrl,
    'thumbnail': 'https://images.example/cover.webp',
    'size': _info.sizeBytes,
  };

  test(
    'convert posts the URL and quality as form fields and parses UTF-8',
    () async {
      final downloader = useClient(
        MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url, Uri.parse('https://ytmp3.ge/api/convert'));
          expect(request.bodyFields, {'youtube_url': _url, 'quality': '320'});
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
        }),
      );
      final info = await downloader.convert('  $_url  ');
      expect(info.videoId, _info.videoId);
      expect(info.title, _info.title);
      expect(info.pageUrl, _info.pageUrl);
      expect(info.sizeBytes, 1234);
    },
  );

  test(
    'normalizes mobile and music hosts and preserves the rest of the URL',
    () {
      for (final host in [
        'm.youtube.com',
        'music.youtube.com',
        'www.m.youtube.com',
        'www.music.youtube.com',
      ]) {
        expect(
          YouTubeDownloader.normalizeUrl(
            ' https://$host/watch?v=example&si=a%2Fb&t=42#chapters ',
          ),
          'https://www.youtube.com/watch?v=example&si=a%2Fb&t=42#chapters',
          reason: host,
        );
      }
      expect(
        YouTubeDownloader.normalizeUrl(
          'http://m.youtube.com/shorts/example?t=5',
        ),
        'http://www.youtube.com/shorts/example?t=5',
      );

      for (final url in [
        _url,
        'https://youtu.be/example?t=5',
        'https://youtube.com/watch?v=example',
        'https://studio.youtube.com/video/example/edit',
        'https://music.youtube.com.example.com/watch?v=example',
        'https://[bad',
      ]) {
        expect(YouTubeDownloader.normalizeUrl('  $url  '), url, reason: url);
      }
    },
  );

  test('convert sends the normalized music URL to the provider', () async {
    final downloader = useClient(
      MockClient((request) async {
        expect(request.bodyFields, {
          'youtube_url': 'https://www.youtube.com/watch?v=example&si=abc',
          'quality': '320',
        });
        return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
      }),
    );
    final info = await downloader.convert(
      'https://music.youtube.com/watch?v=example&si=abc',
    );
    expect(info.videoId, _info.videoId);
  });

  for (final (name, status, payload, message) in [
    (
      'provider message',
      200,
      jsonEncode({'success': false, 'message': 'Video unavailable.'}),
      'Video unavailable.',
    ),
    (
      'provider HTTP error',
      422,
      jsonEncode({'error': 'Unsupported video.'}),
      'Unsupported video.',
    ),
    ('rate limit', 429, '', 'Too many downloads. Try again in a minute.'),
    (
      'invalid JSON',
      200,
      '<html>',
      'The service returned an unexpected response.',
    ),
    (
      'missing download URL',
      200,
      jsonEncode({...body}..remove('downloadUrl')),
      'The service returned an incomplete response.',
    ),
    (
      'insecure download URL',
      200,
      jsonEncode({...body, 'downloadUrl': 'http://audio.example/track.mp3'}),
      'The service returned an unsafe download link.',
    ),
  ]) {
    test('convert handles $name', () async {
      final downloader = useClient(
        MockClient(
          (_) async => http.Response.bytes(utf8.encode(payload), status),
        ),
      );
      await expectLater(
        downloader.convert(_url),
        throwsA(
          isA<YouTubeDownloadException>().having(
            (e) => e.message,
            'message',
            message,
          ),
        ),
      );
    });
  }

  test('only accepts URLs on YouTube hosts', () {
    for (final url in [
      _url,
      'https://youtu.be/example',
      'https://youtube.com/shorts/example',
      'https://music.youtube.com/watch?v=example',
      'https://m.youtube.com/watch?v=example',
      'https://www.m.youtube.com/watch?v=example',
      'https://www.music.youtube.com/watch?v=example',
    ]) {
      expect(YouTubeDownloader.isYouTubeUrl(url), isTrue, reason: url);
    }
    for (final url in [
      '',
      'https://example.com',
      'https://youtube.com.example.com',
      'https://youtube.com@example.com',
      'ftp://youtube.com/watch?v=example',
    ]) {
      expect(YouTubeDownloader.isYouTubeUrl(url), isFalse, reason: url);
    }
  });

  test('resolves a cookie-backed redirect and extracts the signed MP3 link', () async {
    final downloader = useClient(
      MockClient((request) async {
        expect(request.followRedirects, isFalse);
        expect(request.headers['user-agent'], contains('Mozilla'));
        expect(request.headers['accept'], contains('text/html'));
        switch (request.url.path) {
          case '/track.html':
            return http.Response(
              '',
              307,
              headers: {
                'location': 'https://other.example/bridge',
                'set-cookie':
                    'PHPSESSID=abc; path=/, '
                    'csrf_cookie_name=def; Expires=Wed, 02-Dec-2037 08:00:00 GMT; path=/, '
                    'lang=en; Max-Age=7200; path=/',
              },
            );
          case '/bridge':
            expect(request.headers['cookie'], isNull);
            return http.Response(
              '',
              302,
              headers: {
                'location': 'https://provider.example/final',
                'set-cookie': 'foreign=secret; path=/',
              },
            );
          default:
            expect(request.url, Uri.parse('https://provider.example/final'));
            expect(
              request.headers['cookie'],
              'PHPSESSID=abc; csrf_cookie_name=def; lang=en',
            );
            return http.Response(
              '<a id="download-url" href="#" '
              'download-href="https://audio.example/get.php?cid=test&amp;t=2">'
              'Please wait</a><script>var downloadTimeout = 5;</script>',
              200,
            );
        }
      }),
    );

    final link = await downloader.resolveLink(_info);
    expect(link.url, Uri.parse('https://audio.example/get.php?cid=test&t=2'));
    expect(link.pageUrl, _info.pageUrl);
    expect(link.wait, const Duration(seconds: 5));
    expect(link.expectedBytes, _info.sizeBytes);
  });

  test(
    'uses a five-second countdown when the page does not specify one',
    () async {
      final downloader = useClient(
        MockClient(
          (_) async => http.Response(
            "<a download-href='https://audio.example/track.mp3' id='download-url'>Download</a>",
            200,
          ),
        ),
      );
      expect(
        (await downloader.resolveLink(_info)).wait,
        const Duration(seconds: 5),
      );
    },
  );

  for (final (name, response) in [
    (
      'a missing link',
      http.Response(
        '<a href="https://elsewhere.example/not-a-download">Unrelated</a>'
        '<a id="download-url" href="#">Unavailable</a>',
        200,
      ),
    ),
    ('a redirect without Location', http.Response('', 307)),
    (
      'more than five redirects',
      http.Response('', 302, headers: {'location': '/loop'}),
    ),
    (
      'an insecure page redirect',
      http.Response(
        '',
        307,
        headers: {'location': 'http://provider.example/unsafe'},
      ),
    ),
    (
      'an insecure MP3 link',
      http.Response(
        '<a id="download-url" download-href="http://audio.example/track.mp3">Download</a>',
        200,
      ),
    ),
  ]) {
    test('resolve rejects $name', () async {
      var calls = 0;
      final downloader = useClient(
        MockClient((request) async {
          expect(request.url.scheme, 'https');
          calls++;
          return response;
        }),
      );
      await expectLater(
        downloader.resolveLink(_info),
        throwsA(isA<YouTubeDownloadException>()),
      );
      expect(calls, name == 'more than five redirects' ? 6 : 1);
    });
  }

  for (final (name, contentLength, hint, expectedProgress) in [
    ('content length', 4, 99, [0.5, 1.0]),
    ('API size', null, 4, [0.5, 1.0]),
    ('an overestimated API size', null, 8, [0.25, 0.5, 1.0]),
    ('no size', null, null, [null, null, 1.0]),
  ]) {
    test('streams audio with progress and $name', () async {
      final directory = await Directory.systemTemp.createTemp('tunli-yt-test-');
      final target = File.fromUri(directory.uri.resolve('source.mp3'));
      addTearDown(() async {
        if (await target.exists()) await target.delete();
        await directory.delete();
      });
      final link = _audioLink(expectedBytes: hint);
      final downloader = useClient(
        MockClient.streaming((request, _) async {
          expect(request.url, link.url);
          expect(request.headers['referer'], _info.pageUrl);
          expect(request.headers['cookie'], isNull);
          return http.StreamedResponse(
            Stream.fromIterable([
              [1, 2],
              [3, 4],
            ]),
            200,
            contentLength: contentLength,
          );
        }),
      );
      final progress = <double?>[];
      await downloader.download(link, target, onProgress: progress.add);
      expect(await target.readAsBytes(), [1, 2, 3, 4]);
      expect(progress, expectedProgress);
    });
  }

  test(
    'reports an expired link if the redirected audio response is HTML',
    () async {
      final directory = await Directory.systemTemp.createTemp('tunli-yt-test-');
      addTearDown(directory.delete);
      final target = File.fromUri(directory.uri.resolve('source.mp3'));
      final downloader = useClient(
        MockClient((request) async {
          if (request.url.path == '/track.mp3') {
            return http.Response('', 302, headers: {'location': '/landing'});
          }
          expect(request.url.path, '/landing');
          return http.Response(
            '<html>Download unavailable</html>',
            200,
            headers: {'content-type': 'text/html; charset=utf-8'},
          );
        }),
      );
      await expectLater(
        downloader.download(_audioLink(), target),
        throwsA(
          isA<YouTubeDownloadException>().having(
            (error) => error.message,
            'message',
            'The download link expired. Try again.',
          ),
        ),
      );
      expect(await target.exists(), isFalse);
    },
  );

  test('reports an empty audio response', () async {
    final directory = await Directory.systemTemp.createTemp('tunli-yt-test-');
    final target = File.fromUri(directory.uri.resolve('source.mp3'));
    addTearDown(() async {
      if (await target.exists()) await target.delete();
      await directory.delete();
    });
    final downloader = useClient(
      MockClient((_) async => http.Response('', 200)),
    );
    await expectLater(
      downloader.download(_audioLink(), target),
      throwsA(
        isA<YouTubeDownloadException>().having(
          (error) => error.message,
          'message',
          'The audio download was empty.',
        ),
      ),
    );
  });

  test('rejects an audio redirect from HTTPS to HTTP', () async {
    final link = _audioLink();
    final downloader = useClient(
      MockClient((request) async {
        expect(request.url, link.url);
        expect(request.followRedirects, isFalse);
        return http.Response(
          '',
          302,
          headers: {'location': 'http://audio.example/track.mp3'},
        );
      }),
    );
    await expectLater(
      downloader.download(link, File('unused.mp3')),
      throwsA(isA<YouTubeDownloadException>()),
    );
  });

  test(
    'downloads the canonical JPEG and skips missing or invalid art',
    () async {
      final jpeg = [0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4];
      final responses = [
        http.Response.bytes(jpeg, 200),
        http.Response('', 404),
        http.Response('not an image', 200),
      ].iterator;
      final downloader = useClient(
        MockClient((request) async {
          expect(
            request.url,
            Uri.parse('https://i.ytimg.com/vi/example/hqdefault.jpg'),
          );
          expect(responses.moveNext(), isTrue);
          return responses.current;
        }),
      );
      final art = await downloader.thumbnail(_info);
      expect(art?.bytes, jpeg);
      expect(art?.extension, 'jpg');
      expect(await downloader.thumbnail(_info), isNull);
      expect(await downloader.thumbnail(_info), isNull);
      expect(
        await downloader.thumbnail(
          const YouTubeTrackInfo(
            videoId: '../x',
            title: 'Invalid',
            pageUrl: 'https://provider.example/track.html',
          ),
        ),
        isNull,
      );
    },
  );
}

YouTubeResolvedLink _audioLink({int? expectedBytes}) => YouTubeResolvedLink(
  url: Uri.parse('https://audio.example/track.mp3'),
  pageUrl: _info.pageUrl,
  wait: Duration.zero,
  expectedBytes: expectedBytes,
);
