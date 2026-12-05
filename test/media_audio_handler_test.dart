import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunli/data/library_store.dart';
import 'package:tunli/models/player_snapshot.dart';
import 'package:tunli/playback/media_audio_handler.dart';
import 'package:tunli/playback/player_controller.dart';
import 'package:tunli/state/library_controller.dart';

import 'support/fixtures.dart';

void main() {
  final first = testTrack('first', artPath: '/art/cover #1.png');
  final second = testTrack('second');
  final tracks = [first, second];
  late InMemoryLibraryStore store;
  late LibraryController library;
  late FakeAudioEngine engine;
  late PlayerController player;

  setUp(() async {
    store = InMemoryLibraryStore(tracks: tracks);
    library = LibraryController(store);
    await library.load();
    engine = FakeAudioEngine();
    player = PlayerController(engine, library);
  });

  tearDown(() {
    player.dispose();
    library.dispose();
  });

  test(
    'publishes restored metadata and forwards system transport controls',
    () async {
      store.snapshot = const PlayerSnapshot(
        queue: ['first', 'second'],
        baseQueue: ['first', 'second'],
        currentIndex: 0,
        position: Duration(seconds: 5),
        shuffle: false,
        repeat: RepeatMode.off,
        queueTitle: 'Tracks',
      );
      await player.restore();
      final handler = MediaAudioHandler(player);
      final item = handler.mediaItem.value!;
      expect(item.title, first.title);
      expect(item.artist, first.artist);
      expect(item.album, first.album);
      expect(item.duration, first.duration);
      expect(item.artUri, Uri.file(first.artPath!));
      expect(
        handler.playbackState.value.updatePosition,
        const Duration(seconds: 5),
      );
      expect(handler.playbackState.value.playing, isFalse);
      expect(handler.queue.value.map((item) => item.id), ['first', 'second']);

      await Future.wait([handler.play(), handler.play()]);
      expect(engine.playCalls, 1);
      expect(handler.playbackState.value.controls, [
        MediaControl.skipToPrevious,
        MediaControl.pause,
        MediaControl.skipToNext,
        MediaControl.stop,
      ]);
      expect(handler.playbackState.value.androidCompactActionIndices, [
        0,
        1,
        2,
      ]);
      expect(handler.playbackState.value.systemActions, {MediaAction.seek});

      await player.seek(const Duration(seconds: 20));
      expect(
        handler.playbackState.value.updatePosition,
        const Duration(seconds: 20),
      );
      await handler.seek(const Duration(seconds: 4));
      await handler.fastForward();
      await handler.rewind();
      expect(engine.seekCalls.last, const Duration(seconds: 4));
      await handler.skipToNext();
      expect(handler.mediaItem.value?.id, second.id);
      expect(handler.playbackState.value.queueIndex, 1);
      await handler.skipToPrevious();
      expect(handler.mediaItem.value?.id, first.id);

      await Future.wait([handler.pause(), handler.pause()]);
      expect(engine.pauseCalls, 1);
      expect(handler.playbackState.value.playing, isFalse);
      expect(handler.playbackState.value.controls, [
        MediaControl.skipToPrevious,
        MediaControl.play,
        MediaControl.skipToNext,
        MediaControl.stop,
      ]);
      expect(handler.playbackState.value.androidCompactActionIndices, [
        0,
        1,
        2,
      ]);
      expect(handler.playbackState.value.systemActions, {MediaAction.seek});
    },
  );

  test('advertises seek only after the active source has a duration', () async {
    final track = testTrack('unknown-length', seconds: 0);
    await library.add(track);
    final handler = MediaAudioHandler(player);
    expect(handler.playbackState.value.controls, isEmpty);
    expect(handler.playbackState.value.systemActions, isEmpty);

    await player.playTrack(track, sourceQueue: [track], queueTitle: 'Tracks');
    expect(player.isPlaying, isTrue);
    expect(handler.playbackState.value.systemActions, isEmpty);

    engine.durations.add(const Duration(seconds: 5));
    expect(handler.playbackState.value.systemActions, {MediaAction.seek});
    await handler.stop();
    expect(handler.playbackState.value.controls, isEmpty);
    expect(handler.playbackState.value.systemActions, isEmpty);
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.idle,
    );
  });

  test(
    'requests foreground cleanup only when the source is released',
    () async {
      var releases = 0;
      final handler = MediaAudioHandler(
        player,
        onPlaybackReleased: () async {
          releases++;
        },
      );
      expect(releases, 0);

      await player.playTrack(first, sourceQueue: tracks, queueTitle: 'Tracks');
      await handler.pause();
      expect(releases, 0);

      await player.stop();
      await player.stop();
      expect(releases, 1);

      await handler.play();
      await handler.onTaskRemoved();
      expect(releases, 2);
    },
  );

  test('publishes playback mode changes and live metadata edits', () async {
    final handler = MediaAudioHandler(player);
    await player.playTrack(first, sourceQueue: tracks, queueTitle: 'Tracks');
    await handler.setSpeed(1.5);
    await handler.setShuffleMode(AudioServiceShuffleMode.all);
    await handler.setRepeatMode(AudioServiceRepeatMode.one);
    expect(handler.playbackState.value.speed, 1.5);
    expect(
      handler.playbackState.value.shuffleMode,
      AudioServiceShuffleMode.all,
    );
    expect(handler.playbackState.value.repeatMode, AudioServiceRepeatMode.one);

    await library.updateTrackDetails(
      first.id,
      title: 'Edited title',
      artist: 'Edited artist',
      album: first.album,
      genre: first.genre,
      removeArt: true,
    );
    expect(handler.mediaItem.value?.title, 'Edited title');
    expect(handler.mediaItem.value?.artist, 'Edited artist');
    expect(handler.mediaItem.value?.artUri, isNull);
    expect(handler.queue.value.first.title, 'Edited title');
    expect(engine.sourceCalls, [first.filePath]);
    expect(handler.playbackState.value.playing, isTrue);

    await player.clearQueue();
    expect(handler.queue.value, isEmpty);
    expect(handler.mediaItem.value, isNull);
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.idle,
    );
  });

  test('task removal stops the session and keeps the saved position', () async {
    final handler = MediaAudioHandler(player);
    const position = Duration(seconds: 13);
    await player.playTrack(first, sourceQueue: tracks, queueTitle: 'Tracks');
    await handler.seek(position);
    await handler.onTaskRemoved();
    expect(engine.active, isFalse);
    expect(store.snapshot?.position, position);
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.idle,
    );
    expect(handler.mediaItem.value, isNull);

    await player.play();
    expect(engine.active, isTrue);
    expect(handler.playbackState.value.updatePosition, position);
  });

  test(
    'interruptions resume only if playback was active and still wanted',
    () async {
      final handler = MediaAudioHandler(player);
      await player.playTrack(first, sourceQueue: tracks, queueTitle: 'Tracks');
      await handler.seek(const Duration(seconds: 8));
      await player.pauseForInterruption();
      expect(handler.playbackState.value.playing, isFalse);
      await player.resumeAfterInterruption(shouldResume: true);
      expect(handler.playbackState.value.playing, isTrue);
      expect(
        handler.playbackState.value.updatePosition,
        const Duration(seconds: 8),
      );

      await player.pauseForInterruption();
      await player.resumeAfterInterruption(shouldResume: false);
      expect(handler.playbackState.value.playing, isFalse);
      await player.resumeAfterInterruption(shouldResume: true);
      expect(handler.playbackState.value.playing, isFalse);

      await handler.play();
      await player.pauseForInterruption();
      await handler.pause();
      await player.resumeAfterInterruption(shouldResume: true);
      expect(handler.playbackState.value.playing, isFalse);
      expect(engine.playCalls, 3);
    },
  );
}
