import 'dart:async';

import 'package:tunli/models/track.dart';
import 'package:tunli/playback/audio_engine.dart';

Track testTrack(
  String id, {
  String? title,
  String artist = 'The Signals',
  String album = 'Night Forms',
  String genre = 'Electronic',
  bool favorite = false,
  int seconds = 100,
  int? number,
  int addedDay = 1,
  String? artPath,
  String? lyricsPath,
  bool? labelsFromFilename = false,
}) => Track(
  labelsFromFilename: labelsFromFilename,
  id: id,
  title: title ?? id,
  artist: artist,
  album: album,
  genre: genre,
  duration: Duration(seconds: seconds),
  trackNumber: number,
  filePath: '/music/$id.wav',
  artPath: artPath,
  lyricsPath: lyricsPath,
  fileSize: 1024,
  sourceFingerprint: '$id.wav:1024',
  addedAt: DateTime.utc(2026, 1, addedDay),
  favorite: favorite,
);

class FakeAudioEngine extends AudioEngine {
  final positions = StreamController<Duration>.broadcast(sync: true);
  final durations = StreamController<Duration>.broadcast(sync: true);
  final completions = StreamController<void>.broadcast(sync: true);
  final playing = StreamController<bool>.broadcast(sync: true);
  final errors = StreamController<String>.broadcast(sync: true);
  final sourceCalls = <String>[];
  final seekCalls = <Duration>[];
  final rateCalls = <double>[];
  final brokenPaths = <String>{};
  Duration? measuredDuration;
  int playCalls = 0, pauseCalls = 0;
  bool active = false;
  bool rejectRate = false;
  double rate = 1.0;

  @override
  Stream<Duration> get positionStream => positions.stream;
  @override
  Stream<Duration> get durationStream => durations.stream;
  @override
  Stream<void> get completeStream => completions.stream;
  @override
  Stream<bool> get playingStream => playing.stream;
  @override
  Stream<String> get errorStream => errors.stream;

  @override
  Future<void> setSource(String filePath) async {
    sourceCalls.add(filePath);
    if (brokenPaths.contains(filePath)) throw StateError('Broken audio');
  }

  @override
  Future<Duration?> sourceDuration() async => measuredDuration;

  @override
  Future<void> play() async {
    playCalls++;
    active = true;
    playing.add(true);
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    active = false;
    playing.add(false);
  }

  @override
  Future<void> clearSource() async {
    active = false;
    rate = 1.0;
  }

  @override
  Future<void> seek(Duration position) async => seekCalls.add(position);

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setPlaybackRate(double rate) async {
    rateCalls.add(rate);
    if (rejectRate) throw StateError('Playback rate unavailable');
    this.rate = rate;
  }

  void complete() {
    active = false;
    playing.add(false);
    completions.add(null);
  }

  @override
  Future<void> dispose() async {
    await Future.wait([
      positions.close(),
      durations.close(),
      completions.close(),
      playing.close(),
      errors.close(),
    ]);
  }
}
