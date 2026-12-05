import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

final fixtureCover = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGOoqKgAAALUAWneSzH7AAAAAElFTkSuQmCC',
);

Future<File> writeTestWave(
  File file, {
  String? title,
  String? artist = 'Fixture Artist',
  int seconds = 2,
  int frequency = 440,
}) {
  const sampleRate = 16000;
  final samples = ByteData(sampleRate * seconds * 2);
  for (var offset = 0; offset < samples.lengthInBytes; offset += 2) {
    final wave = math.sin(math.pi * frequency * offset / sampleRate);
    samples.setInt16(offset, (wave * 2800).round(), Endian.little);
  }
  final contents = BytesBuilder()
    ..add(ascii.encode('WAVE'))
    ..add(
      _chunk('fmt ', [
        ..._number(1, 2),
        ..._number(1, 2),
        ..._number(sampleRate, 4),
        ..._number(sampleRate * 2, 4),
        ..._number(2, 2),
        ..._number(16, 2),
      ]),
    )
    ..add(_chunk('data', samples.buffer.asUint8List()));
  if (title != null) {
    final info = {
      'INAM': title,
      'IART': ?artist,
      'IPRD': 'Fixture Album',
      'IGNR': 'Test Genre',
      'ITRK': '2',
    };
    contents.add(
      _chunk('LIST', [
        ...ascii.encode('INFO'),
        for (final entry in info.entries)
          ..._chunk(entry.key, [...ascii.encode(entry.value), 0]),
      ]),
    );
    final back = _artFrame('image/jpeg', 4, [
      0xff,
      0xd8,
      0xff,
      0xe0,
      1,
      2,
      3,
      4,
    ]);
    final front = _artFrame('image/png', 3, fixtureCover);
    final length = back.length + front.length;
    contents.add(
      _chunk('ID3 ', [
        ...ascii.encode('ID3'),
        3,
        0,
        0,
        0,
        0,
        length >> 7,
        length & 0x7f,
        ...back,
        ...front,
      ]),
    );
  }
  return file.writeAsBytes(_chunk('RIFF', contents.takeBytes()));
}

List<int> _artFrame(String mime, int type, List<int> bytes) {
  final payload = [0, ...ascii.encode(mime), 0, type, 0, ...bytes];
  return [
    ...ascii.encode('APIC'),
    ..._number(payload.length, 4, Endian.big),
    0,
    0,
    ...payload,
  ];
}

List<int> _number(int number, int length, [Endian endian = Endian.little]) {
  final data = ByteData(length);
  if (length == 2) {
    data.setUint16(0, number, endian);
  } else {
    data.setUint32(0, number, endian);
  }
  return data.buffer.asUint8List();
}

List<int> _chunk(String tag, List<int> bytes) => [
  ...ascii.encode(tag),
  ..._number(bytes.length, 4),
  ...bytes,
  if (bytes.length.isOdd) 0,
];
