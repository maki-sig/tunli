import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Encodes tightly packed, 8-bit straight RGBA pixels as a PNG.
Uint8List encodeRgbaPng(
  Uint8List rgba, {
  required int width,
  required int height,
}) {
  const maxDimension = 0x7fffffff;
  if (width <= 0 ||
      height <= 0 ||
      width > maxDimension ||
      height > maxDimension ||
      rgba.length != width * height * 4) {
    throw ArgumentError('PNG dimensions must match the RGBA buffer.');
  }

  final rowLength = width * 4;
  final scanlines = Uint8List((rowLength + 1) * height);
  for (var row = 0; row < height; row++) {
    // The initial zero in each scanline selects PNG filter type None.
    final start = row * (rowLength + 1) + 1;
    scanlines.setRange(start, start + rowLength, rgba, row * rowLength);
  }

  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 6); // RGBA
  final png = BytesBuilder(copy: false)
    ..add(const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  _addChunk(png, 'IHDR', header.buffer.asUint8List());
  _addChunk(png, 'IDAT', ZLibEncoder().convert(scanlines));
  _addChunk(png, 'IEND', const []);
  return png.takeBytes();
}

void _addChunk(BytesBuilder png, String name, List<int> data) {
  final type = ascii.encode(name);
  var crc = 0xffffffff;
  for (final bytes in [type, data]) {
    for (final byte in bytes) {
      crc = (crc >>> 8) ^ _crcTable[(crc ^ byte) & 0xff];
    }
  }
  final length = ByteData(4)..setUint32(0, data.length);
  final checksum = ByteData(4)..setUint32(0, crc ^ 0xffffffff);
  png
    ..add(length.buffer.asUint8List())
    ..add(type)
    ..add(data)
    ..add(checksum.buffer.asUint8List());
}

final _crcTable = List<int>.generate(256, (value) {
  var crc = value;
  for (var bit = 0; bit < 8; bit++) {
    crc = (crc >>> 1) ^ ((crc & 1) == 0 ? 0 : 0xedb88320);
  }
  return crc;
}, growable: false);
