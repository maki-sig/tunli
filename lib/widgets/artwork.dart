import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

class Artwork extends StatelessWidget {
  const Artwork({
    super.key,
    required this.label,
    required this.size,
    this.path,
    this.bytes,
    this.seedKey,
  });

  final String label;
  final double size;
  final String? path;
  final Uint8List? bytes;
  final String? seedKey;

  List<Color> _fallbackColors(AppPalette palette) {
    final seed = seedKey;
    if (seed != null) {
      final hash = sha256.convert(utf8.encode(seed)).bytes;
      final hue = ((hash[0] << 8) | hash[1]) * 360 / 65536;
      final offset = 24 + hash[2] % 49;
      final highlight = HSLColor.fromAHSL(1, hue, .55, .58).toColor();
      final shadow = HSLColor.fromAHSL(
        1,
        (hue + offset) % 360,
        .46,
        .36,
      ).toColor();
      return [
        Color.lerp(palette.raised, highlight, .68)!,
        Color.lerp(palette.raised, shadow, .52)!,
      ];
    }

    final hash = label.codeUnits.fold(
      0,
      (value, code) => (31 * value + code) % 997,
    );
    final base = (7 + hash % 10) / 255;
    final lift = base + (10 + hash % 8) / 255;
    return [
      Color.lerp(palette.raised, palette.primary, lift)!,
      Color.lerp(palette.raised, palette.primary, base)!,
    ];
  }

  @override
  Widget build(BuildContext context) {
    Widget fallback() => DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: _fallbackColors(context.palette),
        ),
      ),
    );
    final file = path;
    final data = bytes;
    final cacheWidth = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: AppRadius.standard,
        child: SizedBox.square(
          dimension: size,
          child: data != null
              ? Image.memory(
                  data,
                  fit: BoxFit.cover,
                  cacheWidth: cacheWidth,
                  errorBuilder: (_, _, _) => fallback(),
                )
              : file == null
              ? fallback()
              : Image.file(
                  File(file),
                  fit: BoxFit.cover,
                  cacheWidth: cacheWidth,
                  errorBuilder: (_, _, _) => fallback(),
                ),
        ),
      ),
    );
  }
}
