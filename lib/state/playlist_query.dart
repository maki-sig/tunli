import '../models/playlist.dart';
import 'track_query.dart';

enum PlaylistSort {
  name('Name'),
  updated('Recently updated'),
  tracks('Song count');

  const PlaylistSort(this.label);
  final String label;
}

class PlaylistFilter {
  const PlaylistFilter({
    this.sort = PlaylistSort.updated,
    this.descending = true,
    this.nonEmptyOnly = false,
  });

  final PlaylistSort sort;
  final bool descending, nonEmptyOnly;

  PlaylistFilter copyWith({
    PlaylistSort? sort,
    bool? descending,
    bool? nonEmptyOnly,
  }) => PlaylistFilter(
    sort: sort ?? this.sort,
    descending: descending ?? this.descending,
    nonEmptyOnly: nonEmptyOnly ?? this.nonEmptyOnly,
  );
}

List<Playlist> queryPlaylists(
  List<Playlist> playlists,
  String query,
  PlaylistFilter filter,
) {
  final needle = query.trim().toLowerCase();
  return playlists
      .where(
        (item) =>
            item.name.toLowerCase().contains(needle) &&
            (!filter.nonEmptyOnly || item.trackCount > 0),
      )
      .toList()
    ..sort((a, b) {
      if (a.isSystem != b.isSystem) return a.isSystem ? -1 : 1;
      final order = switch (filter.sort) {
        PlaylistSort.name => compareLabels(a.name, b.name),
        PlaylistSort.updated => a.updatedAt.compareTo(b.updatedAt),
        PlaylistSort.tracks => a.trackCount.compareTo(b.trackCount),
      };
      if (order != 0) return filter.descending ? -order : order;
      final byName = compareLabels(a.name, b.name);
      return byName == 0 ? a.id.compareTo(b.id) : byName;
    });
}
