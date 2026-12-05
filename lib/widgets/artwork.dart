import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

class Artwork extends StatelessWidget {
  const Artwork({
    super.key,
    required this.label,
    required this.size,
    this.path,
    this.bytes,
  });

  final String label;
  final double size;
  final String? path;
  final Uint8List? bytes;

  @override
  Widget build(BuildContext context) {
    final hash = label.codeUnits.fold(
      0,
      (value, code) => (31 * value + code) % 997,
    );
    final palette = context.palette;
    final base = (7 + hash % 10) / 255;
    final lift = base + (10 + hash % 8) / 255;
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(palette.raised, palette.primary, lift)!,
            Color.lerp(palette.raised, palette.primary, base)!,
          ],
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
                  errorBuilder: (_, _, _) => fallback,
                )
              : file == null
              ? fallback
              : Image.file(
                  File(file),
                  fit: BoxFit.cover,
                  cacheWidth: cacheWidth,
                  errorBuilder: (_, _, _) => fallback,
                ),
        ),
      ),
    );
  }
}
