import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunli/core/theme.dart';
import 'package:tunli/playback/equalizer.dart';
import 'package:tunli/data/settings_store.dart';
import 'package:tunli/state/settings_controller.dart';
import 'package:tunli/widgets/equalizer_sheet.dart';

const _channel = MethodChannel('xyz.luan/audioplayers');

class _SettingsStore implements SettingsStore {
  AppSettings saved = const AppSettings();

  @override
  Future<AppSettings> load() async => saved;

  @override
  Future<void> save(AppSettings settings) async => saved = settings;
}

Future<void> _openSheet(
  WidgetTester tester, {
  SettingsController? settings,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildLightTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => openEqualizerSheet(
              context,
              const AndroidEqualizer('tunli-track-player'),
              settingsController: settings,
            ),
            child: const Text('Open equalizer'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open equalizer'));
  await tester.pump();
}

Map<String, Object?> _snapshot({
  required bool enabled,
  required String? preset,
  int level = 0,
}) => {
  'enabled': enabled,
  'preset': preset,
  'presets': ['Normal', 'Rock'],
  'minLevel': -1500,
  'maxLevel': 1500,
  'bands': [
    {'frequency': 60000, 'level': level},
    for (final frequency in [
      230000,
      910000,
      1800000,
      3600000,
      8000000,
      10000000,
      14000000,
    ])
      {'frequency': frequency, 'level': 0},
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'preset application matches frequency before index and clamps levels',
    () async {
      const control = AndroidEqualizer('tunli-track-player');
      final calls = <(int, int)>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_channel, (call) async {
        calls.add((
          call.arguments['index'] as int,
          call.arguments['level'] as int,
        ));
        return _snapshot(enabled: true, preset: null);
      });
      addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
      final result = await applyEqualizerBands(
        control,
        const EqualizerSettings(
          enabled: true,
          preset: null,
          presets: [],
          minLevel: -1500,
          maxLevel: 1500,
          bands: [
            (frequency: 230000, level: 0),
            (frequency: 60000, level: 0),
            (frequency: 500000, level: 0),
            (frequency: 910000, level: 0),
          ],
        ),
        const [
          (frequency: 60000, level: -300),
          (frequency: 230000, level: 250),
          (frequency: 900000, level: 2500),
        ],
      );
      expect(result, isNotNull);
      expect(calls, [(0, 250), (1, -300), (2, 1500)]);
    },
  );
  testWidgets('save, apply, and delete an equalizer preset', (tester) async {
    final store = _SettingsStore();
    final controller = SettingsController(store);
    addTearDown(controller.dispose);
    var level = 400;
    String? preset;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'setEqualizerBand') {
        expect(call.arguments['index'], 0);
        level = call.arguments['level'] as int;
        preset = null;
      } else if (call.method == 'setEqualizerPreset') {
        preset = call.arguments['preset'] as String;
        level = 0;
      }
      return _snapshot(enabled: true, preset: preset, level: level);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));

    await _openSheet(tester, settings: controller);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save as'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Deep bass');
    await tester.tap(find.text('Save preset'));
    await tester.pumpAndSettle();
    expect(store.saved.eqPresets.single.bands.first.level, 400);

    Future<void> select(String label) async {
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await select('Normal');
    expect(level, 0);
    await select('Deep bass (custom)');
    expect(level, 400);
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(find.text('Custom (unsaved changes)'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete').last);
    await tester.pumpAndSettle();
    expect(store.saved.eqPresets, isEmpty);
    expect(store.saved.selectedEqPresetId, isNull);
  });
  testWidgets('equalizer controls send settings to the current audio player', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    var enabled = false;
    String? preset = 'Normal';
    var level = 0;
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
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
      return _snapshot(enabled: enabled, preset: preset, level: level);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));

    await _openSheet(tester);
    await tester.pumpAndSettle();
    expect(find.text('60 Hz'), findsOneWidget);
    final toggle = find.byType(Switch);
    final sliders = find.byType(Slider);
    expect(tester.widget<Switch>(toggle).value, isFalse);
    expect(
      SliderTheme.of(tester.element(sliders.first)).activeTrackColor,
      AppPalette.light.muted,
    );
    expect(tester.widget<Slider>(sliders.first).onChanged, isNotNull);

    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rock').last);
    await tester.pumpAndSettle();
    expect(find.text('+4.0 dB'), findsOneWidget);
    expect(tester.widget<Switch>(toggle).value, isFalse);
    await tester.tap(find.text('Enable equalizer'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).value, isTrue);

    expect(sliders, findsNWidgets(8));
    expect(SliderTheme.of(tester.element(sliders.first)).trackHeight, 6);
    expect(
      SliderTheme.of(tester.element(sliders.first)).activeTrackColor,
      AppPalette.light.primary,
    );
    final verticalSlider = find
        .ancestor(of: sliders.first, matching: find.byType(RotatedBox))
        .first;
    expect(tester.getSize(verticalSlider), const Size(controlHeight, 132));
    final semantics = tester.ensureSemantics();
    try {
      await tester.pump();
      expect(find.semantics.byLabel('Enable equalizer'), findsOne);
      expect(
        find.semantics.byPredicate(
          (node) => node.label == '60 Hz' && node.value == '+4.0 dB',
        ),
        findsOne,
      );
    } finally {
      semantics.dispose();
    }
    final bounds = tester.getRect(verticalSlider);
    final drag = await tester.startGesture(bounds.center);
    await drag.moveTo(
      Offset(bounds.center.dx, bounds.top + bounds.height * .15),
    );
    await tester.pump();
    expect(level, 400);
    expect(tester.widget<Slider>(sliders.first).value, isNot(400));
    expect(calls.where((call) => call.method == 'setEqualizerBand'), isEmpty);
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.text('Custom'), findsOneWidget);
    expect(calls.map((call) => call.method), [
      'getEqualizer',
      'setEqualizerPreset',
      'setEqualizerEnabled',
      'setEqualizerBand',
    ]);
    expect(level, isNot(400));
    expect(tester.takeException(), isNull);

    final close = find.byTooltip('Close equalizer');
    final top = tester.getTopLeft(close);
    expect(
      tester.getSize(find.byType(BottomSheet)).height,
      lessThanOrEqualTo(568 * .72),
    );
    await tester.ensureVisible(sliders.last);
    await tester.pumpAndSettle();
    expect(sliders.last.hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(close), top);
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(close, findsNothing);
  });

  testWidgets('equalizer shows loading, retry, and failed preset states', (
    tester,
  ) async {
    final read = Completer<Object?>();
    final presetChange = Completer<Object?>();
    var reads = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'getEqualizer') {
        return ++reads == 1
            ? read.future
            : _snapshot(enabled: true, preset: 'Normal');
      }
      expect(call.method, 'setEqualizerPreset');
      return presetChange.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));

    await _openSheet(tester);
    await tester.pump(const Duration(milliseconds: 260));
    final close = find.byTooltip('Close equalizer');
    expect(close.hitTestable(), findsOneWidget);
    expect(find.text('Loading equalizer…'), findsOneWidget);
    read.complete(null);
    await tester.pumpAndSettle();
    expect(
      find.text('The equalizer is unavailable for this playback session.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    final preset = find.byType(DropdownButton<String>);
    await tester.tap(preset);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rock').last);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
    expect(tester.widget<DropdownButton<String>>(preset).onChanged, isNull);
    expect(tester.widget<Slider>(find.byType(Slider).first).onChanged, isNull);
    expect(close.hitTestable(), findsOneWidget);

    presetChange.completeError(PlatformException(code: 'unavailable'));
    await tester.pumpAndSettle();
    expect(
      find.text('The equalizer preset could not be applied.').hitTestable(),
      findsOneWidget,
    );
    expect(tester.widget<DropdownButton<String>>(preset).value, 'Normal');
    expect(tester.widget<DropdownButton<String>>(preset).onChanged, isNotNull);
  });
}
