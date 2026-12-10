import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:material_ui/material_ui.dart';

import '../data/settings_store.dart';
import '../models/eq_preset.dart';

class SettingsController extends ChangeNotifier {
  SettingsController(this.store);

  final SettingsStore store;
  final _themeMode = ValueNotifier(ThemeMode.system);
  Future<void> _writes = Future.value();
  bool _saveFailed = false;
  AppSettings _settings = const AppSettings();
  AppSettings get current => _settings;
  bool _disposed = false;

  ThemeMode get themeMode => _themeMode.value;
  ValueListenable<ThemeMode> get themeModeChanges => _themeMode;
  int get crossfadeSeconds => _settings.crossfadeSeconds;
  bool get saveFailed => _saveFailed;

  Future<void> load() async {
    final settings = await store.load();
    if (_disposed) return;
    _apply(settings);
  }

  Future<void> setThemeMode(ThemeMode mode) =>
      _save(_settings.copyWith(themeMode: mode));

  Future<void> setCrossfadeSeconds(int seconds) => _save(
    _settings.copyWith(
      crossfadeSeconds: seconds.clamp(0, AppSettings.maxCrossfadeSeconds),
    ),
  );

  Future<void> setAutoScanOnLaunch(bool enabled) =>
      _save(_settings.copyWith(autoScanOnLaunch: enabled));

  Future<void> setAutoImportScanned(bool enabled) =>
      _save(_settings.copyWith(autoImportScanned: enabled));

  Future<void> setFolders(List<String> folders, {required bool excluded}) =>
      _save(
        excluded
            ? _settings.copyWith(excludedFolders: List.unmodifiable(folders))
            : _settings.copyWith(importFolders: List.unmodifiable(folders)),
      );

  Future<void> setEqPresets(List<EqPreset> presets, String? selectedId) =>
      _save(
        _settings.copyWith(
          eqPresets: List.unmodifiable(presets),
          selectedEqPresetId: selectedId,
          clearSelectedPreset: selectedId == null,
        ),
      );

  Future<void> selectEqPreset(String? id) =>
      setEqPresets(_settings.eqPresets, id);

  Future<void> retrySave() => _save(_settings);

  Future<void> _save(AppSettings settings) {
    if (_disposed ||
        (!_saveFailed &&
            settings.themeMode == themeMode &&
            settings.crossfadeSeconds == crossfadeSeconds &&
            settings.autoScanOnLaunch == _settings.autoScanOnLaunch &&
            settings.autoImportScanned == _settings.autoImportScanned &&
            settings.selectedEqPresetId == _settings.selectedEqPresetId &&
            listEquals(settings.importFolders, _settings.importFolders) &&
            listEquals(settings.excludedFolders, _settings.excludedFolders) &&
            listEquals(settings.eqPresets, _settings.eqPresets))) {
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
    _settings = settings;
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
