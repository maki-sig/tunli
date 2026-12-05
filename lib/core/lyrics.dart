class LyricLine {
  const LyricLine({required this.time, required this.text});

  final Duration time;
  final String text;
}

class Lyrics {
  const Lyrics({required this.lines, required this.synced});

  final List<LyricLine> lines;
  final bool synced;

  int activeIndex(Duration position) {
    if (!synced) return -1;
    var start = 0;
    var end = lines.length;
    while (start < end) {
      final middle = (start + end) ~/ 2;
      if (lines[middle].time <= position) {
        start = middle + 1;
      } else {
        end = middle;
      }
    }
    return start - 1;
  }
}

final _timestamp = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
final _offset = RegExp(r'^\[offset:\s*([+-]?\d+)\s*\]$', caseSensitive: false);
final _metadata = RegExp(
  r'^(?:\[[a-z][a-z0-9_-]*:[^\]\n]*\]\s*)+$',
  caseSensitive: false,
);
final _timingTag = RegExp(r'\[\d+:[^\]\n]*\]');

String _withoutBom(String source) =>
    source.startsWith('\uFEFF') ? source.substring(1) : source;

final _lineEnding = RegExp(r'\r\n|\r|\n');

List<String> _lrcRows(String source) => _withoutBom(source).split(_lineEnding);

int _readOffset(Iterable<String> rows) {
  var offset = 0;
  for (final row in rows) {
    final match = _offset.firstMatch(row.trim());
    if (match != null) offset = int.tryParse(match[1]!) ?? 0;
  }
  return offset;
}

int readLrcOffset(String source) => _readOffset(_lrcRows(source));

String applyLrcOffset(String source, int offsetMs) {
  final content = _withoutBom(source);
  final bom = source.startsWith('\uFEFF') ? '\uFEFF' : '';
  final lineEnding = _lineEnding.firstMatch(content)?.group(0) ?? '\n';
  final offsetTag = RegExp(r'^\[offset:[^\]\r\n]*\]$', caseSensitive: false);
  final rows = RegExp(r'[^\r\n]*(?:\r\n|\r|\n|$)').allMatches(content);
  final result = StringBuffer(bom);
  if (offsetMs != 0) result.write('[offset:$offsetMs]$lineEnding');
  for (final match in rows) {
    final row = match.group(0)!;
    if (!offsetTag.hasMatch(row.trim())) result.write(row);
  }
  return result.toString();
}

Lyrics parseLyrics(String source) {
  final rows = _lrcRows(source);
  // LRC offsets move positive values earlier relative to playback.
  final offset = _readOffset(rows);

  final timed = <({LyricLine line, int order})>[];
  final plain = <LyricLine>[];
  var synced = false;
  for (final row in rows) {
    final trimmed = row.trim();
    if (_metadata.hasMatch(trimmed)) continue;
    final tags = _timestamp.allMatches(trimmed);
    final untagged = row.replaceAll(_timingTag, '');
    final text = untagged.trim();
    for (final tag in tags) {
      final seconds = int.parse(tag[2]!);
      if (seconds >= 60) continue;
      synced = true;
      if (text.isEmpty) continue;
      final fraction = int.parse((tag[3] ?? '').padRight(3, '0'));
      final milliseconds =
          (int.parse(tag[1]!) * 60 + seconds) * 1000 + fraction;
      final adjusted = (milliseconds - offset.clamp(-0x7fffffff, 0x7fffffff))
          .clamp(0, 0xffffffff);
      timed.add((
        line: LyricLine(
          time: Duration(milliseconds: adjusted),
          text: text,
        ),
        order: timed.length,
      ));
    }
    if (text.isNotEmpty || (trimmed.isEmpty && plain.isNotEmpty)) {
      plain.add(
        LyricLine(time: Duration.zero, text: text.isEmpty ? text : untagged),
      );
    }
  }
  if (synced) {
    timed.sort((a, b) {
      final byTime = a.line.time.compareTo(b.line.time);
      return byTime == 0 ? a.order.compareTo(b.order) : byTime;
    });
    return Lyrics(
      lines: List.unmodifiable(timed.map((entry) => entry.line)),
      synced: true,
    );
  }
  while (plain.isNotEmpty && plain.last.text.isEmpty) {
    plain.removeLast();
  }
  return Lyrics(lines: List.unmodifiable(plain), synced: false);
}
