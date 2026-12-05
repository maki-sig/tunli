import 'package:flutter_test/flutter_test.dart';
import 'package:tunli/models/track_filter.dart';
import 'package:tunli/models/track_group.dart';
import 'package:tunli/state/track_query.dart';

import 'support/fixtures.dart';

void main() {
  final first = testTrack(
    'a',
    title: 'Low Light',
    artist: 'Rina',
    number: 2,
    seconds: 79,
  );
  final second = testTrack(
    'b',
    title: 'Blue Hour',
    artist: 'Rina',
    number: 1,
    seconds: 90,
    favorite: true,
    addedDay: 2,
  );
  final third = testTrack(
    'c',
    title: 'Blue Hour',
    artist: 'Mira',
    genre: 'Jazz',
    album: 'First Takes',
    seconds: 0,
    favorite: true,
  );
  final tracks = [first, third, second];

  test(
    'tokens search across tag fields with normalized whitespace and cases',
    () {
      expect(
        queryTracks(tracks, '   BLUE   night electronic ', const TrackFilter()),
        [second],
      );
      expect(queryTracks(tracks, 'blue missing', const TrackFilter()), isEmpty);
      expect(queryTracks(tracks, '  ', const TrackFilter()), hasLength(3));
    },
  );

  test('genre, artist and favorites compose with OR within each selection', () {
    expect(
      queryTracks(
        tracks,
        'blue',
        const TrackFilter(
          genres: {'Electronic', 'Jazz'},
          artists: {' RINA ', 'Other'},
          favoritesOnly: true,
        ),
      ),
      [second],
    );
    expect(queryTracks(tracks, '', const TrackFilter(favoritesOnly: true)), [
      third,
      second,
    ]);
  });

  test('all sort choices, descending direction and stable ID tie-breaking', () {
    final expected = {
      TrackSort.title: [third, second, first],
      TrackSort.artist: [third, second, first],
      TrackSort.album: [third, second, first],
      TrackSort.added: [second, first, third],
      TrackSort.duration: [third, first, second],
    };
    for (final entry in expected.entries) {
      expect(
        queryTracks(tracks, '', TrackFilter(sort: entry.key)),
        entry.value,
      );
    }
    expect(
      queryTracks(
        tracks,
        '',
        const TrackFilter(sort: TrackSort.added, descending: false),
      ),
      [first, third, second],
    );
    expect(
      queryTracks(
        [testTrack('z', title: 'Same'), testTrack('a', title: 'same')],
        '',
        const TrackFilter(descending: true),
      ).map((track) => track.id),
      ['a', 'z'],
    );
  });

  test(
    'groups aggregate counts and known duration, including shared album names',
    () {
      final mixed = [
        ...tracks,
        testTrack('d', artist: 'Other', album: 'night forms', seconds: 2),
      ];
      final groups = groupTracks(mixed, GroupKind.album);
      expect(groups.map((group) => group.name), ['First Takes', 'Night Forms']);
      expect(groups.last.tracks, hasLength(3));
      expect(groups.last.duration, const Duration(seconds: 171));
      expect(groupTracks(tracks, GroupKind.artist).last.tracks, [
        first,
        second,
      ]);
      expect(groupTracks(tracks, GroupKind.genre).last.duration, Duration.zero);
    },
  );
}
