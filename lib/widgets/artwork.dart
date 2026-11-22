import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

class Artwork extends StatelessWidget {
  const Artwork({
    super.key,
    required this.label,
    required this.size,
    this.path,
  });

  final String label;
  final double size;
  final String? path;

  @override
  Widget build(BuildContext context) {
    final hash = label.codeUnits.fold(
      0,
      (value, code) => (31 * value + code) % 997,
    );
    final gray = 29 + hash % 14;
    final letters = label
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .take(2)
        .map((word) => word.characters.first.toUpperCase())
        .join();
    final fallback = ColoredBox(
      color: Color.fromARGB(255, gray, gray, gray),
      child: Center(
        child: Text(
          letters.isEmpty ? '♪' : letters,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            color: AppColors.muted,
            fontSize: size * .27,
            fontWeight: FontWeight.w600,
            letterSpacing: size * .025,
          ),
        ),
      ),
    );
    final file = path;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: AppRadius.standard,
        child: SizedBox.square(
          dimension: size,
          child: file == null
              ? fallback
              : Image.file(
                  File(file),
                  fit: BoxFit.cover,
                  cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                      .ceil(),
                  errorBuilder: (_, _, _) => fallback,
                ),
        ),
      ),
    );
  }
}
