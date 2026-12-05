import 'package:flutter_test/flutter_test.dart';
import 'package:tunli/models/track.dart';

import 'support/fixtures.dart';

void main() {
  test('track JSON round-trips paths, edited tags, duration and favorite', () {
    final track = testTrack(
      'light',
      number: 4,
      artPath: '/art/cover.png',
      lyricsPath: '/lyrics/track.lrc',
    ).copyWith(title: ' Low Light ', favorite: true);
    final copy = Track.fromJson(track.toJson());
    expect(copy.toJson(), track.toJson());
    expect(copy.searchHaystack, 'low light the signals night forms electronic');
  });

  test('filename provenance preserves all three JSON states', () {
    for (final value in <bool?>[null, true, false]) {
      final json = testTrack('labels', labelsFromFilename: value).toJson();
      expect(json.containsKey('labelsFromFilename'), value != null);
      expect(Track.fromJson(json).labelsFromFilename, value);
    }
  });

  test('copyWith edits and explicitly clears optional metadata', () {
    final original = testTrack(
      'old title',
      labelsFromFilename: true,
      artPath: '/art/cover.png',
      lyricsPath: '/lyrics/track.lrc',
    );
    expect(original.searchHaystack, contains('old title'));

    final edited = original.copyWith(
      title: ' New title ',
      artist: 'Atlas',
      album: 'Dusk',
      albumArtist: 'Various artists',
      genre: 'Jazz',
      year: 2024,
      trackNumber: 7,
      labelsFromFilename: false,
    );
    expect(edited.searchHaystack, 'new title atlas dusk jazz');
    expect(edited.albumArtist, 'Various artists');
    expect(edited.year, 2024);
    expect(edited.trackNumber, 7);
    expect(edited.labelsFromFilename, isFalse);
    expect(edited.copyWith().toJson(), edited.toJson());

    final cleared = edited.copyWith(
      clearAlbumArtist: true,
      clearYear: true,
      clearTrackNumber: true,
      clearArtPath: true,
      clearLyricsPath: true,
    );
    expect(cleared.albumArtist, isNull);
    expect(cleared.year, isNull);
    expect(cleared.trackNumber, isNull);
    expect(cleared.artPath, isNull);
    expect(cleared.lyricsPath, isNull);
    expect(cleared.labelsFromFilename, isFalse);
  });

  test('missing and blank tags use consistent fallbacks', () {
    final track = Track.fromJson({
      'id': 'a',
      'filePath': 'a.wav',
      'title': '  ',
      'durationMs': -2,
    });
    expect(track.title, 'Unknown title');
    expect(track.artist, 'Unknown artist');
    expect(track.album, 'Unknown album');
    expect(track.genre, 'Uncategorized');
    expect(track.duration, Duration.zero);
    expect(track.favorite, isFalse);
    expect(track.lyricsPath, isNull);
  });
}
