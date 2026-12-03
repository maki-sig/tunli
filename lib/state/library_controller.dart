import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/artwork_format.dart';
import '../core/constants.dart';
import '../data/label_repair.dart';
import '../data/library_store.dart';
import '../models/track.dart';
import '../models/track_group.dart';
import 'track_query.dart';

class LibraryController extends ChangeNotifier {
  LibraryController(this.store);

  final LibraryStore store;
  List<Track> _tracks = const [];
  final _byId = <String, Track>{};
  final _groups = <GroupKind, List<TrackGroup>>{};
  Timer? _writeTimer;
  Future<void> _pending = Future.value();
  bool _disposed = false;
  bool _dirty = false;
  int _revision = 0;
  int _artRevision = 0;
  int _lyricsRevision = 0;
  String? _warning;

  final _tracksRemovedListeners = <Future<void> Function(Set<String>)>[];

  void addTracksRemovedListener(Future<void> Function(Set<String>) listener) =>
      _tracksRemovedListeners.add(listener);

  void removeTracksRemovedListener(
    Future<void> Function(Set<String>) listener,
  ) => _tracksRemovedListeners.remove(listener);

  List<Track> get tracks => _tracks;
  int get revision => _revision;
  Track? byId(String id) => _byId[id];
  List<TrackGroup> groups(GroupKind kind) => _groups.putIfAbsent(
    kind,
    () => List.unmodifiable(groupTracks(_tracks, kind)),
  );
  Duration get totalDuration =>
      _tracks.fold(Duration.zero, (sum, track) => sum + track.duration);

  Future<void> load() => _serialize(() async {
    try {
      final loaded = await store.load();
      final repaired = <Track>[];
      var changed = false;
      for (final track in loaded) {
        final next = repairLegacyLabels(track);
        repaired.add(next);
        if (!identical(track, next)) changed = true;
      }
      _replace(repaired);
      if (changed) {
        try {
          await store.save(repaired);
        } catch (_) {
          _dirty = true;
          reportWarning('The repaired library could not be saved.');
        }
      }
    } catch (_) {
      reportWarning('The saved library could not be opened.');
    }
  });

  Future<int> storageUsage() async {
    final snapshot = tracks;
    var bytes = 0;
    for (final track in snapshot) {
      bytes += track.fileSize;
      final art = track.artPath;
      if (art != null) bytes += await store.artworkBytes(art);
      final lyrics = track.lyricsPath;
      if (lyrics != null) bytes += await store.fileBytes(lyrics);
    }
    return bytes;
  }

  Future<bool> add(Track track) => _serialize(() async {
    if (_byId.containsKey(track.id) ||
        _tracks.any(
          (existing) => existing.sourceFingerprint == track.sourceFingerprint,
        )) {
      return false;
    }
    final next = [..._tracks, track];
    await store.save(next);
    _dirty = false;
    _replace(next);
    return true;
  });

  Future<void> toggleFavorite(String id) =>
      _edit(id, (track) => track.copyWith(favorite: !track.favorite));

  Future<void> updateDuration(String id, Duration value) => _edit(
    id,
    (track) => track.duration == Duration.zero && value > Duration.zero
        ? track.copyWith(duration: value)
        : track,
  );

  Future<void> updateMetadata(
    String id, {
    required String title,
    required String artist,
    required String album,
    required String genre,
    int? year,
    int? trackNumber,
  }) => updateTrackDetails(
    id,
    title: title,
    artist: artist,
    album: album,
    genre: genre,
    year: year,
    trackNumber: trackNumber,
  );

  Future<void> updateTrackDetails(
    String id, {
    required String title,
    required String artist,
    required String album,
    required String genre,
    int? year,
    int? trackNumber,
    Uint8List? newArtBytes,
    String? newArtExtension,
    bool removeArt = false,
    String? removeLyricsPath,
  }) => _serialize(() async {
    final track = _byId[id];
    if (track == null) return;

    var updated = track.copyWith(
      title: title,
      artist: artist,
      album: album,
      genre: genre,
      year: year,
      clearYear: year == null,
      trackNumber: trackNumber,
      clearTrackNumber: trackNumber == null,
      clearArtPath: removeArt,
      clearLyricsPath:
          removeLyricsPath != null && removeLyricsPath == track.lyricsPath,
      labelsFromFilename: false,
    );
    if (newArtBytes == null && _sameDetails(track, updated)) return;

    String? newArtPath;
    if (newArtBytes != null) {
      final extension = artworkExtension(newArtBytes);
      if (extension == null ||
          (newArtExtension != null && extension != newArtExtension)) {
        throw const FormatException('Choose a JPG or PNG up to 5 MB.');
      }
      final revision = DateTime.now().microsecondsSinceEpoch;
      newArtPath = await store.writeArt(
        newArtBytes,
        '${id}_art_${revision}_${_artRevision++}',
        extension,
      );
      updated = updated.copyWith(artPath: newArtPath);
    }
    final next = [for (final item in _tracks) item.id == id ? updated : item];
    try {
      await store.save(next);
    } catch (_) {
      if (newArtPath != null) await _deleteUnusedCover(newArtPath);
      rethrow;
    }
    _writeTimer?.cancel();
    _dirty = false;
    _replace(next);
    final oldArt = track.artPath;
    if (oldArt != null && oldArt != updated.artPath) {
      await _deleteUnusedCover(oldArt);
    }
    final oldLyrics = track.lyricsPath;
    if (oldLyrics != null && oldLyrics != updated.lyricsPath) {
      await _deleteUnusedLyrics(oldLyrics);
    }
  });

