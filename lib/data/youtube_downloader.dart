import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../core/artwork_format.dart';
import '../core/constants.dart';

const youTubeConvertEndpoint = 'https://ytmp3.ge/api/convert';
const youTubeAudioQuality = '320';

class YouTubeDownloadException implements Exception {
  const YouTubeDownloadException(this.message);

  final String message;

  @override
  String toString() => message;
}

class YouTubeTrackInfo {
  const YouTubeTrackInfo({
    required this.videoId,
    required this.title,
    required this.downloadUrl,
    this.thumbnailUrl,
    this.sizeBytes,
  });

  final String videoId, title, downloadUrl;
  final String? thumbnailUrl;
  final int? sizeBytes;
}

enum YouTubeDownloadPhase { converting, downloading }

class YouTubeDownloadProgress {
  const YouTubeDownloadProgress(this.phase, [this.fraction]);

  final YouTubeDownloadPhase phase;
  final double? fraction;
}

class YouTubeDownloader {
  YouTubeDownloader({http.Client? client}) : _client = client ?? http.Client();

  static const _timeout = Duration(seconds: 30);
  final http.Client _client;

  void close() => _client.close();

  static bool isYouTubeUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      return false;
    }
    final host = uri.host.toLowerCase();
    return uri.userInfo.isEmpty &&
        (host == 'youtu.be' ||
            host == 'youtube.com' ||
            host.endsWith('.youtube.com'));
  }

  Future<YouTubeTrackInfo> convert(
    String url, {
    String quality = youTubeAudioQuality,
  }) async {
    if (!isYouTubeUrl(url)) {
      throw const YouTubeDownloadException('Enter a valid YouTube link.');
    }
    final request = http.Request('POST', Uri.parse(youTubeConvertEndpoint))
      ..followRedirects = false
      ..headers['accept'] = 'application/json'
      ..bodyFields = {'youtube_url': url.trim(), 'quality': quality};
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(_timeout);
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      // An HTTP error can also come back as a plain-text or HTML response.
    }
    final body = decoded is Map<String, dynamic> ? decoded : null;
    final serverMessage = _text(body?['message']) ?? _text(body?['error']);
    if (response.statusCode != 200) {
      throw YouTubeDownloadException(
        serverMessage ?? _statusMessage(response.statusCode),
      );
    }
    if (body == null) {
      throw const YouTubeDownloadException(
        'The service returned an unexpected response.',
      );
    }
    if (body['success'] != true) {
      throw YouTubeDownloadException(
        serverMessage ?? 'The video could not be converted.',
      );
    }
    final videoId = _text(body['videoId']);
    final title = _text(body['title']);
    final downloadUrl = _text(body['downloadUrl']);
    if (videoId == null || title == null || downloadUrl == null) {
      throw YouTubeDownloadException(
        serverMessage ?? 'The service returned an incomplete response.',
      );
    }
    if (!_isHttps(Uri.tryParse(downloadUrl))) {
      throw const YouTubeDownloadException(
        'The service returned an unsafe download link.',
      );
    }
    final size = body['size'];
    return YouTubeTrackInfo(
      videoId: videoId,
      title: title,
      downloadUrl: downloadUrl,
      thumbnailUrl: _text(body['thumbnail']),
      sizeBytes: size is int && size > 0 ? size : null,
    );
  }

  Future<void> download(
    YouTubeTrackInfo info,
    File target, {
    void Function(double? fraction)? onProgress,
  }) async {
    final response = await _get(Uri.tryParse(info.downloadUrl), _timeout);
    if (response.statusCode != 200) {
      await response.stream.listen(null).cancel();
      throw YouTubeDownloadException(_statusMessage(response.statusCode));
    }
    final contentType = response.headers['content-type']?.toLowerCase();
    if (contentType != null &&
        (contentType.startsWith('text/') ||
            contentType.startsWith('application/json'))) {
      await response.stream.listen(null).cancel();
      throw const YouTubeDownloadException(
        'The service did not return an audio file.',
      );
    }

    final total = response.contentLength;
    final file = await target.open(mode: FileMode.write);
    var received = 0;
    try {
      await for (final chunk in response.stream.timeout(_timeout)) {
        await file.writeFrom(chunk);
        received += chunk.length;
        onProgress?.call(
          total == null || total <= 0
              ? null
              : (received / total).clamp(0.0, 1.0),
        );
      }
    } finally {
      await file.close();
    }
    if (received == 0) {
      throw const YouTubeDownloadException('The audio download was empty.');
    }
    if (total != null && received < total) {
      throw const YouTubeDownloadException(
        'The audio download ended early. Try again.',
      );
    }
  }

  Future<({Uint8List bytes, String extension})?> thumbnail(
    YouTubeTrackInfo info,
  ) async {
    final url = Uri.tryParse(info.thumbnailUrl ?? '');
    if (!_isHttps(url)) return null;
    const timeout = Duration(seconds: 15);
    try {
      final response = await _get(url, timeout);
      if (response.statusCode != 200 ||
          (response.contentLength ?? 0) > artworkLimit) {
        await response.stream.listen(null).cancel();
        return null;
      }
      final buffer = BytesBuilder(copy: false);
      await for (final chunk in response.stream.timeout(timeout)) {
        if (buffer.length + chunk.length > artworkLimit) return null;
        buffer.add(chunk);
      }
      final bytes = buffer.takeBytes();
      final extension = artworkExtension(bytes);
      return extension == null ? null : (bytes: bytes, extension: extension);
    } on Exception {
      // Artwork is optional.
      return null;
    }
  }

  Future<http.StreamedResponse> _get(Uri? url, Duration timeout) async {
    for (var redirects = 0; redirects <= 5; redirects++) {
      if (!_isHttps(url)) break;
      final request = http.Request('GET', url!)..followRedirects = false;
      final response = await _client.send(request).timeout(timeout);
      if (response.statusCode case 301 || 302 || 303 || 307 || 308) {
        await response.stream.listen(null).cancel();
        final location = Uri.tryParse(response.headers['location'] ?? '');
        if (location == null || location.toString().isEmpty) break;
        url = url.resolveUri(location);
      } else {
        return response;
      }
    }
    throw const YouTubeDownloadException(
      'The service returned an unsafe or invalid download link.',
    );
  }

  static bool _isHttps(Uri? url) =>
      url != null &&
      url.scheme == 'https' &&
      url.host.isNotEmpty &&
      url.userInfo.isEmpty;
}

String? _text(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

String _statusMessage(int status) => switch (status) {
  429 => 'Too many downloads. Try again in a minute.',
  >= 500 => 'The download service is unavailable right now.',
  _ => 'The download request failed.',
};
