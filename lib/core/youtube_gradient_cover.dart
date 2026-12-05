import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/painting.dart' show HSLColor;

const _sampleSize = 32;
const _coverSize = 300;

/// Builds a deterministic gradient PNG from a YouTube video ID and thumbnail.
Future<Uint8List?> generateYouTubeGradientCover(
  String videoId, {
  Uint8List? thumbnail,
}) async {
  final pixels = thumbnail == null ? null : await _decodeThumbnail(thumbnail);
  final palette = pixels == null ? <ui.Color>[] : _thumbnailPalette(pixels);
  final seed = BytesBuilder(copy: false)
    ..add(utf8.encode('tunli-youtube-gradient-v1\u0000$videoId\u0000'));
  if (pixels != null && palette.isNotEmpty) seed.add(pixels);
  final hash = sha256.convert(seed.takeBytes()).bytes;

  if (palette.isEmpty) {
    final hue = ((hash[2] << 8) | hash[3]) * 360 / 65536;
    palette.addAll([
      HSLColor.fromAHSL(1, hue, .58, .34).toColor(),
      HSLColor.fromAHSL(1, (hue + 35) % 360, .62, .63).toColor(),
      HSLColor.fromAHSL(1, (hue + 320) % 360, .49, .48).toColor(),
    ]);
  } else if (palette.length < 3) {
    final base = HSLColor.fromColor(palette.first);
    final lightness = base.lightness;
    for (final tone in [
      lightness * .55,
      .42 + lightness * .58,
      lightness < .5 ? .72 : .25,
    ]) {
      final color = base.withLightness(tone).toColor();
      if (!palette.contains(color)) palette.add(color);
      if (palette.length == 3) break;
    }
  }

  final rotation = ((hash[0] << 8) | hash[1]) * 2 * math.pi / 65536;
  try {
    return await _renderPng(palette, rotation);
  } catch (_) {
    // A failed cover should never prevent an audio import.
    return null;
  }
}

Future<Uint8List?> _decodeThumbnail(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: _sampleSize,
      targetHeight: _sampleSize,
    );
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        final data = await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        return data?.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  } catch (_) {
    return null;
  }
}

List<ui.Color> _thumbnailPalette(Uint8List pixels) {
  final buckets = <int, _ColorBucket>{};
  for (var offset = 0; offset < pixels.length; offset += 4) {
    if (pixels[offset + 3] < 128) continue;
    final red = pixels[offset];
    final green = pixels[offset + 1];
    final blue = pixels[offset + 2];
    final key = ((red >> 4) << 8) | ((green >> 4) << 4) | (blue >> 4);
    buckets.putIfAbsent(key, _ColorBucket.new).add(red, green, blue);
  }

  final ranked = buckets.entries.toList()
    ..sort((a, b) {
      final byCount = b.value.count.compareTo(a.value.count);
      return byCount == 0 ? a.key.compareTo(b.key) : byCount;
    });
  final palette = <ui.Color>[];
  for (final entry in ranked) {
    final color = entry.value.average;
    if (palette.every((selected) => _separated(color, selected))) {
      palette.add(color);
      if (palette.length == 5) break;
    }
  }
  return palette;
}

bool _separated(ui.Color first, ui.Color second) {
  final red = first.r - second.r;
  final green = first.g - second.g;
  final blue = first.b - second.b;
  return red * red + green * green + blue * blue >= .25 * .25;
}

class _ColorBucket {
  int count = 0;
  int _red = 0;
  int _green = 0;
  int _blue = 0;

  void add(int red, int green, int blue) {
    count++;
    _red += red;
    _green += green;
    _blue += blue;
  }

  ui.Color get average => ui.Color.fromARGB(
    255,
    (_red / count).round(),
    (_green / count).round(),
    (_blue / count).round(),
  );
}

Future<Uint8List?> _renderPng(List<ui.Color> palette, double rotation) async {
  const size = _coverSize * 1.0;
  const center = ui.Offset(size / 2, size / 2);
  const bounds = ui.Rect.fromLTWH(0, 0, size, size);
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawColor(palette.first, ui.BlendMode.src);

  for (var i = 1; i < palette.length; i++) {
    final angle = rotation + (i - 1) * 2 * math.pi / (palette.length - 1);
    final anchor =
        center + ui.Offset(math.cos(angle), math.sin(angle)) * (size * .32);
    final color = palette[i];
    final paint = ui.Paint()
      ..shader = ui.Gradient.radial(
        anchor,
        size * .7,
        [color, color.withAlpha(153), color.withAlpha(0)],
        const [0, .32, 1],
      );
    canvas.drawRect(bounds, paint);
  }

  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(_coverSize, _coverSize);
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      return png?.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}
