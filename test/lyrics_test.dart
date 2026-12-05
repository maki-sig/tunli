import 'package:flutter_test/flutter_test.dart';
import 'package:tunli/core/lyrics.dart';
import 'package:tunli/state/player_lyrics_session.dart';

import 'support/fixtures.dart';

void main() {
  test('player lyrics reuse an attachment and reset when it changes', () async {
    final session = PlayerLyricsSession();
    final track = testTrack('a', lyricsPath: 'first.lrc');
    final first = session.forTrack(track)
      ..showLyrics = true
      ..followActive = false
      ..scrollOffset = 440;
    var reads = 0;
    final initial = parseLyrics('[00:10] First');
    Future<Lyrics?> read() async {
      reads++;
      return initial;
    }

    await Future.wait([first.load(read), first.load(read)]);
    expect(await session.forTrack(track).load(read), same(initial));
    expect(reads, 1);

    final edited = track.copyWith(lyricsPath: 'edited.lrc');
    session.updateTrack(edited);
    final replacement = session.forTrack(edited);
    expect(replacement.showLyrics, isTrue);
    expect(replacement.followActive, isTrue);
    expect(replacement.scrollOffset, 0);
    final updated = parseLyrics('[00:10] Updated');
    expect(await replacement.load(() async => updated), same(updated));

    session.updateTrack(testTrack('b'));
    final returned = session.forTrack(edited);
    expect(returned.showLyrics, isFalse);
    expect(returned.scrollOffset, 0);

    returned.showLyrics = true;
    session.updateTrack(null);
    expect(session.forTrack(edited).showLyrics, isFalse);
  });

  test('rewrites only LRC offset tags and preserves BOM and line endings', () {
    const source =
        '\uFEFF[ti:Demo]\r\n[offset:+250]\r\n'
        '[00:01][00:03] First\r\n [OFFSET:-500] \r\n[00:06.20] Last\r\n';
    const rest = '[ti:Demo]\r\n[00:01][00:03] First\r\n[00:06.20] Last\r\n';
    expect(readLrcOffset(source), -500);
    expect(applyLrcOffset(source, 500), '\uFEFF[offset:500]\r\n$rest');
    expect(applyLrcOffset(source, -1500), '\uFEFF[offset:-1500]\r\n$rest');
    expect(applyLrcOffset(source, 0), '\uFEFF$rest');
    expect(applyLrcOffset('[00:01] A', 500), '[offset:500]\n[00:01] A');
    expect(
      parseLyrics(applyLrcOffset(source, 500)).lines.first.time,
      const Duration(milliseconds: 500),
    );
    expect(
      parseLyrics(applyLrcOffset(source, -500)).lines.first.time,
      const Duration(milliseconds: 1500),
    );
  });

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
