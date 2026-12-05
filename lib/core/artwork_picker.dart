import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';

import 'artwork_format.dart';
import 'constants.dart';

Future<({Uint8List bytes, String extension})?> pickArtwork() async {
  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: const ['jpg', 'jpeg', 'png'],
  );
  if (file == null) return null;
  if ((file.lengthSync() ?? 0) > artworkLimit) {
    throw const FormatException('Choose a cover up to 5 MB.');
  }
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in file.readAsByteStream()) {
    if (bytes.length + chunk.length > artworkLimit) {
      throw const FormatException('Choose a cover up to 5 MB.');
    }
    bytes.add(chunk);
  }
  final data = bytes.takeBytes();
  final extension = artworkExtension(data);
  if (extension == null) {
    throw const FormatException('Choose a valid JPG or PNG.');
  }
  final codec = await ui.instantiateImageCodec(
    data,
    targetWidth: 96,
    targetHeight: 96,
    allowUpscaling: false,
  );
  try {
    (await codec.getNextFrame()).image.dispose();
  } finally {
    codec.dispose();
  }
  return (bytes: data, extension: extension);
}
