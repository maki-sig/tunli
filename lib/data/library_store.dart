import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/player_snapshot.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import 'atomic_json.dart';

abstract class LibraryStore {
  final warnings = <String>[];

  Future<List<Track>> load();
  Future<void> save(List<Track> tracks);
  Future<PlaylistCollection> loadPlaylists();
  Future<void> savePlaylists(PlaylistCollection collection);
  Future<PlayerSnapshot?> loadPlayer();
  Future<void> savePlayer(PlayerSnapshot snapshot);
  Future<String> copyAudio(String source, String id, String extension);
  Future<String> writeArt(Uint8List bytes, String id, String extension);
  Future<void> deleteManagedFiles({String? audio, String? art});
  Future<int> artworkBytes(String path);
}

class FileLibraryStore extends LibraryStore {
  FileLibraryStore(this.directory);

  final Directory directory;
  static Future<FileLibraryStore> create() async =>
      FileLibraryStore(await getApplicationSupportDirectory());

  String _path(String name) => p.join(directory.path, name);

  Future<T> _read<T>(
    String name,
    T fallback,
    T Function(Map<String, dynamic>) decode,
  ) async {
    final file = File(_path(name));
    final backup = File('${file.path}.bak');
    final source = await file.exists() ? file : backup;
    if (!await source.exists()) return fallback;
    try {
      final json =
          jsonDecode(await source.readAsString()) as Map<String, dynamic>;
      if (json['version'] != 1) throw const FormatException('Unknown schema');
      return decode(json);
    } catch (_) {
      warnings.add(switch (name) {
        'library.json' => 'The saved library could not be read.',
        'playlists.json' => 'The saved playlists could not be read.',
        _ => 'The saved playback state could not be read.',
      });
      try {
        await source.rename(
          '${file.path}.corrupt-${DateTime.now().microsecondsSinceEpoch}',
        );
      } on FileSystemException {
        // Keep the unreadable file if the filesystem won't let us move it.
      }
      return fallback;
    }
  }

  Future<void> _write(String name, Map<String, Object?> json) =>
      writeJsonAtomically(File(_path(name)), json);

  @override
  Future<List<Track>> load() => _read('library.json', <Track>[], (json) {
    final tracks = (json['tracks'] as List).map(
      (value) => Track.fromJson(value as Map<String, dynamic>),
    );
    // App container paths can move between launches (for example on iOS).
    return [
      for (final track in tracks)
        track.copyWith(
          filePath: _managedPath('music', p.basename(track.filePath)),
          artPath: track.artPath == null
              ? null
              : _managedPath('art', p.basename(track.artPath!)),
        ),
    ];
  });

  @override
  Future<void> save(List<Track> tracks) => _write('library.json', {
    'version': 1,
    'tracks': [for (final track in tracks) track.toJson()],
  });

  @override
  Future<PlaylistCollection> loadPlaylists() =>
      _read('playlists.json', PlaylistCollection(), (json) {
        final values = json['playlists'] as List? ?? const [];
        final playlists = <Playlist>[];
        for (final value in values) {
          if (value is! Map<String, dynamic>) continue;
          try {
            final playlist = Playlist.fromJson(value);
            if (playlist.id == Playlist.favoritesId) continue;
            final cover = _relocatedCover(playlist.coverPath);
            playlists.add(
              playlist.copyWith(coverPath: cover, clearCover: cover == null),
            );
          } on FormatException {
            // Keep the other playlists when one entry is malformed.
          }
        }
        return PlaylistCollection(
          layout: json['layout'] == 'grid'
              ? PlaylistLayout.grid
              : PlaylistLayout.list,
          playlists: playlists,
        );
      });

