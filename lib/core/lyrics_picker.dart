import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'constants.dart';

Future<({Uint8List bytes, String extension})?> pickLyrics() async {
  // Android providers can report .lrc files with an unknown MIME type.
  final file = defaultTargetPlatform == TargetPlatform.android
      ? await FilePicker.pickFile(type: FileType.any)
      : await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: ['lrc', 'txt'],
        );
  if (file == null) return null;

  final extension =
      (file.extension ?? p.extension(file.name).replaceFirst('.', ''))
          .toLowerCase();
  if (extension != 'lrc' && extension != 'txt') {
    throw const FormatException('Choose a .lrc or .txt lyrics file.');
  }
  const largeFile = FormatException('Choose a lyrics file up to 512 KB.');
  if ((file.lengthSync() ?? 0) > lyricsLimit) throw largeFile;

  final buffer = BytesBuilder(copy: false);
  await for (final chunk in file.readAsByteStream()) {
    if (buffer.length + chunk.length > lyricsLimit) throw largeFile;
    buffer.add(chunk);
  }
  final bytes = buffer.takeBytes();
  final text = utf8.decode(bytes, allowMalformed: true);
  if (text.trim().isEmpty) {
    throw const FormatException('That lyrics file is empty.');
  }
  return (bytes: bytes, extension: extension);
}
