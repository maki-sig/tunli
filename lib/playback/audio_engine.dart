import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart' show AudioSession;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, listEquals;

import 'equalizer.dart';

abstract class AudioEngine {
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<void> get completeStream;
  Stream<bool> get playingStream;
  Stream<String> get errorStream;
  EqualizerControl? get equalizer => null;

  Future<void> setSource(String filePath);
  Future<Duration?> sourceDuration() async => null;
  Future<void> play();
  Future<void> pause();
  Future<void> pauseForInterruption() => pause();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> setPlaybackRate(double rate) async {}
  Future<bool> startCrossfade(String filePath, double rate) async => false;
  Future<void> setCrossfadeProgress(double progress) async {}
  Future<({Duration position, Duration? duration})?> finishCrossfade() async =>
      null;
  Future<void> cancelCrossfade() async {}
  Future<void> clearSource() => pause();
  Future<void> dispose();
}

class AudioPlayersEngine extends AudioEngine {
  AudioPlayersEngine({this._androidAudioSession}) {
    _active = _createPlayer();
  }

  late _EnginePlayer _active;
  _EnginePlayer? _incoming;
  final AudioSession? _androidAudioSession;
  late final CachedEqualizer? _equalizer =
      defaultTargetPlatform == TargetPlatform.android
      ? CachedEqualizer(AndroidEqualizer.follow(() => _active.player.playerId))
      : null;

  @override
  EqualizerControl? get equalizer => _equalizer;

  final _positions = StreamController<Duration>.broadcast(sync: true);
  final _durations = StreamController<Duration>.broadcast(sync: true);
  final _completions = StreamController<void>.broadcast(sync: true);
  final _playing = StreamController<bool>.broadcast(sync: true);
  final _errors = StreamController<String>.broadcast();
  bool _hasAudioFocus = false;
  double _volume = 1;

  _EnginePlayer _createPlayer() {
    final player = AudioPlayer();
    final slot = _EnginePlayer(player);
    player.positionUpdater = TimerPositionUpdater(
      getPosition: player.getCurrentPosition,
      interval: const Duration(milliseconds: 200),
    );
    slot.subscriptions.addAll([
      player.onPositionChanged.listen((value) {
        if (identical(_active, slot)) _positions.add(value);
      }),
      player.onPlayerStateChanged.listen((state) {
        if (identical(_active, slot)) {
          _playing.add(state == PlayerState.playing);
        }
      }),
      player.eventStream.listen(
        (event) {
          if (!identical(_active, slot)) return;
          switch (event.eventType) {
            case AudioEventType.duration:
              if (event.duration case final duration?) _durations.add(duration);
            case AudioEventType.complete:
              _completions.add(null);
            default:
              break;
          }
        },
        onError: (Object error, StackTrace stack) {
          if (identical(_active, slot)) {
            _errors.add(error.toString());
          } else {
            slot.failed = true;
          }
        },
      ),
    ]);
    return slot;
  }

  @override
  Stream<Duration> get positionStream => _positions.stream;
  @override
  Stream<Duration> get durationStream => _durations.stream;
  @override
  Stream<void> get completeStream => _completions.stream;
  @override
  Stream<bool> get playingStream => _playing.stream;
  @override
  Stream<String> get errorStream => _errors.stream;

  Future<void> _load(_EnginePlayer slot, String filePath) async {
    if (!await File(filePath).exists()) {
      throw const FileSystemException('Audio file missing');
    }
    final player = slot.player;
    if (!slot.configured) {
      await player.setReleaseMode(ReleaseMode.stop);
      if (Platform.isAndroid) {
        await player.setAudioContext(
          AudioContext(
            android: AudioContextAndroid(
              audioFocus:
                  _androidAudioSession == null && identical(slot, _active)
                  ? AndroidAudioFocus.gain
                  : AndroidAudioFocus.none,
            ),
          ),
        );
      }
      slot.configured = true;
    }
    await player.setSource(DeviceFileSource(filePath));
  }

  @override
  Future<void> setSource(String filePath) async {
    final slot = _active;
    await _load(slot, filePath);
    slot.freshSource = true;
  }

  @override
  Future<Duration?> sourceDuration() => _active.player.getDuration();

  @override
  Future<void> play() async {
    final session = _androidAudioSession;
    if (session != null && !_hasAudioFocus) {
      if (!await session.setActive(true)) {
        await session.setActive(false);
        throw StateError('Audio focus was unavailable');
      }
      _hasAudioFocus = true;
    }
    final active = _active;
    final control = _equalizer;
    final settings = active.freshSource && control != null
        ? control.lastKnown ?? await _readEqualizer(control)
        : null;
    if (settings != null && settings.enabled) {
      active.mutedForEqualizer = true;
      try {
        await active.player.setVolume(0);
        await _applyEqualizer(
          AndroidEqualizer(active.player.playerId),
          settings,
        );
        await active.player.resume();
      } finally {
        active.mutedForEqualizer = false;
        await active.player.setVolume(_volume);
      }
    } else {
      await active.player.resume();
    }
    active.freshSource = false;
    await _incoming?.player.resume();
  }

