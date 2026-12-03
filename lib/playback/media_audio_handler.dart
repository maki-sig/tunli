import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';

import '../models/player_snapshot.dart';
import '../models/track.dart';
import 'player_controller.dart';

class MediaAudioHandler extends BaseAudioHandler {
  MediaAudioHandler(this._player, {this._onPlaybackReleased}) {
    _player.addListener(_publish);
    _player.positionChanges.addListener(_onPosition);
    _publish();
  }

  final PlayerController _player;
  final Future<void> Function()? _onPlaybackReleased;
  final _positionInterval = Stopwatch()..start();
  List<Track> _lastQueue = const [];
  Track? _lastTrack;
  Duration? _lastDuration;

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> onTaskRemoved() => stop();

  @override
  Future<void> click([MediaButton button = MediaButton.media]) =>
      button == MediaButton.media
      ? _player.togglePlayback()
      : super.click(button);

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() => _player.next();

  @override
  Future<void> skipToPrevious() => _player.previous();

  @override
  Future<void> skipToQueueItem(int index) => _player.jump(index);

  @override
  Future<void> fastForward() => _player.skipForward();

  @override
  Future<void> rewind() => _player.skipBackward();

  @override
  Future<void> setSpeed(double speed) async {
    await _player.setSpeed(speed);
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) =>
      _player.setShuffle(shuffleMode != AudioServiceShuffleMode.none);

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) =>
      _player.setRepeat(switch (repeatMode) {
        AudioServiceRepeatMode.none => RepeatMode.off,
        AudioServiceRepeatMode.one => RepeatMode.one,
        AudioServiceRepeatMode.all ||
        AudioServiceRepeatMode.group => RepeatMode.all,
      });

  void _publish() {
    final tracks = _player.queue;
    if (!listEquals(_lastQueue, tracks)) {
      _lastQueue = tracks;
      queue.add(tracks.map(_item).toList(growable: false));
    }

    final active = _player.isSourceReady || _player.isLoading;
    final track = active ? _player.current : null;
    final duration = active ? _player.duration : null;
    if (!identical(track, _lastTrack) || duration != _lastDuration) {
      _lastTrack = track;
      _lastDuration = duration;
      mediaItem.add(track == null ? null : _item(track, duration));
    }

    final hasTrack = track != null;
    final playing = hasTrack && _player.isPlaying;
    final released =
        !hasTrack &&
        playbackState.value.processingState != AudioProcessingState.idle;
    playbackState.add(
      PlaybackState(
        processingState: !hasTrack
            ? AudioProcessingState.idle
            : _player.isLoading
            ? AudioProcessingState.loading
            : AudioProcessingState.ready,
        playing: playing,
        controls: hasTrack
            ? [
                MediaControl.skipToPrevious,
                playing ? MediaControl.pause : MediaControl.play,
                MediaControl.skipToNext,
                MediaControl.stop,
              ]
            : const [],
        androidCompactActionIndices: hasTrack ? const [0, 1, 2] : null,
        systemActions: {if (_player.canSeek) MediaAction.seek},
        updatePosition: hasTrack ? _player.position : Duration.zero,
        speed: _player.speed,
        queueIndex: hasTrack ? _player.currentIndex : null,
        shuffleMode: _player.shuffle
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        repeatMode: switch (_player.repeat) {
          RepeatMode.off => AudioServiceRepeatMode.none,
          RepeatMode.one => AudioServiceRepeatMode.one,
          RepeatMode.all => AudioServiceRepeatMode.all,
        },
      ),
    );
    final onPlaybackReleased = _onPlaybackReleased;
    if (released && onPlaybackReleased != null) {
      unawaited(onPlaybackReleased());
    }
    _positionInterval.reset();
  }

  void _onPosition() {
    if (_player.isPlaying &&
        _positionInterval.elapsed >= const Duration(seconds: 1)) {
      playbackState.add(
        playbackState.value.copyWith(updatePosition: _player.position),
      );
      _positionInterval.reset();
    }
  }

  static MediaItem _item(Track track, [Duration? measured]) {
    final duration = measured ?? track.duration;
    final artwork = track.artPath;
    return MediaItem(
      id: track.id,
      title: track.title,
      artist: track.artist,
      album: track.album,
      genre: track.genre,
      duration: duration > Duration.zero ? duration : null,
      artUri: artwork == null ? null : Uri.file(artwork),
    );
  }
}
