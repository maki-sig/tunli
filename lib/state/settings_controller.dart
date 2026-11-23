import 'package:material_ui/material_ui.dart';

import '../data/settings_store.dart';

class SettingsController extends ChangeNotifier {
  SettingsController(this.store);

  final SettingsStore store;
  ThemeMode _themeMode = ThemeMode.system;
  Future<void> _writes = Future.value();
  bool _saveFailed = false;
  bool _disposed = false;

  ThemeMode get themeMode => _themeMode;
  bool get saveFailed => _saveFailed;

  Future<void> load() async {
    final mode = await store.load();
    if (_disposed || mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) {
    if (_disposed || (mode == _themeMode && !_saveFailed)) return _writes;
    _themeMode = mode;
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
    notifyListeners();
    return write;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
