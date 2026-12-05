import 'dart:math';

import 'package:flutter/foundation.dart';

import '../core/artwork_format.dart';
import '../data/library_store.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import 'library_controller.dart';

class PlaylistController extends ChangeNotifier {
  PlaylistController(this.store, this.library) {
    library.addTracksRemovedListener(removeTracks);
  }

  final LibraryStore store;
  final LibraryController library;
  final _random = Random.secure();
  final _byId = <String, Playlist>{};
  PlaylistCollection _collection = PlaylistCollection();
  Future<void> _pending = Future.value();
  int _revision = 0;
  int _coverSequence = 0;
  String? _warning;
  bool _disposed = false;

  List<Playlist> get playlists => _collection.playlists;
  PlaylistLayout get layout => _collection.layout;
  int get revision => _revision;
  Playlist get favorites => Playlist.favorites([
    for (final track in library.tracks)
      if (track.favorite) track.id,
  ]);

  List<Playlist> get displayedPlaylists => [favorites, ...playlists];

  Playlist? byId(String id) =>
      id == Playlist.favoritesId ? favorites : _byId[id];

  List<Track> tracksOf(Playlist playlist) => [
    for (final id in playlist.trackIds) ?library.byId(id),
  ];

  Future<void> load() => _serialize(() async {
    final PlaylistCollection loaded;
    try {
      loaded = await store.loadPlaylists();
    } catch (_) {
      _replace(PlaylistCollection());
      reportWarning('The saved playlists could not be read.');
      return;
    }
    final seen = <String>{};
    final repaired = <Playlist>[];
    var changed = false;
    for (final playlist in loaded.playlists) {
      if (playlist.isSystem ||
          playlist.id == Playlist.favoritesId ||
          !seen.add(playlist.id)) {
        changed = true;
        continue;
      }
      if (library.tracks.isEmpty) {
        repaired.add(playlist);
        continue;
      }
      final ids = playlist.trackIds
          .where((id) => library.byId(id) != null)
          .toList();
      if (ids.length == playlist.trackCount) {
        repaired.add(playlist);
      } else {
        changed = true;
        repaired.add(playlist.copyWith(trackIds: ids));
      }
    }
    final next = changed ? loaded.copyWith(playlists: repaired) : loaded;
    if (changed) {
      try {
        await store.savePlaylists(next);
      } catch (_) {
        reportWarning('The repaired playlists could not be saved.');
      }
    }
    _replace(next);
  });

  Future<void> setLayout(PlaylistLayout layout) => _serialize(() async {
    if (_collection.layout == layout) return;
    final next = _collection.copyWith(layout: layout);
    try {
      await store.savePlaylists(next);
    } catch (_) {
      reportWarning('The playlist layout could not be saved.');
      return;
    }
    _replace(next);
  });

  Future<Playlist> createPlaylist({
    required String name,
    Uint8List? coverBytes,
    String? coverExtension,
  }) => _serialize(() async {
    final label = _name(name);
    final now = DateTime.now().toUtc();
    final id =
        '${now.microsecondsSinceEpoch}_${_random.nextInt(1 << 30).toRadixString(36)}';
    final cover = await _writeCover(id, coverBytes, coverExtension);
    final playlist = Playlist(
      id: id,
      name: label,
      coverPath: cover,
      createdAt: now,
      updatedAt: now,
    );
    await _commit([playlist, ...playlists], newCover: cover);
    return playlist;
  });

  Future<void> updatePlaylist(
    String id, {
    required String name,
    Uint8List? newCoverBytes,
    String? newCoverExtension,
    bool removeCover = false,
  }) {
    if (id == Playlist.favoritesId) return Future.value();
    return _serialize(() async {
      final label = _name(name);
      final old = _byId[id];
      if (old == null) return;
      final cover = await _writeCover(id, newCoverBytes, newCoverExtension);
      final updated = old.copyWith(
        name: label,
        coverPath: cover,
        clearCover: removeCover && cover == null,
        updatedAt: DateTime.now().toUtc(),
      );
      await _commit(_withUpdated(updated), newCover: cover);
      if (old.coverPath != updated.coverPath) await _deleteCover(old.coverPath);
    });
  }

