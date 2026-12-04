import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';

import '../models/player_snapshot.dart';
import '../models/track.dart';
import '../state/library_controller.dart';
import 'audio_engine.dart';

class PlayerController extends ChangeNotifier {
  PlayerController(
    this.engine,
    this.library, {
    Random? random,
    AudioSession? audioSession,
  }) : _random = random ?? Random() {
    _watch(engine.positionStream, _onPosition);
    _watch(engine.durationStream, _onDuration);
    _watch(engine.playingStream, _onPlaying);
    _watch(engine.completeStream, (_) => _onComplete());
    _watch(engine.errorStream, (_) => _onError());
    if (audioSession != null) {
      _subscriptions.add(
        audioSession.interruptionEventStream.listen(_onInterruption),
      );
      _subscriptions.add(
        audioSession.becomingNoisyEventStream.listen((_) {
          unawaited(pause());
        }),
      );
    }
    library.addTracksRemovedListener(removeFromLibrary);
    library.addListener(_onLibraryChanged);
  }

  final AudioEngine engine;
  final LibraryController library;
  final Random _random;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  List<Track> _queue = [];
  List<Track> _baseQueue = [];
  int _index = -1;
  Duration _duration = Duration.zero;
  final _position = ValueNotifier(Duration.zero);
  bool _shuffle = false;
  RepeatMode _repeat = RepeatMode.off;
  double _speed = 1.0;
  String _queueTitle = 'Tracks';
  bool _playing = false,
      _loading = false,
      _sourceReady = false,
      _disposed = false;
  bool _maySkip = false, _seeking = false;
  bool _resumeAfterInterruption = false;
  int _sourceGeneration = 0;
  int _seekGeneration = 0;
  List<Track> _lastQueue = const [];
  String? _error;
  Future<void> _commands = Future.value();
  Future<void> _writes = Future.value();
  final Stopwatch _lastWrite = Stopwatch()..start();
  Duration? _loopStart, _loopEnd;
  Duration _crossfadeDuration = Duration.zero;
  ({Track entry, Duration start})? _crossfade;
  Track? _failedCrossfadeEntry;
  bool _crossfadeWorkQueued = false;
  bool _loopRewindQueued = false;

  static const minimumLoopGap = Duration(milliseconds: 500);

  Track? get _entry =>
      _index >= 0 && _index < _queue.length ? _queue[_index] : null;
  Track? get current =>
      _entry == null ? null : library.byId(_entry!.id) ?? _entry;
  List<Track> get queue =>
      List.unmodifiable(_queue.map((item) => library.byId(item.id) ?? item));
  List<Track> get baseQueue => List.unmodifiable(
    _baseQueue.map((item) => library.byId(item.id) ?? item),
  );

  /// Stable identity for this queue row, even when a track appears twice.
  Object queueEntryIdentity(int index) => _queue[index];

  Duration get crossfadeDuration => _crossfadeDuration;
  set crossfadeDuration(Duration value) {
    _crossfadeDuration = Duration(
      microseconds: value.inMicroseconds.clamp(
        0,
        const Duration(seconds: 12).inMicroseconds,
      ),
    );
  }

  int get currentIndex => _index;
  Duration get position => _position.value;
  Listenable get positionChanges => _position;
  Duration get duration => _duration;
  bool get shuffle => _shuffle;
  RepeatMode get repeat => _repeat;
  double get speed => _speed;
  String get queueTitle => _queueTitle;
  bool get isPlaying => _playing;
  bool get isLoading => _loading;
  bool get isSourceReady => _sourceReady;
  bool get canSeek =>
      !_loading && _sourceReady && current != null && duration > Duration.zero;
  bool get hasLoopA => _loopStart != null;
  bool get hasLoopB => _loopEnd != null;
  bool get isAbLoopActive => hasLoopA && hasLoopB;
  (Duration?, Duration?) get abLoop => (_loopStart, _loopEnd);

  double get progress => duration > Duration.zero
      ? (position.inMicroseconds / duration.inMicroseconds).clamp(0.0, 1.0)
      : 0;

  void _watch<T>(Stream<T> stream, void Function(T) callback) {
    _subscriptions.add(
      stream.listen(callback, onError: (Object _, StackTrace _) => _onError()),
    );
  }

