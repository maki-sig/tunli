import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class LrclibLyrics {
  const LrclibLyrics({
    required this.trackName,
    required this.artistName,
    this.albumName,
    this.duration,
    this.instrumental = false,
    this.plainLyrics,
    this.syncedLyrics,
  });

  final String trackName, artistName;
  final String? albumName, plainLyrics, syncedLyrics;
  final Duration? duration;
  final bool instrumental;

  bool get hasSynced => syncedLyrics?.trim().isNotEmpty ?? false;
  bool get usable =>
      !instrumental && (hasSynced || (plainLyrics?.trim().isNotEmpty ?? false));
}

class LrclibClient {
  LrclibClient({
    http.Client? client,
    this.userAgent = 'Tunli v1.0.0 (https://github.com/maki-sig/Tunli)',
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String userAgent;
  DateTime? _retryAfter;

  static const _rateLimited = FormatException(
    'Too many lyrics searches. Try again shortly.',
  );

  Future<List<LrclibLyrics>> search({
    required String trackName,
    required String artistName,
  }) async {
    if (_retryAfter case final retryAfter?
        when DateTime.now().isBefore(retryAfter)) {
      throw _rateLimited;
    }
    final uri = Uri.https('lrclib.net', '/api/search', {
      'track_name': trackName.trim(),
      'artist_name': artistName.trim(),
    });
    try {
      final response = await _client
          .get(
            uri,
            headers: {'User-Agent': userAgent, 'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 10));
      switch (response.statusCode) {
        case 429:
          final seconds = int.tryParse(response.headers['retry-after'] ?? '');
          if (seconds != null && seconds > 0) {
            _retryAfter = DateTime.now().add(Duration(seconds: seconds));
          }
          throw _rateLimited;
        case 503:
          throw const FormatException(
            'Lyrics search is temporarily unavailable.',
          );
        case 200:
          break;
        default:
          throw const FormatException(
            'The lyrics service could not complete the search.',
          );
      }
      return _decodeResults(response.bodyBytes);
    } on TimeoutException {
      throw const FormatException('Lyrics search timed out. Try again.');
    } on http.ClientException {
      throw const FormatException(
        'Could not reach the lyrics service. Check your connection.',
      );
    }
  }

  List<LrclibLyrics> _decodeResults(Uint8List bytes) {
    try {
      final data = jsonDecode(utf8.decode(bytes));
      if (data is! List) throw const FormatException();
      return [
        for (final item in data)
          if (item case {
            'trackName': final String track,
            'artistName': final String artist,
          })
            LrclibLyrics(
              trackName: track,
              artistName: artist,
              albumName: _text(item['albumName']),
              duration: switch (item['duration']) {
                final num seconds when seconds.isFinite && seconds >= 0 =>
                  Duration(milliseconds: (seconds * 1000).round()),
                _ => null,
              },
              instrumental: item['instrumental'] == true,
              plainLyrics: _text(item['plainLyrics']),
              syncedLyrics: _text(item['syncedLyrics']),
            ),
      ];
    } on FormatException {
      throw const FormatException(
        'The lyrics service returned an unexpected response.',
      );
    }
  }

  String? _text(Object? value) => value is String ? value : null;

  void close() => _client.close();
}

({Uint8List bytes, String extension})? lyricsPayload(LrclibLyrics result) {
  if (!result.usable) return null;
  final synced = result.hasSynced;
  final text = synced ? result.syncedLyrics! : result.plainLyrics!;
  return (
    bytes: Uint8List.fromList(utf8.encode(text)),
    extension: synced ? 'lrc' : 'txt',
  );
}

LrclibLyrics? bestLyricsMatch(
  List<LrclibLyrics> results, {
  required String trackName,
  required String artistName,
}) {
  String normalize(String value) => value.trim().toLowerCase();
  final track = normalize(trackName);
  final artist = normalize(artistName);
  LrclibLyrics? synced;
  LrclibLyrics? plain;
  for (final result in results) {
    if (!result.usable) continue;
    if (result.hasSynced) {
      if (normalize(result.trackName) == track &&
          normalize(result.artistName) == artist) {
        return result;
      }
      synced ??= result;
    } else {
      plain ??= result;
    }
  }
  return synced ?? plain;
}