  String? _relocatedCover(String? path) {
    if (path == null) return null;
    try {
      return _managedPath('art', p.basename(path));
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> savePlaylists(PlaylistCollection collection) =>
      _write('playlists.json', {
        'version': 1,
        'layout': collection.layout.name,
        'playlists': [
          for (final playlist in _userPlaylists(collection.playlists))
            playlist.toJson(),
        ],
      });

  @override
  Future<PlayerSnapshot?> loadPlayer() =>
      _read<PlayerSnapshot?>('player.json', null, PlayerSnapshot.fromJson);

  @override
  Future<void> savePlayer(PlayerSnapshot snapshot) =>
      _write('player.json', snapshot.toJson());

  String _managedPath(String folder, String name) {
    if (name.isEmpty ||
        p.basename(name) != name ||
        name == '.' ||
        name == '..') {
      throw const FormatException('Invalid managed filename');
    }
    return p.join(_path(folder), name);
  }

  Future<String> _destination(
    String folder,
    String id,
    String extension,
  ) async {
    final path = _managedPath(folder, '$id.$extension');
    final parent = p.dirname(path);
    if (await FileSystemEntity.type(parent, followLinks: false) ==
        FileSystemEntityType.link) {
      throw const FileSystemException('Managed directory is a link');
    }
    await Directory(parent).create(recursive: true);
    return path;
  }

  @override
  Future<String> copyAudio(String source, String id, String extension) async {
    final target = await _destination('music', id, extension);
    try {
      await File(source).copy(target);
    } catch (_) {
      await deleteManagedFiles(audio: target);
      rethrow;
    }
    return target;
  }

  @override
  Future<String> writeArt(Uint8List bytes, String id, String extension) async {
    final target = await _destination('art', id, extension);
    try {
      await File(target).writeAsBytes(bytes);
    } catch (_) {
      await deleteManagedFiles(art: target);
      rethrow;
    }
    return target;
  }

  @override
  Future<void> deleteManagedFiles({String? audio, String? art}) async {
    for (final (folder, path) in [('music', audio), ('art', art)]) {
      if (path == null ||
          !p.equals(p.dirname(p.normalize(path)), _path(folder))) {
        continue;
      }
      if (await FileSystemEntity.type(_path(folder), followLinks: false) !=
          FileSystemEntityType.directory) {
        continue;
      }
      final type = await FileSystemEntity.type(path, followLinks: false);
      if (type == FileSystemEntityType.link) await Link(path).delete();
      if (type == FileSystemEntityType.file) await File(path).delete();
    }
  }

  @override
  Future<int> artworkBytes(String path) async {
    try {
      return await File(path).length();
    } on FileSystemException {
      return 0;
    }
  }
}

Iterable<Playlist> _userPlaylists(List<Playlist> playlists) => playlists.where(
  (playlist) => !playlist.isSystem && playlist.id != Playlist.favoritesId,
);

class InMemoryLibraryStore extends LibraryStore {
  InMemoryLibraryStore({
    List<Track> tracks = const [],
    List<Playlist> playlists = const [],
    PlaylistLayout playlistLayout = PlaylistLayout.list,
    this.snapshot,
  }) : _tracks = List.of(tracks),
       _playlistCollection = PlaylistCollection(
         layout: playlistLayout,
         playlists: _userPlaylists(playlists).toList(),
       );

  List<Track> _tracks;
  PlaylistCollection _playlistCollection;
  PlayerSnapshot? snapshot;
  final _art = <String, int>{};

  @override
  Future<List<Track>> load() async => List.of(_tracks);

  @override
  Future<void> save(List<Track> tracks) async => _tracks = List.of(tracks);

  @override
  Future<PlaylistCollection> loadPlaylists() async => _playlistCollection;

  @override
  Future<void> savePlaylists(PlaylistCollection collection) async =>
      _playlistCollection = collection.copyWith(
        playlists: _userPlaylists(collection.playlists).toList(),
      );

  @override
  Future<PlayerSnapshot?> loadPlayer() async => snapshot;

  @override
  Future<void> savePlayer(PlayerSnapshot snapshot) async =>
      this.snapshot = snapshot;

  @override
  Future<String> copyAudio(String source, String id, String extension) async =>
      'music/$id.$extension';

  @override
  Future<String> writeArt(Uint8List bytes, String id, String extension) async {
    final path = 'art/$id.$extension';
    _art[path] = bytes.length;
    return path;
  }

  @override
  Future<void> deleteManagedFiles({String? audio, String? art}) async =>
      _art.remove(art);

  @override
  Future<int> artworkBytes(String path) async => _art[path] ?? 0;
}