  Future<void> restore() => _run(() async {
    final snapshot = await library.store.loadPlayer();
    if (snapshot == null) return;
    _shuffle = snapshot.shuffle;
    _repeat = snapshot.repeat;
    _speed = PlayerSnapshot.clampSpeed(snapshot.speed);
    _queueTitle = snapshot.queueTitle;
    final savedIndex = snapshot.currentIndex;
    final unmatched = <String, List<Track>>{};
    for (final id in snapshot.baseQueue) {
      final track = library.byId(id);
      if (track == null) continue;
      final entry = track.copyWith();
      _baseQueue.add(entry);
      (unmatched[id] ??= []).add(entry);
    }
    for (var i = 0; i < snapshot.queue.length; i++) {
      final id = snapshot.queue[i];
      final track = library.byId(id);
      if (track == null) continue;
      final matches = unmatched[id];
      final entry = matches != null && matches.isNotEmpty
          ? matches.removeAt(0)
          : track.copyWith();
      if (!_baseQueue.contains(entry)) _baseQueue.add(entry);
      if (savedIndex == i) _index = _queue.length;
      _queue.add(entry);
    }
    if (_entry != null) {
      if (!await _load(_index, autoplay: false, at: snapshot.position)) {
        _index = -1;
        _duration = Duration.zero;
        _position.value = Duration.zero;
        _error = null;
      }
    }
    _publish();
    if (savedIndex >= 0 && _index < 0) await flush();
  });

  Future<void> playTrack(
    Track track, {
    required List<Track> sourceQueue,
    required String queueTitle,
    bool? shuffle,
  }) => _run(() async {
    final entries = sourceQueue
        .where((item) => library.byId(item.id) != null)
        .map((item) => item.copyWith())
        .toList();
    final index = entries.indexWhere((item) => item.id == track.id);
    if (index < 0) return;
    _baseQueue = entries;
    _queue = List.of(entries);
    _index = index;
    _queueTitle = queueTitle;
    _shuffle = shuffle ?? _shuffle;
    if (_shuffle) _shuffleQueue();
    await _load(_index);
    await flush();
  });

  Future<void> togglePlayback() =>
      _run(() => _playing ? _pausePlayback() : _playPlayback());

  Future<void> play() => _run(_playPlayback);

  Future<void> pause() => _run(_pausePlayback);

  Future<void> _playPlayback() async {
    if (current == null || _playing) return;
    if (_resumeAfterInterruption) {
      _resumeAfterInterruption = false;
      await engine.pause();
    }
    if (!_sourceReady) {
      await _load(_index, at: position);
    } else {
      _maySkip = true;
      if (_loopEnd case final end? when position >= end) {
        await _seek(_loopStart!);
      }
      await engine.play();
      _playing = true;
      _publish();
    }
    await flush();
  }

  Future<void> _pausePlayback() async {
    if (!_playing && !_resumeAfterInterruption) return;
    _resumeAfterInterruption = false;
    await engine.pause();
    _playing = false;
    _publish();
    await flush();
  }

  Future<void> stop() => _run(() async {
    _clearLoopPoints();
    _resumeAfterInterruption = false;
    _sourceGeneration++;
    _playing = false;
    _sourceReady = false;
    await _release();
    _publish();
    await flush();
  });

  Future<void> pauseForInterruption() => _run(() async {
    if (!_playing) return;
    _resumeAfterInterruption = true;
    await engine.pauseForInterruption();
    _playing = false;
    _publish();
    await flush();
  });

  Future<void> resumeAfterInterruption({required bool shouldResume}) =>
      _run(() async {
        if (!_resumeAfterInterruption) return;
        _resumeAfterInterruption = false;
        if (shouldResume) {
          await _playPlayback();
        } else {
          await engine.pause();
        }
      });

  bool setLoopA() {
    if (!canSeek) return false;
    final start = _clamp(position);
    if (duration - start < minimumLoopGap) return false;
    _loopStart = start;
    if (_loopEnd case final end? when end - start < minimumLoopGap) {
      _loopEnd = null;
    }
    _publish();
    return true;
  }

  bool setLoopB() {
    final start = _loopStart;
    final end = _clamp(position);
    if (!canSeek || start == null || end - start < minimumLoopGap) return false;
    _loopEnd = end;
    unawaited(_run(_cancelInvalidCrossfade));
    _publish();
    return true;
  }

  void clearAbLoop() {
    if (!hasLoopA) return;
    _clearLoopPoints();
    _publish();
  }

