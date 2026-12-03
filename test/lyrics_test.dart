import 'package:flutter_test/flutter_test.dart';
import 'package:tunli/core/lyrics.dart';

void main() {
  test('normalizes LRC, applies offsets and sorts multiple tags stably', () {
    final lyrics = parseLyrics(
      '\uFEFF[ti:Title]\r\n[ar:Artist]\r\n'
      '[00:03.25][00:01.3] Second \r\n'
      '[00:01.300] Same time\r\n[00:00] First\r\n'
      '[00:04:125] Last\r\n[offset:500]',
    );
    expect(lyrics.synced, isTrue);
    expect(lyrics.lines.map((line) => line.time.inMilliseconds), [
      0,
      800,
      800,
      2750,
      3625,
    ]);
    expect(lyrics.lines.map((line) => line.text), [
      'First',
      'Second',
      'Same time',
      'Second',
      'Last',
    ]);
    expect(lyrics.activeIndex(const Duration(milliseconds: 800)), 2);
  });

  test(
    'negative offsets make lines later and seeking finds the active line',
    () {
      final lyrics = parseLyrics('[offset:-500]\n[00:01] A\n[00:02.4] B');
      expect(lyrics.lines.map((line) => line.time.inMilliseconds), [
        1500,
        2900,
      ]);
      expect(lyrics.activeIndex(const Duration(milliseconds: 1499)), -1);
      expect(lyrics.activeIndex(const Duration(milliseconds: 1500)), 0);
      expect(lyrics.activeIndex(const Duration(seconds: 2)), 0);
      expect(lyrics.activeIndex(const Duration(milliseconds: 2900)), 1);
      expect(lyrics.activeIndex(const Duration(minutes: 1)), 1);
    },
  );

  test('plain lyrics preserve line breaks and skip standalone tags', () {
    final lyrics = parseLyrics(
      '\r\n[ti:Demo]\rFirst verse\r\n\r\n  Next verse\r[00:90]\r\n',
    );
    expect(lyrics.synced, isFalse);
    expect(lyrics.lines.map((line) => line.text), [
      'First verse',
      '',
      '  Next verse',
    ]);
    expect(lyrics.lines.map((line) => line.time), everyElement(Duration.zero));
    expect(lyrics.activeIndex(Duration.zero), -1);
  });

  test(
    'empty, metadata-only and timestamp-only content has no display lines',
    () {
      for (final source in ['', '  \n', '[by:Author]\n[00:oops]', '[00:04]']) {
        expect(parseLyrics(source).lines, isEmpty);
      }
    },
  );
}
