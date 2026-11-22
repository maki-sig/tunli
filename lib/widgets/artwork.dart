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
    final base = 28 + hash % 10;
    final lift = base + 10 + hash % 8;
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.fromARGB(255, lift, lift, lift),
            Color.fromARGB(255, base, base, base),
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