  void _clearLoopPoints() {
    _loopStart = null;
    _loopEnd = null;
  }

  Future<void> seek(Duration value) => _run(() async {
    if (!_sourceReady || current == null) return;
    await _seekAndSave(value);
  });

  Future<void> skipForward([Duration amount = const Duration(seconds: 10)]) =>
      _skip(amount);

  Future<void> skipBackward([Duration amount = const Duration(seconds: 10)]) =>
      _skip(-amount);

  Future<void> _skip(Duration offset) {
    if (!canSeek) return Future.value();
    final generation = _sourceGeneration;
    return _run(() async {
      if (!canSeek || generation != _sourceGeneration) return;
      await _seekAndSave(position + offset);
    });
  }

  Future<void> _seekAndSave(Duration value) async {
    final end = _loopEnd;
    await _seek(_playing && end != null && value >= end ? _loopStart! : value);
    await flush();
  }

  Future<bool> setSpeed(double value) async {
    var applied = false;
    await _run(() async {
      final rate = PlayerSnapshot.clampSpeed(value);
      if (!await _applySpeed(rate)) return;
      _speed = rate;
      applied = true;
      _publish();
      await flush();
    });
    return applied;
  }

  Future<bool> _applySpeed(double rate) async {
    try {
      await engine.setPlaybackRate(rate);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _seek(Duration value) async {
    _seekGeneration++;
    await _cancelCrossfade();
    final target = _clamp(value);
    _seeking = true;
    try {
      await engine.seek(target);
      _position.value = target;
    } finally {
      _seeking = false;
    }
    if (!_loading) _publish();
  }

  Future<void> next() => _run(() async {
    await _advance(allowSkip: false);
    await flush();
  });

  Future<void> previous() => _run(() async {
    if (current == null) return;
    if (position > const Duration(seconds: 3) && _sourceReady) {
      await _seek(Duration.zero);
    } else if (_index > 0) {
      await _load(_index - 1);
    } else if (_repeat == RepeatMode.all) {
      await _load(_queue.length - 1);
    } else if (_sourceReady) {
      await _seek(Duration.zero);
    }
    await flush();
  });

  int? _nextIndex() {
    if (_queue.isEmpty) return null;
    if (_index + 1 < _queue.length) return _index + 1;
    return _repeat == RepeatMode.all ? 0 : null;
  }

  Future<void> _advance({required bool allowSkip}) async {
    final next = _nextIndex();
    if (next == null) {
      if (_sourceReady) {
        await engine.pause();
        await _seek(Duration.zero);
      }
      _playing = false;
      _publish();
      return;
    }
    if (await _load(next) || !allowSkip) return;
    final skip = _nextIndex();
    if (skip != null && skip != next) {
      await _load(skip, allowErrorSkip: false);
    }
  }

  Future<void> toggleShuffle() => _run(() => _setShuffle(!_shuffle));

  Future<void> setShuffle(bool enabled) => _run(() => _setShuffle(enabled));

  Future<void> _setShuffle(bool enabled) async {
    if (_shuffle == enabled) return;
    _shuffle = enabled;
    if (_shuffle) {
      _shuffleQueue();
    } else {
      final entry = _entry;
      _queue = List.of(_baseQueue);
      _index = entry == null ? -1 : _queue.indexOf(entry);
    }
    _publish();
    await flush();
  }

  void _shuffleQueue() {
    final entry = _entry;
    final rest = _baseQueue.where((item) => !identical(item, entry)).toList()
      ..shuffle(_random);
    _queue = [?entry, ...rest];
    _index = entry == null ? -1 : 0;
  }

  Future<void> cycleRepeat() => _run(
    () => _setRepeat(
      RepeatMode.values[(_repeat.index + 1) % RepeatMode.values.length],
    ),
  );

  Future<void> setRepeat(RepeatMode mode) => _run(() => _setRepeat(mode));

  Future<void> _setRepeat(RepeatMode mode) async {
    if (_repeat == mode) return;
    _repeat = mode;
    await _cancelInvalidCrossfade();
    _publish();
    await flush();
  }

  Future<void> addToQueue(Track track) => _insert(track, next: false);
  Future<void> playNext(Track track) => _insert(track, next: true);

  Future<void> _insert(Track track, {required bool next}) => _run(() async {
    if (library.byId(track.id) == null) return;
    final entry = track.copyWith();
    final baseIndex = _baseQueue.indexOf(_entry ?? entry);
    _queue.insert(next ? _index + 1 : _queue.length, entry);
    _baseQueue.insert(next ? baseIndex + 1 : _baseQueue.length, entry);
    if (_entry == null) await _load(0, autoplay: false);
    _publish();
    await flush();
  });

  Future<void> jump(int index) {
    final target = index >= 0 && index < _queue.length ? _queue[index] : null;
    return _run(() async {
      if (target == null) return;
      final index = _queue.indexOf(target);
      if (index < 0) return;
      await _load(index);
      await flush();
    });
  }

  Future<void> removeFromQueue(int index) {
    final target = index >= 0 && index < _queue.length ? _queue[index] : null;
    return _run(() async {
      if (target == null || !_queue.contains(target)) return;
      final playingEntry = _entry;
      _queue.remove(target);
      _baseQueue.remove(target);
      if (identical(playingEntry, target)) {
        await _clearCurrent();
      } else {
        _index = playingEntry == null ? -1 : _queue.indexOf(playingEntry);
      }
      _publish();
      await flush();
    });
  }

  /// Moves a queue entry to its final position after removal.
  Future<void> reorderQueue(int from, int to) {
    if (from < 0 || from >= _queue.length) return Future.value();
    final entry = _queue[from];
    return _run(() async {
      final index = _queue.indexOf(entry);
      if (index < 0) return;
      final target = to.clamp(0, _queue.length - 1);
      if (index == target) return;

      final playingEntry = _entry;
      _queue.removeAt(index);
      _queue.insert(target, entry);

      if (!_shuffle && _baseQueue.remove(entry)) {
        _baseQueue.insert(target.clamp(0, _baseQueue.length), entry);
      }

      _index = playingEntry == null ? -1 : _queue.indexOf(playingEntry);
      _publish();
      await flush();
    });
  }

  Future<void> removeFromLibrary(Set<String> ids) => _run(() async {
    final entry = _entry;
    _queue.removeWhere((item) => ids.contains(item.id));
    _baseQueue.removeWhere((item) => ids.contains(item.id));
    if (entry != null && ids.contains(entry.id)) {
      await _clearCurrent();
    } else {
      _index = entry == null ? -1 : _queue.indexOf(entry);
    }
    if (library.tracks.isEmpty) {
      _shuffle = false;
      _repeat = RepeatMode.off;
      _queueTitle = 'Tracks';
    }
    _publish();
    await flush();
  });

  Future<void> clearQueue() => _run(() async {
    _queue.clear();
    _baseQueue.clear();
    _queueTitle = 'Tracks';
    await _clearCurrent();
    _publish();
    await flush();
  });

  Future<void> _clearCurrent() async {
    _clearLoopPoints();
    _resumeAfterInterruption = false;
    _sourceGeneration++;
    _index = -1;
    _sourceReady = false;
    _playing = false;
    _loading = false;
    _duration = Duration.zero;
    _position.value = Duration.zero;
    await _release();
  }

  Future<bool> _load(
    int index, {
    bool autoplay = true,
    Duration at = Duration.zero,
    bool allowErrorSkip = true,
  }) async {
    _resumeAfterInterruption = false;
    _sourceGeneration++;
    _clearLoopPoints();
    _index = index;
    final track = current;
    if (track == null) return false;
    _sourceReady = false;
    _loading = true;
    _failedCrossfadeEntry = null;
    _playing = false;
    _duration = track.duration;
    _position.value = Duration.zero;
    _publish();
    try {
      await _cancelCrossfade();
      await engine.clearSource();
      await engine.setSource(track.filePath);
      _sourceReady = true;
      final measured = await engine.sourceDuration();
      if (measured != null) _onDuration(measured);
      if (at > Duration.zero) await _seek(at);
      if (autoplay) await engine.play();
      if (!await _applySpeed(_speed)) {
        _error = 'Playback speed could not be applied.';
      }
      _playing = autoplay;
      _maySkip = allowErrorSkip;
      return true;
    } catch (_) {
      _sourceReady = false;
      _error = "Couldn't play this file";
      await _release();
      return false;
    } finally {
      _loading = false;
      _publish();
    }
  }

  Future<void> _release() async {
    _crossfade = null;
    try {
      await engine.clearSource();
    } catch (_) {
      // State has already been reset. A future load can retry the device.
    }
  }

  Duration _clamp(Duration value) {
    if (value < Duration.zero) return Duration.zero;
    if (_duration > Duration.zero && value > _duration) return _duration;
    return value;
  }

  void _onPosition(Duration value) {
    if (_disposed || !_sourceReady || _loading || _seeking || !_playing) return;
    final target = _clamp(value);
    if (_loopEnd case final end? when target >= end) {
      _queueLoopRewind();
      return;
    }
    _position.value = target;
    _scheduleCrossfade();
    if (_lastWrite.elapsed >= const Duration(seconds: 10)) unawaited(flush());
  }

  Track? get _crossfadeNext {
    if (_repeat == RepeatMode.one || isAbLoopActive) return null;
    final index = _nextIndex();
    return index == null || index == _index ? null : _queue[index];
  }

  bool _crossfadeIsDue(Track? next) {
    if (next == null ||
        identical(next, _failedCrossfadeEntry) ||
        _crossfadeDuration == Duration.zero) {
      return false;
    }
    final remaining = duration - position;
    final nextDuration = (library.byId(next.id) ?? next).duration;
    var window = _crossfadeDuration;
    // Leave time for both tracks to play on their own, even for short clips.
    if (duration ~/ 2 < window) window = duration ~/ 2;
    if (nextDuration > Duration.zero && nextDuration ~/ 2 < window) {
      window = nextDuration ~/ 2;
    }
    return remaining > Duration.zero && remaining <= window;
  }

  void _scheduleCrossfade() {
    if (_crossfadeWorkQueued ||
        (_crossfade == null && !_crossfadeIsDue(_crossfadeNext))) {
      return;
    }
    _crossfadeWorkQueued = true;
    final generation = _sourceGeneration;
    final seek = _seekGeneration;
    unawaited(
      _run(() async {
        try {
          if (!_playing ||
              !_sourceReady ||
              generation != _sourceGeneration ||
              seek != _seekGeneration) {
            return;
          }
          await _updateCrossfade();
        } finally {
          _crossfadeWorkQueued = false;
        }
      }),
    );
  }

  Future<void> _updateCrossfade() async {
    final next = _crossfadeNext;
    final transition = _crossfade;
    if (transition != null) {
      if (!identical(transition.entry, next)) {
        await _cancelCrossfade();
        return;
      }
      final span = (duration - transition.start).inMicroseconds;
      final elapsed = (position - transition.start).inMicroseconds;
      if (span <= 0) return;
      try {
        await engine.setCrossfadeProgress((elapsed / span).clamp(0.0, 1.0));
      } catch (_) {
        _failedCrossfadeEntry = transition.entry;
        await _cancelCrossfade();
      }
    } else if (_crossfadeIsDue(next)) {
      final entry = next!;
      final track = library.byId(entry.id) ?? entry;
      if (await engine.startCrossfade(track.filePath, speed)) {
        _crossfade = (entry: entry, start: position);
      } else {
        _failedCrossfadeEntry = entry;
      }
    }
  }

  Future<void> _cancelInvalidCrossfade() async {
    if (_crossfade case final transition?
        when !identical(transition.entry, _crossfadeNext)) {
      await _cancelCrossfade();
    }
  }

  Future<void> _cancelCrossfade() async {
    if (_crossfade == null) return;
    _crossfade = null;
    await engine.cancelCrossfade();
  }

  Future<bool> _promoteCrossfade() async {
    final transition = _crossfade;
    if (transition == null) return false;
    if (!identical(transition.entry, _crossfadeNext)) {
      await _cancelCrossfade();
      return false;
    }
    final result = await engine.finishCrossfade();
    _crossfade = null;
    if (result == null) return false;

    _sourceGeneration++;
    _index = _queue.indexOf(transition.entry);
    _failedCrossfadeEntry = null;
    _clearLoopPoints();
    final track = current!;
    final measured = result.duration;
    _duration = measured != null && measured > Duration.zero
        ? measured
        : track.duration;
    if (track.duration == Duration.zero && _duration > Duration.zero) {
      unawaited(library.updateDuration(track.id, _duration));
    }
    _position.value = _clamp(result.position);
    _playing = true;
    _maySkip = true;
    _publish();
    return true;
  }

  void _queueLoopRewind() {
    if (_loopRewindQueued) return;
    _loopRewindQueued = true;
    final generation = _sourceGeneration;
    final loop = abLoop;
    final seek = _seekGeneration;
    unawaited(
      _run(() async {
        try {
          if (generation != _sourceGeneration ||
              seek != _seekGeneration ||
              !_playing ||
              !_sourceReady ||
              !isAbLoopActive ||
              loop != abLoop) {
            return;
          }
          await _seek(_loopStart!);
        } finally {
          _loopRewindQueued = false;
        }
      }),
    );
  }

  void _onDuration(Duration value) {
    final track = current;
    if (_disposed ||
        !_sourceReady ||
        track == null ||
        value <= Duration.zero ||
        value == _duration) {
      return;
    }
    _duration = value;
    if ((_loopEnd ?? _loopStart ?? Duration.zero) > value) _clearLoopPoints();
    if (track.duration == Duration.zero) {
      unawaited(library.updateDuration(track.id, value));
    }
    if (position > value) _position.value = value;
    if (!_loading) _publish();
  }

  void _onPlaying(bool value) {
    if (_disposed || !_sourceReady || _loading || value == _playing) return;
    _playing = value;
    _publish();
    if (!value) unawaited(flush());
  }

  void _onInterruption(AudioInterruptionEvent event) {
    if (!event.begin) {
      unawaited(
        resumeAfterInterruption(
          shouldResume: event.type != AudioInterruptionType.unknown,
        ),
      );
    } else if (Platform.isIOS || event.type != AudioInterruptionType.unknown) {
      // iOS reports whether to resume only when the interruption ends.
      unawaited(pauseForInterruption());
    } else {
      unawaited(pause());
    }
  }

  void _onComplete() {
    if (!_sourceReady || _loading) return;
    final generation = _sourceGeneration;
    unawaited(
      _run(() async {
        if (generation != _sourceGeneration || !_sourceReady) return;
        if (isAbLoopActive) {
          await _seek(_loopStart!);
          await engine.play();
          _playing = true;
          _publish();
        } else if (_repeat == RepeatMode.one) {
          await _seek(Duration.zero);
          await engine.play();
          _playing = true;
          _publish();
        } else if (!await _promoteCrossfade()) {
          await _advance(allowSkip: true);
        }
        await flush();
      }),
    );
  }

  void _onError() {
    if (!_sourceReady || _loading) return;
    final generation = _sourceGeneration;
    unawaited(
      _run(() async {
        if (generation != _sourceGeneration || !_sourceReady) return;
        final skip = _maySkip ? _nextIndex() : null;
        _sourceReady = false;
        _playing = false;
        _error = "Couldn't play this file";
        _publish();
        await _release();
        if (skip != null && skip != _index) {
          await _load(skip, allowErrorSkip: false);
        }
        await flush();
      }),
    );
  }

  void _onLibraryChanged() {
    if (_queue.isNotEmpty && !listEquals(_lastQueue, queue)) _publish();
  }

  void _publish() {
    _lastQueue = queue;
    if (!_disposed) notifyListeners();
  }

  String? takeError() {
    final error = _error;
    _error = null;
    return error;
  }

  Future<void> _run(Future<void> Function() command) {
    final result = _commands.then((_) async {
      if (_disposed) return;
      try {
        await command();
      } catch (_) {
        _resumeAfterInterruption = false;
        _sourceReady = false;
        _loading = false;
        _playing = false;
        _error = "Couldn't play this file";
        await _release();
        _publish();
      }
    });
    _commands = result;
    return result;
  }

  Future<void> flush() {
    final snapshot = PlayerSnapshot(
      queue: _queue.map((item) => item.id).toList(),
      baseQueue: _baseQueue.map((item) => item.id).toList(),
      currentIndex: _index,
      position: position,
      shuffle: _shuffle,
      repeat: _repeat,
      queueTitle: _queueTitle,
      speed: _speed,
    );
    _lastWrite.reset();
    _writes = _writes.then((_) async {
      try {
        await library.store.savePlayer(snapshot);
      } catch (_) {
        if (!_disposed) {
          library.reportWarning('Playback state could not be saved.');
        }
      }
    });
    return _writes;
  }

  Future<void> onInactive() => flush();

  @override
  void dispose() {
    _disposed = true;
    library.removeListener(_onLibraryChanged);
    library.removeTracksRemovedListener(removeFromLibrary);
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(
      _commands.whenComplete(() async {
        await flush();
        await engine.dispose();
        _position.dispose();
      }),
    );
    super.dispose();
  }
}
