import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunli/playback/equalizer.dart';
import 'package:tunli/widgets/equalizer_sheet.dart';

void main() {
  testWidgets('equalizer controls send settings to the current audio player', (
    tester,
  ) async {
    var enabled = false;
    String? preset = 'Normal';
    var level = 0;
    final calls = <MethodCall>[];
    const channel = MethodChannel('xyz.luan/audioplayers');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      expect(call.arguments['playerId'], 'tunli-track-player');
      switch (call.method) {
        case 'setEqualizerEnabled':
          enabled = call.arguments['enabled'] as bool;
        case 'setEqualizerPreset':
          preset = call.arguments['preset'] as String?;
          level = 400;
        case 'setEqualizerBand':
          expect(call.arguments['index'], 0);
          level = call.arguments['level'] as int;
          preset = null;
      }
      return {
        'enabled': enabled,
        'preset': preset,
        'presets': ['Normal', 'Rock'],
        'minLevel': -1500,
        'maxLevel': 1500,
        'bands': [
          {'frequency': 60000, 'level': level},
        ],
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openEqualizerSheet(
                context,
                const AndroidEqualizer('tunli-track-player'),
              ),
              child: const Text('Open equalizer'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open equalizer'));
    await tester.pumpAndSettle();
    expect(find.text('60 Hz'), findsOneWidget);
    await tester.tap(find.text('Enable equalizer'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );

    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rock').last);
    await tester.pumpAndSettle();
    expect(find.text('+4.0 dB'), findsOneWidget);
    final slider = tester.getRect(find.byType(Slider));
    await tester.tapAt(Offset(slider.center.dx, slider.center.dy));
    await tester.pumpAndSettle();
    expect(find.text('Custom'), findsOneWidget);
    expect(calls.map((call) => call.method), [
      'getEqualizer',
      'setEqualizerEnabled',
      'setEqualizerPreset',
      'setEqualizerBand',
    ]);
  });
}
