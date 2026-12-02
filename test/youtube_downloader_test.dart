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
  downloadUrl: 'https://audio.example/track.mp3',
  thumbnailUrl: 'https://images.example/cover.jpg',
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
    'downloadUrl': _info.downloadUrl,
    'thumbnail': _info.thumbnailUrl,
    'size': 1234,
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
      expect(info.downloadUrl, _info.downloadUrl);
      expect(info.thumbnailUrl, _info.thumbnailUrl);
      expect(info.sizeBytes, 1234);
    },
  );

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

  test(
    'downloads streamed bytes with progress based on content length',
    () async {
      final directory = await Directory.systemTemp.createTemp('tunli-yt-test-');
      addTearDown(() => directory.delete(recursive: true));
      final target = File.fromUri(directory.uri.resolve('source.mp3'));
      final downloader = useClient(
        MockClient.streaming((request, _) async {
          expect(request.url, Uri.parse(_info.downloadUrl));
          return http.StreamedResponse(
            Stream.fromIterable([
              [1, 2],
              [3, 4],
            ]),
            200,
            contentLength: 4,
          );
        }),
      );
      final progress = <double?>[];
      await downloader.download(_info, target, onProgress: progress.add);
      expect(await target.readAsBytes(), [1, 2, 3, 4]);
      expect(progress, [0.5, 1.0]);
    },
  );

  test('rejects an HTML page returned in place of a redirected MP3', () async {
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
      downloader.download(_info, target),
      throwsA(
        isA<YouTubeDownloadException>().having(
          (error) => error.message,
          'message',
          'The service did not return an audio file.',
        ),
      ),
    );
    expect(await target.exists(), isFalse);
  });

  test('rejects a redirect from HTTPS to HTTP', () async {
    final downloader = useClient(
      MockClient((request) async {
        expect(request.url, Uri.parse(_info.downloadUrl));
        expect(request.followRedirects, isFalse);
        return http.Response(
          '',
          302,
          headers: {'location': 'http://audio.example/track.mp3'},
        );
      }),
    );
    await expectLater(
      downloader.download(_info, File('unused.mp3')),
      throwsA(isA<YouTubeDownloadException>()),
    );
  });

  test(
    'thumbnail uses a recognized image and skips unavailable or invalid art',
    () async {
      final jpeg = [0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4];
      final responses = [
        http.Response.bytes(jpeg, 200),
        http.Response('', 404),
        http.Response('not an image', 200),
      ].iterator;
      final downloader = useClient(
        MockClient((request) async {
          expect(request.url, Uri.parse(_info.thumbnailUrl!));
          expect(responses.moveNext(), isTrue);
          return responses.current;
        }),
      );
      final art = await downloader.thumbnail(_info);
      expect(art?.bytes, jpeg);
      expect(art?.extension, 'jpg');
      expect(await downloader.thumbnail(_info), isNull);
      expect(await downloader.thumbnail(_info), isNull);
    },
  );
}
