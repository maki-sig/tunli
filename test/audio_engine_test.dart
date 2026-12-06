import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunli/playback/audio_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Android starts fresh EQ sessions muted and restores volume', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const audio = MethodChannel('xyz.luan/audioplayers');
    const global = MethodChannel('xyz.luan/audioplayers.global');
    const globalEvents = MethodChannel('xyz.luan/audioplayers.global/events');
    final events = <MethodChannel>[];
    final calls = <(String, String, Object?)>[];
    final players = <String>[];
    final enabledByPlayer = <String, bool>{};
    final presetByPlayer = <String, String>{};
    var failReapply = false;
    var sessionAvailable = true;
    messenger.setMockMethodCallHandler(global, (_) async => null);
    messenger.setMockMethodCallHandler(globalEvents, (_) async => null);
    messenger.setMockMethodCallHandler(audio, (call) async {
      final args = call.arguments as Map;
      final id = args['playerId'] as String;
      calls.add((id, call.method, args['volume'] ?? args['preset']));
      switch (call.method) {
        case 'create':
          players.add(id);
          final eventsChannel = MethodChannel(
            'xyz.luan/audioplayers/events/$id',
          );
          events.add(eventsChannel);
          messenger.setMockMethodCallHandler(eventsChannel, (_) async => null);
        case 'setSourceUrl':
          // Model a fresh session that has yet to restore its settings.
          enabledByPlayer[id] = false;
          presetByPlayer[id] = 'Normal';
          await messenger.handlePlatformMessage(
            'xyz.luan/audioplayers/events/$id',
            const StandardMethodCodec().encodeSuccessEnvelope({
              'event': 'audio.onPrepared',
              'value': true,
            }),
            null,
          );
        case 'setEqualizerPreset':
          if (failReapply) throw PlatformException(code: 'effect-unavailable');
          presetByPlayer[id] = args['preset'] as String;
        case 'setEqualizerEnabled':
          enabledByPlayer[id] = args['enabled'] as bool;
        case 'getDuration':
        case 'getCurrentPosition':
          return 0;
      }
      if (call.method.contains('Equalizer') && sessionAvailable) {
        return {
          'enabled': enabledByPlayer[id] ?? false,
          'preset': presetByPlayer[id] ?? 'Normal',
          'presets': ['Normal', 'Rock'],
          'minLevel': -1500,
          'maxLevel': 1500,
          'bands': <Object>[],
        };
      }
      return null;
    });
    addTearDown(() {
      for (final channel in [audio, global, globalEvents, ...events]) {
        messenger.setMockMethodCallHandler(channel, null);
      }
    });

    final engine = AudioPlayersEngine();
    addTearDown(engine.dispose);
    // Loading is mocked, but the engine still requires an existing path.
    final path = File('pubspec.yaml').absolute.path;
    await engine.setSource(path);
    final active = players.single;
    await engine.setVolume(.4);
    await engine.equalizer!.setEnabled(true);
    await engine.equalizer!.setPreset('Rock');

    List<(String, Object?)> startCalls(String id) => [
      for (final (player, method, value) in calls)
        if (player == id &&
            (method == 'resume' ||
                method == 'setVolume' ||
                method.startsWith('setEqualizer')))
          (method, value),
    ];

    await engine.clearSource();
    await engine.setSource(path);
    calls.clear();
    await engine.play();
    expect(startCalls(active), [
      ('setVolume', 0.0),
      ('setEqualizerPreset', 'Rock'),
      ('setEqualizerEnabled', null),
      ('resume', null),
      ('setVolume', .4),
    ]);

    await engine.pause();
    calls.clear();
    await engine.play();
    expect(startCalls(active), [('resume', null)]);

    // The native plugin exposes the outgoing settings before preparing
    // the incoming session.
    calls.clear();
    expect(await engine.startCrossfade(path, 1), isTrue);
    final incoming = players.last;
    expect(incoming, isNot(active));
    expect(startCalls(incoming), [
      ('setVolume', 0.0),
      ('setEqualizerPreset', 'Rock'),
      ('setEqualizerEnabled', null),
      ('resume', null),
    ]);
    await engine.cancelCrossfade();

    await engine.clearSource();
    await engine.setSource(path);
    failReapply = true;
    calls.clear();
    await engine.play();
    expect(startCalls(active), [
      ('setVolume', 0.0),
      ('setEqualizerPreset', 'Rock'),
      ('resume', null),
      ('setVolume', .4),
    ]);

    await engine.equalizer!.setEnabled(false);
    await engine.clearSource();
    await engine.setSource(path);
    calls.clear();
    await engine.play();
    expect(startCalls(active), [('resume', null)]);

    sessionAvailable = false;
    await engine.clearSource();
    await engine.setSource(path);
    calls.clear();
    await engine.play();
    expect(startCalls(active), [('resume', null)]);
  });
}
