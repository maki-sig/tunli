import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../data/settings_store.dart';

class SettingsController extends ChangeNotifier {
  SettingsController(this.store);

  final SettingsStore store;
  final _themeMode = ValueNotifier(ThemeMode.system);
  Future<void> _writes = Future.value();
  bool _saveFailed = false;
  int _crossfadeSeconds = 0;
  bool _disposed = false;

  ThemeMode get themeMode => _themeMode.value;
  ValueListenable<ThemeMode> get themeModeChanges => _themeMode;
  int get crossfadeSeconds => _crossfadeSeconds;
  bool get saveFailed => _saveFailed;

  Future<void> load() async {
    final settings = await store.load();
    if (_disposed) return;
    _apply(settings);
  }

  Future<void> setThemeMode(ThemeMode mode) =>
      _save(AppSettings(themeMode: mode, crossfadeSeconds: crossfadeSeconds));

  Future<void> setCrossfadeSeconds(int seconds) => _save(
    AppSettings(
      themeMode: themeMode,
      crossfadeSeconds: seconds.clamp(0, AppSettings.maxCrossfadeSeconds),
    ),
  );

  Future<void> retrySave() => setThemeMode(themeMode);

  Future<void> _save(AppSettings settings) {
    if (_disposed ||
        (!_saveFailed &&
            settings.themeMode == themeMode &&
            settings.crossfadeSeconds == crossfadeSeconds)) {
      return _writes;
    }
    _saveFailed = false;
    late final Future<void> write;
    write = _writes.then((_) async {
      try {
        await store.save(settings);
      } catch (_) {
        if (!_disposed && identical(_writes, write)) {
          _saveFailed = true;
          notifyListeners();
        }
      }
    });
    _writes = write;
    _apply(settings);
    return write;
  }

  void _apply(AppSettings settings) {
    _crossfadeSeconds = settings.crossfadeSeconds;
    _themeMode.value = settings.themeMode;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _themeMode.dispose();
    super.dispose();
  }
}
