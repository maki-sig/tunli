import 'dart:async';

import 'package:flutter/foundation.dart';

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
  String? _warning;

  Future<void> Function(Set<String> ids)? onTracksRemoved;

  List<Track> get tracks => _tracks;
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

  Future<void> remove(String id) => _remove({id});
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
    await onTracksRemoved?.call(removed.map((track) => track.id).toSet());
    for (final track in removed) {
      try {
        await store.deleteManagedFiles(
          audio: track.filePath,
          art: track.artPath,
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
