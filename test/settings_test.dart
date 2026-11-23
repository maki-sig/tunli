import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Color, ThemeMode;
import 'package:path/path.dart' as p;
import 'package:tunli/core/theme.dart';
import 'package:tunli/data/settings_store.dart';
import 'package:tunli/state/settings_controller.dart';

void main() {
  test('theme foregrounds contrast with their surfaces', () {
    double contrast(Color a, Color b) {
      final first = a.computeLuminance() + .05;
      final second = b.computeLuminance() + .05;
      return first > second ? first / second : second / first;
    }

    for (final palette in [AppPalette.light, AppPalette.dark]) {
      for (final surface in [
        palette.background,
        palette.surface,
        palette.raised,
        palette.raisedAlt,
      ]) {
        expect(contrast(palette.text, surface), greaterThanOrEqualTo(4.5));
        expect(contrast(palette.muted, surface), greaterThanOrEqualTo(4.5));
        expect(contrast(palette.error, surface), greaterThanOrEqualTo(4.5));
      }
      expect(
        contrast(palette.primary, palette.background),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  test('file settings persist each mode and default to the system', () async {
    final directory = await Directory.systemTemp.createTemp('tunli_settings_');
    addTearDown(() => directory.delete(recursive: true));
    final store = FileSettingsStore(directory);
    expect(await store.load(), ThemeMode.system);

    for (final mode in [ThemeMode.light, ThemeMode.dark, ThemeMode.system]) {
      await store.save(mode);
      final reopened = SettingsController(FileSettingsStore(directory));
      await reopened.load();
      expect(reopened.themeMode, mode);
      reopened.dispose();
    }

    final file = File(p.join(directory.path, 'settings.json'));
    await store.save(ThemeMode.dark);
    await file.rename('${file.path}.bak');
    expect(await store.load(), ThemeMode.dark);
    await file.writeAsString('{"themeMode":"unknown"}');
    expect(await store.load(), ThemeMode.system);
    await file.writeAsString('invalid json');
    expect(await store.load(), ThemeMode.system);
  });

  test('appearance changes immediately and writes complete in order', () async {
    final store = _ControlledSettingsStore();
    final controller = SettingsController(store);
    addTearDown(controller.dispose);
    final light = controller.setThemeMode(ThemeMode.light);
    final dark = controller.setThemeMode(ThemeMode.dark);
    expect(controller.themeMode, ThemeMode.dark);
    await Future<void>.delayed(Duration.zero);
    expect(store.attempts, [ThemeMode.light]);

    store.finishFirst.completeError(StateError('Simulated save failure'));
    await Future.wait([light, dark]);
    expect(store.attempts, [ThemeMode.light, ThemeMode.dark]);
    expect(controller.saveFailed, isFalse);
    expect(await store.load(), ThemeMode.dark);
  });

  test('a failed save keeps the selected mode and can be retried', () async {
    final store = _ControlledSettingsStore();
    final controller = SettingsController(store);
    addTearDown(controller.dispose);
    final first = controller.setThemeMode(ThemeMode.light);
    await Future<void>.delayed(Duration.zero);
    store.finishFirst.completeError(StateError('Simulated save failure'));
    await first;
    expect(controller.themeMode, ThemeMode.light);
    expect(controller.saveFailed, isTrue);

    await controller.setThemeMode(ThemeMode.light);
    expect(controller.saveFailed, isFalse);
    expect(await store.load(), ThemeMode.light);
  });
}

class _ControlledSettingsStore implements SettingsStore {
  final attempts = <ThemeMode>[];
  final finishFirst = Completer<void>();
  ThemeMode _saved = ThemeMode.system;

  @override
  Future<ThemeMode> load() async => _saved;

  @override
  Future<void> save(ThemeMode mode) async {
    attempts.add(mode);
    if (attempts.length == 1) await finishFirst.future;
    _saved = mode;
  }
}