  Future<void> deletePlaylist(String id) {
    if (id == Playlist.favoritesId) return Future.value();
    return _serialize(() async {
      final old = _byId[id];
      if (old == null) return;
      await _commit(playlists.where((playlist) => playlist.id != id).toList());
      await _deleteCover(old.coverPath);
    });
  }

  Future<void> addTracks(String id, Iterable<String> trackIds) {
    if (id == Playlist.favoritesId) return Future.value();
    final requested = trackIds.toSet();
    return _serialize(() async {
      final playlist = _byId[id];
      if (playlist == null) return;
      final existing = playlist.trackIds.toSet();
      final added = [
        for (final track in library.tracks)
          if (requested.contains(track.id) && !existing.contains(track.id))
            track.id,
      ];
      if (added.isEmpty) return;
      await _commit(
        _withUpdated(
          playlist.copyWith(
            trackIds: [...playlist.trackIds, ...added],
            updatedAt: DateTime.now().toUtc(),
          ),
        ),
      );
    });
  }

  Future<void> removeTrack(String id, String trackId) =>
      removePlaylistTracks(id, [trackId]);

  Future<void> removePlaylistTracks(String id, Iterable<String> trackIds) {
    if (id == Playlist.favoritesId) return Future.value();
    final requested = trackIds.toSet();
    return _serialize(() async {
      final playlist = _byId[id];
      if (playlist == null) return;
      final remaining = playlist.trackIds
          .where((id) => !requested.contains(id))
          .toList();
      if (remaining.length == playlist.trackCount) return;
      await _commit(
        _withUpdated(
          playlist.copyWith(
            trackIds: remaining,
            updatedAt: DateTime.now().toUtc(),
          ),
        ),
      );
    });
  }

  Future<void> removeTracks(Set<String> trackIds) => _serialize(() async {
    final now = DateTime.now().toUtc();
    var changed = false;
    final next = <Playlist>[];
    for (final playlist in playlists) {
      final remaining = playlist.trackIds
          .where((id) => !trackIds.contains(id))
          .toList();
      if (remaining.length == playlist.trackCount) {
        next.add(playlist);
      } else {
        changed = true;
        next.add(playlist.copyWith(trackIds: remaining, updatedAt: now));
      }
    }
    if (!changed) return;
    try {
      await _commit(next);
    } catch (_) {
      reportWarning('The playlists could not be updated.');
    }
  });

  List<Playlist> _withUpdated(Playlist updated) => [
    for (final playlist in playlists)
      playlist.id == updated.id ? updated : playlist,
  ];

  String _name(String value) {
    final name = value.trim();
    if (name.isEmpty) throw const FormatException('Enter a playlist name.');
    return name;
  }

  Future<String?> _writeCover(
    String id,
    Uint8List? bytes,
    String? extension,
  ) async {
    if (bytes == null) return null;
    final actual = artworkExtension(bytes);
    if (actual == null || (extension != null && actual != extension)) {
      throw const FormatException('Choose a JPG or PNG up to 5 MB.');
    }
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    return store.writeArt(
      bytes,
      'playlist_${id}_${timestamp}_${_coverSequence++}',
      actual,
    );
  }

  Future<void> _deleteCover(String? path) async {
    if (path == null ||
        playlists.any((item) => item.coverPath == path) ||
        library.tracks.any((track) => track.artPath == path)) {
      return;
    }
    try {
      await store.deleteManagedFiles(art: path);
    } catch (_) {
      reportWarning(
        'An unused playlist cover could not be removed from storage.',
      );
    }
  }

  Future<void> _commit(List<Playlist> next, {String? newCover}) async {
    final collection = _collection.copyWith(playlists: next);
    try {
      await store.savePlaylists(collection);
    } catch (_) {
      await _deleteCover(newCover);
      rethrow;
    }
    _replace(collection);
  }

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final result = _pending.then((_) => operation());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  void _replace(PlaylistCollection value) {
    _collection = value;
    _byId
      ..clear()
      ..addEntries(value.playlists.map((item) => MapEntry(item.id, item)));
    _revision++;
    if (!_disposed) notifyListeners();
  }

  void reportWarning(String message) {
    _warning = message;
    if (!_disposed) notifyListeners();
  }

  String? takeWarning() {
    final message = _warning;
    _warning = null;
    return message;
  }

  @override
  void dispose() {
    _disposed = true;
    library.removeTracksRemovedListener(removeTracks);
    super.dispose();
  }
}
