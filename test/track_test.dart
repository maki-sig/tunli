import 'package:flutter_test/flutter_test.dart';
import 'package:tunli/models/track.dart';

import 'support/fixtures.dart';

void main() {
  test('track JSON round-trips paths, edited tags, duration and favorite', () {
    final track = testTrack(
      'light',
      number: 4,
      artPath: '/art/cover.png',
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
  });
}
