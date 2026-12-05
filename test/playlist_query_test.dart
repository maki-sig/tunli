import 'package:flutter_test/flutter_test.dart';
import 'package:tunli/models/playlist.dart';
import 'package:tunli/state/playlist_query.dart';

void main() {
  final old = DateTime.utc(2025);
  final recent = DateTime.utc(2026);
  final favorites = Playlist.favorites(['favorite']);
  final mix = Playlist(
    id: 'mix',
    name: 'Mix',
    trackIds: ['a', 'b'],
    createdAt: old,
    updatedAt: old,
  );
  final drive = Playlist(
    id: 'drive',
    name: 'Drive',
    createdAt: recent,
    updatedAt: recent,
  );
  final all = [mix, favorites, drive];

  test('queries playlist names and membership without forcing Favorites into results', () {
    const filter = PlaylistFilter();
    expect(queryPlaylists(all, ' mIX ', filter), [mix]);
    expect(queryPlaylists(all, '', filter.copyWith(nonEmptyOnly: true)), [
      favorites,
      mix,
    ]);
    expect(
      queryPlaylists(
        [Playlist.favorites([])],
        '',
        filter.copyWith(nonEmptyOnly: true),
      ),
      isEmpty,
    );
  });

  test('sorts by updated time, name or count while pinning Favorites', () {
    const filter = PlaylistFilter();
    expect(queryPlaylists(all, '', filter), [favorites, drive, mix]);
    expect(queryPlaylists(all, '', filter.copyWith(sort: PlaylistSort.name)), [
      favorites,
      mix,
      drive,
    ]);
    expect(
      queryPlaylists(all, '', filter.copyWith(sort: PlaylistSort.tracks)),
      [favorites, mix, drive],
    );
    expect(
      queryPlaylists(
        all,
        '',
        filter.copyWith(sort: PlaylistSort.tracks, descending: false),
      ),
      [favorites, drive, mix],
    );
    expect(all, [mix, favorites, drive]);
  });
}