  @override
  Future<void> pause() async {
    try {
      await pauseForInterruption();
    } finally {
      await _releaseAudioFocus();
    }
  }

  // Android retains its request while the interruption is in progress.
  @override
  Future<void> pauseForInterruption() async {
    await Future.wait([
      _active.player.pause(),
      if (_incoming case final incoming?) incoming.player.pause(),
    ]);
  }

  @override
  Future<void> seek(Duration position) => _active.player.seek(position);

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume;
    if (!_active.mutedForEqualizer) await _active.player.setVolume(volume);
  }

  @override
  Future<void> setPlaybackRate(double rate) async {
    await _active.player.setPlaybackRate(rate);
    if (_incoming case final incoming?) {
      try {
        await incoming.player.setPlaybackRate(rate);
      } catch (_) {
        incoming.failed = true;
      }
    }
  }

  @override
  Future<bool> startCrossfade(String filePath, double rate) async {
    final incoming = _createPlayer();
    _incoming = incoming;
    final player = incoming.player;
    try {
      await player.setVolume(0);
      await _load(incoming, filePath);

      if (_equalizer case final control?) {
        final settings = await _readEqualizer(control) ?? control.lastKnown;
        await _applyEqualizer(AndroidEqualizer(player.playerId), settings);
      }
      await player.resume();
      if (rate != 1.0) await player.setPlaybackRate(rate);
      if (!incoming.failed) return true;
    } catch (_) {
      // Continue the current track and let normal queue advance try the source.
    }
    await cancelCrossfade();
    return false;
  }

  Future<EqualizerSettings?> _readEqualizer(EqualizerControl control) async {
    try {
      return await control.read();
    } catch (_) {
      return null;
    }
  }

  Future<void> _applyEqualizer(
    EqualizerControl target,
    EqualizerSettings? settings,
  ) async {
    if (settings == null || !settings.enabled) return;
    try {
      final attached = await target.read();
      if (attached == null) return;

      // Android normally restores these settings during MediaPlayer preparation.
      if (attached.preset != settings.preset ||
          !listEquals(attached.bands, settings.bands)) {
        final preset = settings.preset;
        if (preset != null && attached.presets.contains(preset)) {
          await target.setPreset(preset);
        } else if (attached.bands.length == settings.bands.length) {
          for (final (index, band) in settings.bands.indexed) {
            await target.setBand(index, band.level);
          }
        }
      }
      if (!attached.enabled) await target.setEnabled(true);
    } catch (_) {
      // Some outputs do not support EQ. The player can still resume.
    }
  }

  @override
  Future<void> setCrossfadeProgress(double progress) async {
    final incoming = _incoming;
    if (incoming == null) return;
    if (incoming.failed || incoming.player.state == PlayerState.completed) {
      throw StateError('The next track could not overlap.');
    }
    await Future.wait([
      _active.player.setVolume(_volume * (1 - progress)),
      incoming.player.setVolume(_volume * progress),
    ]);
  }

  @override
  Future<({Duration position, Duration? duration})?> finishCrossfade() async {
    final incoming = _incoming;
    if (incoming == null ||
        incoming.failed ||
        incoming.player.state == PlayerState.completed) {
      await cancelCrossfade();
      return null;
    }
    final player = incoming.player;
    final Duration? duration;
    final Duration position;
    try {
      duration = await player.getDuration();
      position = await player.getCurrentPosition() ?? Duration.zero;
      await player.setVolume(_volume);
    } catch (_) {
      await cancelCrossfade();
      return null;
    }
    try {
      await _active.dispose();
    } catch (_) {
      // The outgoing player has finished. Keep the next source playing.
    }
    _active = incoming;
    _incoming = null;
    return (position: position, duration: duration);
  }

  @override
  Future<void> cancelCrossfade() async {
    final incoming = _incoming;
    if (incoming == null) return;
    _incoming = null;
    try {
      await incoming.dispose();
    } finally {
      await _active.player.setVolume(_volume);
    }
  }

  @override
  Future<void> clearSource() async {
    try {
      try {
        await cancelCrossfade();
      } finally {
        _active.freshSource = false;
        await _active.player.release();
      }
    } finally {
      await _releaseAudioFocus();
    }
  }

  Future<void> _releaseAudioFocus() async {
    if (!_hasAudioFocus) return;
    _hasAudioFocus = false;
    await _androidAudioSession!.setActive(false);
  }

  @override
  Future<void> dispose() async {
    try {
      try {
        await _incoming?.dispose();
      } finally {
        await _active.dispose();
      }
    } finally {
      await _releaseAudioFocus();
      await Future.wait([
        _positions.close(),
        _durations.close(),
        _completions.close(),
        _playing.close(),
        _errors.close(),
      ]);
    }
  }
}

class _EnginePlayer {
  _EnginePlayer(this.player);

  final AudioPlayer player;
  final subscriptions = <StreamSubscription<dynamic>>[];
  bool configured = false;
  bool freshSource = false;
  bool mutedForEqualizer = false;
  bool failed = false;

  Future<void> dispose() async {
    await Future.wait(
      subscriptions.map((subscription) => subscription.cancel()),
    );
    await player.dispose();
  }
}