  Future<void> _deleteUnusedCover(String path) async {
    if (_tracks.any((track) => track.artPath == path)) return;
    try {
      await store.deleteManagedFiles(art: path);
    } catch (_) {
      reportWarning('An unused cover could not be removed from storage.');
    }
  }

  bool _sameDetails(Track a, Track b) =>
      a.title == b.title &&
      a.artist == b.artist &&
      a.album == b.album &&
      a.genre == b.genre &&
      a.year == b.year &&
      a.trackNumber == b.trackNumber &&
      a.artPath == b.artPath &&
      a.lyricsPath == b.lyricsPath &&
      a.labelsFromFilename == b.labelsFromFilename;

  Future<void> _edit(String id, Track Function(Track) change) =>
      _serialize(() async {
        final track = _byId[id];
        if (track == null) return;
        final updated = change(track);
        if (identical(track, updated)) return;
        _dirty = true;
        _replace([for (final item in _tracks) item.id == id ? updated : item]);
        _writeTimer?.cancel();
        _writeTimer = Timer(
          const Duration(milliseconds: 300),
          () => unawaited(flush()),
        );
      });

  Future<String?> lyricsText(String id) {
    final path = _byId[id]?.lyricsPath;
    return path == null ? Future.value(null) : store.readLyrics(path);
  }

  Future<void> setLyrics(
    String id, {
    required Uint8List bytes,
    required String extension,
  }) => _serialize(() async {
    final track = _byId[id];
    if (track == null) return;
    final format = extension.toLowerCase();
    if (format != 'lrc' && format != 'txt') {
      throw const FormatException('Choose a .lrc or .txt lyrics file.');
    }
    if (bytes.length > lyricsLimit) {
      throw const FormatException('Choose a lyrics file up to 512 KB.');
    }
    final revision = DateTime.now().microsecondsSinceEpoch;
    final path = await store.writeLyrics(
      bytes,
      '${id}_lyrics_${revision}_${_lyricsRevision++}',
      format,
    );
    try {
      await _saveLyrics(track, path);
    } catch (_) {
      await _deleteUnusedLyrics(path);
      rethrow;
    }
  });

  Future<void> removeLyrics(String id) => _serialize(() async {
    final track = _byId[id];
    if (track == null || track.lyricsPath == null) return;
    await _saveLyrics(track, null);
  });

  Future<void> _saveLyrics(Track track, String? path) async {
    final updated = track.copyWith(
      lyricsPath: path,
      clearLyricsPath: path == null,
    );
    final next = [
      for (final item in _tracks) item.id == track.id ? updated : item,
    ];
    await store.save(next);
    _writeTimer?.cancel();
    _dirty = false;
    _replace(next);
    final oldPath = track.lyricsPath;
    if (oldPath != null && oldPath != path) await _deleteUnusedLyrics(oldPath);
  }

  Future<void> _deleteUnusedLyrics(String path) async {
    if (_tracks.any((track) => track.lyricsPath == path)) return;
    try {
      await store.deleteManagedFiles(lyrics: path);
    } catch (_) {
      reportWarning('An unused lyrics file could not be removed from storage.');
    }
  }

  Future<void> remove(String id) => _remove({id});
  Future<void> removeMany(Iterable<String> ids) => _remove(ids.toSet());
  Future<void> removeAll() => _remove(null);

  Future<void> _remove(Set<String>? ids) => _serialize(() async {
    final removed = _tracks
        .where((track) => ids == null || ids.contains(track.id))
        .toList();
    if (removed.isEmpty) return;
    final next = _tracks
        .where((track) => ids != null && !ids.contains(track.id))
        .toList();
    await store.save(next);
    _dirty = false;
    _replace(next);
    final removedIds = Set<String>.unmodifiable(
      removed.map((track) => track.id),
    );
    for (final listener in List.of(_tracksRemovedListeners)) {
      try {
        await listener(removedIds);
      } catch (_) {
        reportWarning('Some saved data could not be updated.');
      }
    }
    final retainedLyrics = next.map((track) => track.lyricsPath).toSet();
    for (final track in removed) {
      try {
        await store.deleteManagedFiles(
          audio: track.filePath,
          art: track.artPath,
          lyrics: retainedLyrics.contains(track.lyricsPath)
              ? null
              : track.lyricsPath,
        );
      } catch (_) {
        reportWarning('Some files could not be removed from storage.');
      }
    }
  });

  Future<void> flush() => _serialize(() async {
    _writeTimer?.cancel();
    if (!_dirty) return;
    try {
      await store.save(_tracks);
      _dirty = false;
    } catch (_) {
      reportWarning('Your library changes could not be saved.');
    }
  });

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final result = _pending.then((_) => operation());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  void _replace(List<Track> value) {
    _tracks = List.unmodifiable(value);
    _byId
      ..clear()
      ..addEntries(value.map((track) => MapEntry(track.id, track)));
    _groups.clear();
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
    _writeTimer?.cancel();
    unawaited(flush());
    super.dispose();
  }
}
