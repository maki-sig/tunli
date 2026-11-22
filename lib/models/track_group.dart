import 'track.dart';

enum GroupKind {
  artist('Artist', 'Artists'),
  album('Album', 'Albums'),
  genre('Genre', 'Genres');

  const GroupKind(this.label, this.plural);
  final String label, plural;
}

class TrackGroup {
  TrackGroup(this.kind, this.name, List<Track> tracks)
    : tracks = List.unmodifiable(tracks),
      duration = tracks.fold(
        Duration.zero,
        (sum, track) => sum + track.duration,
      );

  final GroupKind kind;
  final String name;
  final List<Track> tracks;
  final Duration duration;
}
