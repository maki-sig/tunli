import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunli/data/library_store.dart';
import 'package:tunli/models/player_snapshot.dart';
import 'package:tunli/playback/player_controller.dart';
import 'package:tunli/state/library_controller.dart';

import 'support/fixtures.dart';

void main() {
  final a = testTrack('a', seconds: 120);
  final b = testTrack('b', seconds: 80);
  final c = testTrack('c', seconds: 60);
  final tracks = [a, b, c];

  late InMemoryLibraryStore store;
  late LibraryController library;
  late _CrossfadeEngine engine;
  late PlayerController player;

  setUp(() async {
    store = InMemoryLibraryStore(tracks: tracks);
    library = LibraryController(store);
    await library.load();
    engine = _CrossfadeEngine();
    player = PlayerController(engine, library, random: Random(2));
  });

  tearDown(() {
    player.dispose();
    library.dispose();
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test(
    'A-B loop rejects invalid points, rewinds once and clears on track change',
    () async {
      const start = Duration(seconds: 10);
      const end = Duration(seconds: 20);
      expect(player.setLoopA(), isFalse);
      await player.playTrack(a, sourceQueue: tracks, queueTitle: 'Tracks');
      expect(player.setLoopB(), isFalse);
      await player.seek(start);
      expect(player.setLoopA(), isTrue);
      await player.seek(start + const Duration(milliseconds: 499));
      expect(player.setLoopB(), isFalse);
      await player.seek(end);
      expect(player.setLoopB(), isTrue);
      expect(player.abLoop, (start, end));

      final seeks = engine.seekCalls.length;
      engine.positions
        ..add(end)
        ..add(end + const Duration(milliseconds: 250));
      await settle();
      expect(engine.seekCalls.skip(seeks), [start]);
      expect(player.position, start);
      expect(player.isPlaying, isTrue);

      await player.seek(end);
      expect(player.position, start);
      player.clearAbLoop();
      expect(player.abLoop, (null, null));
      engine.positions.add(end);
      await settle();
      expect(player.position, end);

      expect(player.setLoopA(), isTrue);
      await player.seek(end + const Duration(seconds: 2));
      expect(player.setLoopB(), isTrue);
      await player.next();
      expect(player.current, b);
      expect(player.abLoop, (null, null));
    },
  );

  test(
    'A-B loop resumes from A on natural completion at the track end',
    () async {
      const start = Duration(seconds: 110);
      await player.playTrack(a, sourceQueue: tracks, queueTitle: 'Tracks');
      await player.seek(start);
      expect(player.setLoopA(), isTrue);
      await player.seek(a.duration);
      expect(player.setLoopB(), isTrue);
      await player.seek(start);
      final seeks = engine.seekCalls.length;
      engine.positions.add(a.duration);
      engine.complete();
      await settle();
      expect(player.current, a);
      expect(player.position, start);
      expect(engine.seekCalls.skip(seeks), [start]);
      expect(player.isPlaying, isTrue);
      expect(engine.active, isTrue);
    },
  );

  test(
    'crossfade overlaps the next track and promotes without restarting it',
    () async {
      await player.playTrack(a, sourceQueue: tracks, queueTitle: 'Tracks');
      player.crossfadeDuration = const Duration(seconds: 5);
      engine.positions.add(const Duration(seconds: 114));
      await settle();
      expect(engine.overlaps, isEmpty);

      engine.positions.add(const Duration(seconds: 115));
      await settle();
      expect(engine.overlaps, [b.filePath]);
      expect(player.current, a);
      engine.positions.add(const Duration(milliseconds: 117500));
      await settle();
      expect(engine.gains, [.5]);

      engine.complete();
      await settle();
      expect(player.current, b);
      expect(player.isPlaying, isTrue);
      expect(player.position, const Duration(seconds: 5));
      expect(player.duration, b.duration);
      expect(engine.sourceCalls, [a.filePath]);
    },
  );

  test(
    'crossfade off keeps natural advancement and failed overlap falls back',
    () async {
      await player.playTrack(a, sourceQueue: tracks, queueTitle: 'Tracks');
      engine.positions.add(const Duration(seconds: 118));
      await settle();
      expect(engine.overlaps, isEmpty);
      engine.complete();
      await settle();
      expect(engine.sourceCalls, [a.filePath, b.filePath]);

      player.crossfadeDuration = const Duration(seconds: 7);
      engine.rejectOverlap = true;
      engine.positions.add(const Duration(seconds: 74));
      await settle();
      engine.positions.add(const Duration(seconds: 77));
      await settle();
      expect(engine.overlaps, [c.filePath]);
      expect(player.current, b);
      engine.complete();
      await settle();
      expect(player.current, c);
      expect(engine.sourceCalls.last, c.filePath);
    },
  );

  test('crossfade pauses, cancels for scrubs and manual skip, and respects loop modes', () async {
    player.crossfadeDuration = const Duration(seconds: 20);
    expect(player.crossfadeDuration, const Duration(seconds: 12));
    await player.playTrack(a, sourceQueue: tracks, queueTitle: 'Tracks');
    await player.setRepeat(RepeatMode.one);
    engine.positions.add(const Duration(seconds: 112));
    await settle();
    expect(engine.overlaps, isEmpty);
    await player.setRepeat(RepeatMode.off);
    await player.seek(const Duration(seconds: 5));
    expect(player.setLoopA(), isTrue);
    await player.seek(const Duration(seconds: 20));
    expect(player.setLoopB(), isTrue);
    engine.positions.add(const Duration(seconds: 111));
    await settle();
    expect(engine.overlaps, isEmpty);
    player.clearAbLoop();

    engine.positions.add(const Duration(seconds: 110));
    await settle();
    expect(engine.overlaps, [b.filePath]);
    await player.pause();
    engine.positions.add(const Duration(seconds: 114));
    await settle();
    expect(engine.gains, isEmpty);
    await player.play();
    engine.positions.add(const Duration(seconds: 115));
    await settle();
    expect(engine.gains, [.5]);

    await player.seek(const Duration(seconds: 10));
    expect(engine.cancellations, 1);
    engine.positions.add(const Duration(seconds: 115));
    await settle();
    await player.next();
    expect(player.current, b);
    expect(engine.cancellations, 2);
    expect(engine.sourceCalls, [a.filePath, b.filePath]);

    await player.next();
    engine.positions.add(const Duration(seconds: 59));
    await settle();
    expect(engine.overlaps, [b.filePath, b.filePath]);
  });

  test(
    'relative skips serialize, clamp, and save the final position',
    () async {
      expect(player.canSeek, isFalse);
      await player.skipForward();
      expect(engine.seekCalls, isEmpty);
      await player.playTrack(a, sourceQueue: tracks, queueTitle: 'Tracks');
      expect(player.canSeek, isTrue);

      await Future.wait([
        player.skipForward(),
        player.skipForward(),
        player.skipBackward(),
      ]);
      expect(engine.seekCalls.map((time) => time.inSeconds), [10, 20, 10]);
      await player.skipBackward(const Duration(seconds: 30));
      expect(player.position, Duration.zero);
      await player.skipForward(const Duration(minutes: 5));
      expect(player.position, a.duration);
      expect(store.snapshot?.position, a.duration);

      await Future.wait([player.next(), player.skipBackward()]);
      expect(player.current, b);
      expect(player.position, Duration.zero);
      expect(engine.seekCalls.last, a.duration);
    },
  );

  test(
    'uses only the source queue and respects manual navigation boundaries',
    () async {
      await player.playTrack(b, sourceQueue: [c, b], queueTitle: 'Genre: Jazz');
      expect(player.queue, [c, b]);
      expect(player.currentIndex, 1);
      expect(player.queueTitle, 'Genre: Jazz');
      expect(engine.active, isTrue);
      await player.next();
      expect(player.current, b);
      expect(player.isPlaying, isFalse);
      expect(player.position, Duration.zero);
      await player.previous();
      expect(player.current, c);
      await player.seek(const Duration(seconds: 8));
      final sources = engine.sourceCalls.length;
      await player.previous();
      expect(engine.sourceCalls, hasLength(sources));
      expect(engine.seekCalls.last, Duration.zero);
      await player.previous();
      expect(player.current, c);
      await player.cycleRepeat();
      await player.previous();
      expect(player.current, b);
    },
  );

  test('repeat off stops, repeat all wraps, repeat one restarts and manual next advances', () async {
    await player.playTrack(c, sourceQueue: tracks, queueTitle: 'Tracks');
    engine.complete();
    await settle();
    expect(player.current, c);
    expect(player.isPlaying, isFalse);
    expect(engine.seekCalls.last, Duration.zero);
    await player.cycleRepeat();
    await player.togglePlayback();
    engine.complete();
    await settle();
    expect(player.current, a);
    expect(player.isPlaying, isTrue);
    await player.cycleRepeat();
    final before = engine.playCalls;
    engine.complete();
    await settle();
    expect(player.current, a);
    expect(engine.playCalls, before + 1);
    await player.next();
    expect(player.current, b);
  });

  test('shuffle keeps current first and restores base order and duplicate identity', () async {
    await player.playTrack(b, sourceQueue: tracks, queueTitle: 'Tracks');
    await player.toggleShuffle();
    expect(player.currentIndex, 0);
    expect(player.queue.first, b);
    expect(player.queue, unorderedEquals(tracks));
    expect(player.baseQueue, tracks);
    await player.playNext(b);
    await player.jump(1);
    await player.toggleShuffle();
    expect(player.queue, [a, b, b, c]);
    expect(player.currentIndex, 2);
  });

  test(
    'queue inserts, jumps, removes and library deletion stay synchronized',
    () async {
      await player.playTrack(a, sourceQueue: [a, b], queueTitle: 'Tracks');
      await player.playNext(c);
      await player.addToQueue(b);
      expect(player.queue, [a, c, b, b]);
      await player.removeFromQueue(2);
      expect(player.queue, [a, c, b]);
      await player.jump(1);
      expect(player.current, c);
      await player.removeFromQueue(0);
      expect(player.currentIndex, 0);
      await library.remove(c.id);
      expect(player.current, isNull);
      expect(player.queue, [b]);
      expect(engine.active, isFalse);
      await player.jump(0);
      await player.removeFromQueue(0);
      expect(player.current, isNull);
      expect(player.baseQueue, isEmpty);
    },
  );

  test(
    'queue reordering preserves position and persists the active index',
    () async {
      await player.playTrack(a, sourceQueue: tracks, queueTitle: 'Tracks');
      await player.seek(const Duration(seconds: 20));

      await player.reorderQueue(2, 0);
      expect(player.queue, [c, a, b]);
      expect(player.baseQueue, [c, a, b]);
      expect(player.current, a);
      expect(player.currentIndex, 1);

      await player.reorderQueue(1, 2);
      expect(player.queue, [c, b, a]);
      expect(player.currentIndex, 2);
      expect(player.isPlaying, isTrue);
      expect(player.position, const Duration(seconds: 20));
      expect(engine.sourceCalls, [a.filePath]);
      expect(store.snapshot?.queue, ['c', 'b', 'a']);
      expect(store.snapshot?.baseQueue, ['c', 'b', 'a']);
      expect(store.snapshot?.currentIndex, 2);
    },
  );

  test(
    'reordering duplicates follows the identity of the playing copy',
    () async {
      await player.playTrack(a, sourceQueue: [a, b], queueTitle: 'Tracks');
      await player.playNext(b);
      await player.jump(2);
      final playing = player.queueEntryIdentity(2);
      final other = player.queueEntryIdentity(1);

      await player.reorderQueue(2, 0);
      expect(player.queue, [b, a, b]);
      expect(player.baseQueue, [b, a, b]);
      expect(player.currentIndex, 0);
      expect(player.queueEntryIdentity(0), same(playing));
      expect(player.queueEntryIdentity(2), same(other));
      expect(engine.sourceCalls, [a.filePath, b.filePath]);
    },
  );

  test('shuffle reorders the active queue and restores source order', () async {
    await player.playTrack(a, sourceQueue: tracks, queueTitle: 'Tracks');
    await player.toggleShuffle();
    final source = player.baseQueue;

    await player.reorderQueue(0, 2);
    expect(player.queue.last, a);
    expect(player.baseQueue, source);

    await player.toggleShuffle();
    expect(player.queue, source);
    expect(player.current, a);
  });

  test(
    'queue actions prepare a paused track when the player is empty',
    () async {
      await player.addToQueue(a);
      expect(player.current, a);
      expect(player.isPlaying, isFalse);
      await player.playNext(c);
      await player.addToQueue(b);
      expect(player.queue, [a, c, b]);
      expect(engine.playCalls, 0);
      await player.togglePlayback();
      expect(player.isPlaying, isTrue);
    },
  );

  test('restores paused, clamps time and preserves the selected index after missing IDs', () async {
    store.snapshot = const PlayerSnapshot(
      queue: ['missing', 'b', 'a'],
      baseQueue: ['a', 'b', 'missing'],
      currentIndex: 1,
      position: Duration(minutes: 11),
      shuffle: true,
      repeat: RepeatMode.one,
      queueTitle: 'Album: Night Forms',
      speed: 1.25,
    );
    await player.restore();
    expect(player.current, b);
    expect(player.currentIndex, 0);
    expect(player.position, b.duration);
    expect(engine.seekCalls, [b.duration]);
    expect(engine.playCalls, 0);
    expect(player.shuffle, isTrue);
    expect(player.repeat, RepeatMode.one);
    expect(player.speed, 1.25);
    expect(engine.rate, 1.25);
    await player.togglePlayback();
    expect(engine.rate, 1.25);
  });

  test('speed changes in place and is reapplied on the next track', () async {
    await player.playTrack(a, sourceQueue: tracks, queueTitle: 'Tracks');
    const position = Duration(seconds: 12);
    await player.seek(position);

    expect(await player.setSpeed(1.5), isTrue);
    expect(engine.rate, 1.5);
    expect(player.speed, 1.5);
    expect(player.position, position);
    expect(player.isPlaying, isTrue);
    expect(engine.sourceCalls, [a.filePath]);
    expect(engine.playCalls, 1);
    expect(engine.pauseCalls, 0);
    expect(store.snapshot?.speed, 1.5);

    await player.next();
    expect(player.current, b);
    expect(engine.rate, 1.5);
    expect(await player.setSpeed(0.1), isTrue);
    expect(engine.rate, 0.5);
    expect(await player.setSpeed(4), isTrue);
    expect(store.snapshot?.speed, 2.0);
  });

  test(
    'rate failure preserves the saved speed and leaves audio playing',
    () async {
      await player.playTrack(a, sourceQueue: tracks, queueTitle: 'Tracks');
      expect(await player.setSpeed(1.25), isTrue);
      engine.rejectRate = true;
      expect(await player.setSpeed(2), isFalse);
      expect(player.speed, 1.25);
      expect(engine.rate, 1.25);
      expect(store.snapshot?.speed, 1.25);
      expect(engine.sourceCalls, [a.filePath]);
      expect(engine.active, isTrue);

      await player.next();
      expect(player.current, b);
      expect(player.isPlaying, isTrue);
      expect(player.speed, 1.25);
      expect(player.takeError(), 'Playback speed could not be applied.');
    },
  );

  test('snapshot JSON defaults legacy speed and round-trips new speeds', () {
    final json = <String, dynamic>{
      'queue': <String>[],
      'baseQueue': <String>[],
      'currentIndex': -1,
    };
    expect(PlayerSnapshot.fromJson(json).speed, 1.0);
    expect(PlayerSnapshot.fromJson({...json, 'speed': 2}).speed, 2.0);
    expect(PlayerSnapshot.fromJson({...json, 'speed': 0}).speed, 0.5);
    expect(PlayerSnapshot.fromJson({...json, 'speed': 'invalid'}).speed, 1.0);
    final snapshot = PlayerSnapshot.fromJson({...json, 'speed': 1.75});
    expect(PlayerSnapshot.fromJson(snapshot.toJson()).speed, 1.75);
  });

  test('engine duration fills a missing tag and is persisted', () async {
    final unknown = testTrack('unknown', seconds: 0);
    await library.add(unknown);
    engine.measuredDuration = const Duration(seconds: 18);
    await player.playTrack(
      unknown,
      sourceQueue: [unknown],
      queueTitle: 'Tracks',
    );
    await library.flush();
    expect(player.duration, engine.measuredDuration);
    expect((await store.load()).last.duration, engine.measuredDuration);
  });

  test('an automatic error skips one file and a broken queue stops', () async {
    await player.playTrack(a, sourceQueue: tracks, queueTitle: 'Tracks');
    engine.brokenPaths.addAll([b.filePath, c.filePath]);
    engine.complete();
    await settle();
    expect(engine.sourceCalls, [a.filePath, b.filePath, c.filePath]);
    expect(player.isPlaying, isFalse);
    expect(player.takeError(), "Couldn't play this file");
    expect(library.tracks, tracks);
  });
}

class _CrossfadeEngine extends FakeAudioEngine {
  final overlaps = <String>[];
  final gains = <double>[];
  bool rejectOverlap = false;
  bool _overlapping = false;
  int cancellations = 0;

  @override
  Future<bool> startCrossfade(String filePath, double rate) async {
    overlaps.add(filePath);
    return _overlapping = !rejectOverlap;
  }

  @override
  Future<void> setCrossfadeProgress(double progress) async =>
      gains.add(progress);

  @override
  Future<({Duration position, Duration? duration})?> finishCrossfade() async {
    if (!_overlapping) return null;
    _overlapping = false;
    active = true;
    return (position: const Duration(seconds: 5), duration: null);
  }

  @override
  Future<void> cancelCrossfade() async {
    if (_overlapping) cancellations++;
    _overlapping = false;
  }

  @override
  Future<void> clearSource() async {
    await cancelCrossfade();
    await super.clearSource();
  }
}
