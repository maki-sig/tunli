import 'dart:typed_data';

import 'constants.dart';

String? artworkExtension(Uint8List bytes) {
  if (bytes.length > artworkLimit || bytes.length < 8) return null;
  if (bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff) return 'jpg';
  const png = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
  return png.asMap().entries.every((byte) => bytes[byte.key] == byte.value)
      ? 'png'
      : null;
}
