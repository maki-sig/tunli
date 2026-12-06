import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:tunli/core/artwork_format.dart';
import 'package:tunli/core/png_encoder.dart';
import 'package:tunli/core/youtube_gradient_cover.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PNG encoder writes standard rows with straight RGBA bytes', () {
    final pixels = Uint8List.fromList([
      255,
      0,
      0,
      255,
      0,
      255,
      0,
      128,
      0,
      0,
      255,
      64,
      255,
      255,
      255,
      0,
    ]);
    final png = encodeRgbaPng(pixels, width: 2, height: 2);
    final header = ByteData.sublistView(png);
    expect(artworkExtension(png), 'png');
    expect(ascii.decode(png.sublist(12, 16)), 'IHDR');
    expect(header.getUint32(16), 2);
    expect(header.getUint32(20), 2);
    expect(png.sublist(24, 29), [8, 6, 0, 0, 0]);

    final dataLength = header.getUint32(33);
    expect(ascii.decode(png.sublist(37, 41)), 'IDAT');
    final scanlines = ZLibDecoder().convert(png.sublist(41, 41 + dataLength));
    expect(scanlines, [0, ...pixels.take(8), 0, ...pixels.skip(8)]);
    expect(ascii.decode(png.sublist(png.length - 8, png.length - 4)), 'IEND');
    expect(header.getUint32(png.length - 4), 0xae426082);
    expect(
      () => encodeRgbaPng(pixels, width: 1, height: 2),
      throwsArgumentError,
    );
  });

  test('generates a stable square PNG with a video-seeded layout', () async {
    final thumbnail = await _thumbnail([
      const ui.Color(0xffd72d30),
      const ui.Color(0xff284cd9),
      const ui.Color(0xff1cb055),
    ]);
    final cover = (await generateYouTubeGradientCover(
      'first-video',
      thumbnail: thumbnail,
    ))!;
    expect(artworkExtension(cover), 'png');
    expect(
      await generateYouTubeGradientCover('first-video', thumbnail: thumbnail),
      cover,
    );
    expect(
      await generateYouTubeGradientCover('other-video', thumbnail: thumbnail),
      isNot(equals(cover)),
    );
    final pixels = await _readCover(cover);
    expect(pixels.length, 300 * 300 * 4);
  });

  test(
    'blends distinct thumbnail colors without sharp tile boundaries',
    () async {
      final thumbnail = await _thumbnail([
        const ui.Color(0xffd72d30),
        const ui.Color(0xff284cd9),
        const ui.Color(0xff1cb055),
      ]);
      final cover = (await generateYouTubeGradientCover(
        'color-test',
        thumbnail: thumbnail,
      ))!;
      final pixels = await _readCover(cover);

      final dominantChannels = <int>{};
      var opaquePixels = 0;
      var largestStep = 0;
      for (var y = 0; y < 300; y++) {
        for (var x = 0; x < 300; x++) {
          final offset = (y * 300 + x) * 4;
          if (pixels[offset + 3] == 255) opaquePixels++;
          for (var channel = 0; channel < 3; channel++) {
            final value = pixels[offset + channel];
            if (value > pixels[offset + (channel + 1) % 3] + 40 &&
                value > pixels[offset + (channel + 2) % 3] + 40) {
              dominantChannels.add(channel);
            }
            if (x + 1 < 300) {
              final step = (value - pixels[offset + 4 + channel]).abs();
              if (step > largestStep) largestStep = step;
            }
            if (y + 1 < 300) {
              final step = (value - pixels[offset + 1200 + channel]).abs();
              if (step > largestStep) largestStep = step;
            }
          }
        }
      }
      expect(dominantChannels, {0, 1, 2});
      expect(opaquePixels, 300 * 300);
      expect(largestStep, lessThan(8));
    },
  );

  test(
    'a monochrome thumbnail yields tonal variation in its own color',
    () async {
      final cover = (await generateYouTubeGradientCover(
        'monochrome',
        thumbnail: await _thumbnail([const ui.Color(0xff2069b0)]),
      ))!;
      final pixels = await _readCover(cover);
      final blueLevels = <int>{};
      var allBlue = true;
      for (var offset = 0; offset < pixels.length; offset += 4) {
        final blue = pixels[offset + 2];
        allBlue &= blue > pixels[offset] && blue > pixels[offset + 1];
        blueLevels.add(blue);
      }
      expect(allBlue, isTrue);
      expect(blueLevels.length, greaterThan(20));
    },
  );

  test(
    'missing, corrupt and transparent thumbnails use the same fallback',
    () async {
      final absent = (await generateYouTubeGradientCover('fallback-video'))!;
      final invalid = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);
      final transparent = await _thumbnail([const ui.Color(0x00ff0000)]);
      expect(artworkExtension(absent), 'png');
      for (final thumbnail in [invalid, transparent]) {
        expect(
          await generateYouTubeGradientCover(
            'fallback-video',
            thumbnail: thumbnail,
          ),
          absent,
        );
      }
      expect(
        await generateYouTubeGradientCover('another-fallback'),
        isNot(equals(absent)),
      );
    },
  );
}

Future<Uint8List> _thumbnail(List<ui.Color> colors) async {
  const size = 32;
  final pixels = Uint8List(size * size * 4);
  var offset = 0;
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final color = colors[x * colors.length ~/ size].toARGB32();
      pixels[offset++] = (color >>> 16) & 0xff;
      pixels[offset++] = (color >>> 8) & 0xff;
      pixels[offset++] = color & 0xff;
      pixels[offset++] = color >>> 24;
    }
  }
  return encodeRgbaPng(pixels, width: size, height: size);
}

Future<Uint8List> _readCover(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      expect(image.width, 300);
      expect(image.height, 300);
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      ))!;
      return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}
