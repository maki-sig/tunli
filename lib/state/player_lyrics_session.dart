import 'package:flutter/foundation.dart';

import '../core/lyrics.dart';
import '../models/track.dart';

class PlayerLyricsSession {
  TrackLyricsState? _current;

  void updateTrack(Track? track) {
    if (track == null) {
      _current = null;
    } else {
      forTrack(track);
    }
  }

  TrackLyricsState forTrack(Track track) {
    final current = _current;
    final sameTrack = current != null && current.trackId == track.id;
    if (sameTrack && current.lyricsPath == track.lyricsPath) return current;
    return _current = TrackLyricsState(
      trackId: track.id,
      lyricsPath: track.lyricsPath,
      showLyrics: sameTrack && current.showLyrics,
    );
  }
}

class TrackLyricsState {
  TrackLyricsState({
    required this.trackId,
    required this.lyricsPath,
    required this.showLyrics,
  });

  final String trackId;
  final String? lyricsPath;
  bool showLyrics;
  bool followActive = true;
  double scrollOffset = 0;

  Future<Lyrics?>? _loading;
  bool _loaded = false;
  Lyrics? _lyrics;

  Future<Lyrics?> load(Future<Lyrics?> Function() read) {
    if (_loaded) return SynchronousFuture(_lyrics);
    return _loading ??= _read(read);
  }

  Future<Lyrics?> _read(Future<Lyrics?> Function() read) async {
    try {
      _lyrics = await read();
      _loaded = true;
      return _lyrics;
    } finally {
      _loading = null;
    }
  }
}
