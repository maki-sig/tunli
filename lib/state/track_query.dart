import '../models/track.dart';
import '../models/track_filter.dart';
import '../models/track_group.dart';

int compareLabels(String a, String b) =>
    a.toLowerCase().compareTo(b.toLowerCase());

int _trackNumber(Track a, Track b) {
  final first = a.trackNumber;
  final second = b.trackNumber;
  if (first == null) return second == null ? 0 : 1;
  return second == null ? -1 : first.compareTo(second);
}

List<Track> queryTracks(List<Track> tracks, String query, TrackFilter filter) {
  final tokens = query.toLowerCase().trim().split(RegExp(r'\s+'));
  final genres = filter.genres
      .map((value) => value.toLowerCase().trim())
      .toSet();
  final artists = filter.artists
      .map((value) => value.toLowerCase().trim())
      .toSet();
  return tracks
      .where(
        (track) =>
            tokens.every(track.searchHaystack.contains) &&
            (genres.isEmpty || genres.contains(track.genre.toLowerCase())) &&
            (artists.isEmpty || artists.contains(track.artist.toLowerCase())) &&
            (!filter.favoritesOnly || track.favorite),
      )
      .toList()
    ..sort((a, b) {
      final title = compareLabels(a.title, b.title);
      final artist = compareLabels(a.artist, b.artist);
      final album = compareLabels(a.album, b.album);
      final comparisons = switch (filter.sort) {
        TrackSort.title => [title, artist],
        TrackSort.artist => [artist, album, _trackNumber(a, b), title],
        TrackSort.album => [album, _trackNumber(a, b), title],
        TrackSort.added => [a.addedAt.compareTo(b.addedAt)],
        TrackSort.duration => [a.duration.compareTo(b.duration)],
      };
      final order = comparisons.firstWhere(
        (value) => value != 0,
        orElse: () => 0,
      );
      return order == 0
          ? a.id.compareTo(b.id)
          : (filter.descending ? -order : order);
    });
}

List<TrackGroup> groupTracks(List<Track> tracks, GroupKind kind) {
  final groups = <String, List<Track>>{};
  final names = <String, String>{};
  for (final track in tracks) {
    // Album names shared by multiple artists belong to the same group.
    final name = switch (kind) {
      GroupKind.artist => track.artist,
      GroupKind.album => track.album,
      GroupKind.genre => track.genre,
    };
    final key = name.toLowerCase();
    names.putIfAbsent(key, () => name);
    (groups[key] ??= []).add(track);
  }
  return [
    for (final entry in groups.entries)
      TrackGroup(kind, names[entry.key]!, entry.value),
  ]..sort((a, b) => compareLabels(a.name, b.name));
}
