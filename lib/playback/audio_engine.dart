import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart' show AudioSession;
import 'package:audioplayers/audioplayers.dart';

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
  Future<void> clearSource() => pause();
  Future<void> dispose();
}

class AudioPlayersEngine extends AudioEngine {
  AudioPlayersEngine({this._androidAudioSession}) {
    _player.positionUpdater = TimerPositionUpdater(
      getPosition: _player.getCurrentPosition,
      interval: const Duration(milliseconds: 200),
    );
    _events = _player.eventStream.listen(
      (_) {},
      onError: (Object error, StackTrace stack) {
        _errors.add(error.toString());
      },
    );
  }

  final _player = AudioPlayer();
  final AudioSession? _androidAudioSession;
  @override
  late final EqualizerControl? equalizer = Platform.isAndroid
      ? AndroidEqualizer(_player.playerId)
      : null;
  final _errors = StreamController<String>.broadcast();
  late final StreamSubscription<AudioEvent> _events;
  bool _configured = false;
  bool _hasAudioFocus = false;

  @override
  Stream<Duration> get positionStream => _player.onPositionChanged;
  @override
  Stream<Duration> get durationStream => _player.onDurationChanged;
  @override
  Stream<void> get completeStream => _player.onPlayerComplete;
  @override
  Stream<bool> get playingStream =>
      _player.onPlayerStateChanged.map((state) => state == PlayerState.playing);
  @override
  Stream<String> get errorStream => _errors.stream;

  @override
  Future<void> setSource(String filePath) async {
    if (!await File(filePath).exists()) {
      throw const FileSystemException('Audio file missing');
    }
    if (!_configured) {
      await _player.setReleaseMode(ReleaseMode.stop);
      if (Platform.isAndroid) {
        await _player.setAudioContext(
          AudioContext(
            android: AudioContextAndroid(
              // Use one focus request so interruptions reach the controller.
              audioFocus: _androidAudioSession == null
                  ? AndroidAudioFocus.gain
                  : AndroidAudioFocus.none,
            ),
          ),
        );
      }
      _configured = true;
    }
    await _player.setSource(DeviceFileSource(filePath));
  }

  @override
  Future<Duration?> sourceDuration() => _player.getDuration();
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
    await _player.resume();
  }

  @override
  Future<void> pause() async {
    try {
      await _player.pause();
    } finally {
      await _releaseAudioFocus();
    }
  }

  // Android must retain its request to receive the focus-gain callback.
  @override
  Future<void> pauseForInterruption() => _player.pause();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);
  @override
  Future<void> setPlaybackRate(double rate) => _player.setPlaybackRate(rate);
  @override
  Future<void> clearSource() async {
    try {
      await _player.release();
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
    await _events.cancel();
    try {
      await _player.dispose();
    } finally {
      await _releaseAudioFocus();
      await _errors.close();
    }
  }
}
