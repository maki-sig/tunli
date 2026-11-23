import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../data/settings_store.dart';

class SettingsController extends ChangeNotifier {
  SettingsController(this.store);

  final SettingsStore store;
  final _themeMode = ValueNotifier(ThemeMode.system);
  Future<void> _writes = Future.value();
  bool _saveFailed = false;
  bool _disposed = false;

  ThemeMode get themeMode => _themeMode.value;
  ValueListenable<ThemeMode> get themeModeChanges => _themeMode;
  bool get saveFailed => _saveFailed;

  Future<void> load() async {
    final mode = await store.load();
    if (_disposed || mode == themeMode) return;
    _themeMode.value = mode;
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) {
    if (_disposed || (mode == themeMode && !_saveFailed)) return _writes;
    _saveFailed = false;
    late final Future<void> write;
    write = _writes.then((_) async {
      try {
        await store.save(mode);
      } catch (_) {
        if (!_disposed && identical(_writes, write)) {
          _saveFailed = true;
          notifyListeners();
        }
      }
    });
    _writes = write;
    _themeMode.value = mode;
    notifyListeners();
    return write;
  }

  @override
  void dispose() {
    _disposed = true;
    _themeMode.dispose();
    super.dispose();
  }
}
