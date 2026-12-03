import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../core/artwork_format.dart';
import '../core/constants.dart';

const youTubeConvertEndpoint = 'https://ytmp3.ge/api/convert';
const youTubeAudioQuality = '320';

const _browserUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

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
    required this.pageUrl,
    this.sizeBytes,
  });

  final String videoId, title, pageUrl;
  final int? sizeBytes;
}

class YouTubeResolvedLink {
  const YouTubeResolvedLink({
    required this.url,
    required this.pageUrl,
    required this.wait,
    this.expectedBytes,
  });

  final Uri url;
  final String pageUrl;
  final Duration wait;
  final int? expectedBytes;
}

enum YouTubeDownloadPhase { converting, preparing, downloading }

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

  static String normalizeUrl(String value) {
    final raw = value.trim();
    final uri = Uri.tryParse(raw);
    if (uri == null) return raw;

    return switch (uri.host.toLowerCase()) {
      'm.youtube.com' ||
      'music.youtube.com' ||
      'www.m.youtube.com' ||
      'www.music.youtube.com' =>
        uri.replace(host: 'www.youtube.com').toString(),
      _ => raw,
    };
  }

  Future<YouTubeTrackInfo> convert(
    String url, {
    String quality = youTubeAudioQuality,
  }) async {
    final normalized = normalizeUrl(url);
    if (!isYouTubeUrl(normalized)) {
      throw const YouTubeDownloadException('Enter a valid YouTube link.');
    }
    final request = http.Request('POST', Uri.parse(youTubeConvertEndpoint))
      ..followRedirects = false
      ..headers['accept'] = 'application/json'
      ..bodyFields = {'youtube_url': normalized, 'quality': quality};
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
    final pageUrl = _text(body['downloadUrl']);
    if (videoId == null || title == null || pageUrl == null) {
      throw YouTubeDownloadException(
        serverMessage ?? 'The service returned an incomplete response.',
      );
    }
    if (!_isHttps(Uri.tryParse(pageUrl))) {
      throw const YouTubeDownloadException(
        'The service returned an unsafe download link.',
      );
    }
    final size = body['size'];
    return YouTubeTrackInfo(
      videoId: videoId,
      title: title,
      pageUrl: pageUrl,
      sizeBytes: size is int && size > 0 ? size : null,
    );
  }

  Future<YouTubeResolvedLink> resolveLink(YouTubeTrackInfo info) async {
    final response = await _get(
      Uri.tryParse(info.pageUrl),
      _timeout,
      accept: 'text/html,application/xhtml+xml',
      cookiesByHost: {},
    );
    if (response.statusCode != 200) {
      await response.stream.listen(null).cancel();
      throw YouTubeDownloadException(_statusMessage(response.statusCode));
    }
    const pageLimit = 1024 * 1024;
    final buffer = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(_timeout)) {
      if (buffer.length + chunk.length > pageLimit) {
        throw const YouTubeDownloadException(
          'The download page was too large.',
        );
      }
      buffer.add(chunk);
    }
    final html = utf8.decode(buffer.takeBytes(), allowMalformed: true);
    final href = _downloadHref(html);
    if (href == null) {
      throw const YouTubeDownloadException(
        'The download page did not offer a download link. Try again.',
      );
    }
    final uri = Uri.tryParse(href);
    if (!_isHttps(uri)) {
      throw const YouTubeDownloadException('The download link was not secure.');
    }
    final countdown = RegExp(r'\bdownloadTimeout\s*=\s*(\d+)').firstMatch(html);
    final seconds = (int.tryParse(countdown?.group(1) ?? '') ?? 5).clamp(0, 15);
    return YouTubeResolvedLink(
      url: uri!,
      pageUrl: info.pageUrl,
      wait: Duration(seconds: seconds),
      expectedBytes: info.sizeBytes,
    );
  }

  Future<void> download(
    YouTubeResolvedLink link,
    File target, {
    void Function(double? fraction)? onProgress,
  }) async {
    final response = await _get(
      link.url,
      _timeout,
      accept: 'audio/*,*/*',
      referer: link.pageUrl,
    );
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
        'The download link expired. Try again.',
      );
    }

    final contentLength = response.contentLength;
    final total = contentLength ?? link.expectedBytes;
    final file = await target.open(mode: FileMode.write);
    var received = 0;
    double? fraction;
    try {
      await for (final chunk in response.stream.timeout(_timeout)) {
        await file.writeFrom(chunk);
        received += chunk.length;
        fraction = total == null || total <= 0
            ? null
            : (received / total).clamp(0.0, 1.0);
        onProgress?.call(fraction);
      }
    } finally {
      await file.close();
    }
    if (received == 0) {
      throw const YouTubeDownloadException('The audio download was empty.');
    }
    if (contentLength != null && received < contentLength) {
      throw const YouTubeDownloadException(
        'The audio download ended early. Try again.',
      );
    }
    if (fraction != 1.0) onProgress?.call(1.0);
  }

  Future<({Uint8List bytes, String extension})?> thumbnail(
    YouTubeTrackInfo info,
  ) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{6,}$').hasMatch(info.videoId)) return null;
    final url = Uri.https('i.ytimg.com', '/vi/${info.videoId}/hqdefault.jpg');
    const timeout = Duration(seconds: 15);
    try {
      final response = await _get(url, timeout, accept: 'image/jpeg');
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

  Future<http.StreamedResponse> _get(
    Uri? url,
    Duration timeout, {
    required String accept,
    String? referer,
    Map<String, Map<String, String>>? cookiesByHost,
  }) async {
    final originalHost = url?.host;
    for (var redirects = 0; redirects <= 5; redirects++) {
      if (!_isHttps(url)) break;
      final request = http.Request('GET', url!)
        ..followRedirects = false
        ..headers['user-agent'] = _browserUserAgent
        ..headers['accept'] = accept;
      if (referer != null && url.host == originalHost) {
        request.headers['referer'] = referer;
      }
      final jar = cookiesByHost?.putIfAbsent(url.host, () => {});
      if (jar != null && jar.isNotEmpty) {
        request.headers['cookie'] = jar.entries
            .map((entry) => '${entry.key}=${entry.value}')
            .join('; ');
      }
      final response = await _client.send(request).timeout(timeout);
      if (jar != null) {
        _absorbCookies(jar, response.headers['set-cookie']);
      }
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

void _absorbCookies(Map<String, String> jar, String? raw) {
  if (raw == null) return;
  // The HTTP client folds Set-Cookie headers. Commas inside Expires stay intact.
  for (final value in raw.split(RegExp(r',(?=\s*[A-Za-z0-9_-]+=)'))) {
    try {
      final cookie = Cookie.fromSetCookieValue(value.trim());
      if (cookie.value.isEmpty ||
          (cookie.maxAge != null
              ? cookie.maxAge! <= 0
              : cookie.expires?.isBefore(DateTime.now()) ?? false)) {
        jar.remove(cookie.name);
      } else {
        jar[cookie.name] = cookie.value;
      }
    } on FormatException {
      // Skip malformed cookies while continuing the page request.
    }
  }
}

String? _downloadHref(String html) {
  final anchors = RegExp(
    r"""<a\b(?:[^"'<>]|"[^"]*"|'[^']*')*>""",
    caseSensitive: false,
  );
  final attribute = RegExp(
    r"""\s+([^\s="'<>]+)\s*=\s*(?:"([^"]*)"|'([^']*)')""",
  );
  for (final anchor in anchors.allMatches(html)) {
    final attributes = {
      for (final match in attribute.allMatches(anchor.group(0)!))
        match.group(1)!.toLowerCase(): (match.group(2) ?? match.group(3))!,
    };
    if (attributes['id'] != 'download-url') continue;
    final href = (attributes['download-href'] ?? attributes['href'])
        ?.replaceAll('&amp;', '&')
        .trim();
    return href == null || href.isEmpty || href == '#' ? null : href;
  }
  return null;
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
