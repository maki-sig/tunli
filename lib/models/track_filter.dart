enum TrackSort {
  title('Title'),
  artist('Artist'),
  album('Album'),
  added('Recently added'),
  duration('Duration');

  const TrackSort(this.label);
  final String label;
}

class TrackFilter {
  const TrackFilter({
    this.genres = const {},
    this.artists = const {},
    this.favoritesOnly = false,
    this.sort = TrackSort.title,
    bool? descending,
  }) : descending = descending ?? (sort == TrackSort.added);

  final Set<String> genres, artists;
  final bool favoritesOnly, descending;
  final TrackSort sort;

  int get activeCount =>
      genres.length + artists.length + (favoritesOnly ? 1 : 0);

  TrackFilter copyWith({
    Set<String>? genres,
    Set<String>? artists,
    bool? favoritesOnly,
    TrackSort? sort,
    bool? descending,
  }) => TrackFilter(
    genres: genres ?? this.genres,
    artists: artists ?? this.artists,
    favoritesOnly: favoritesOnly ?? this.favoritesOnly,
    sort: sort ?? this.sort,
    descending: descending ?? (sort == null ? this.descending : null),
  );
}
