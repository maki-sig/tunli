import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:path/path.dart' as p;

import '../models/eq_preset.dart';
import 'atomic_json.dart';

class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.crossfadeSeconds = 0,
    this.importFolders = const [],
    this.excludedFolders = const [],
    this.autoScanOnLaunch = false,
    this.autoImportScanned = false,
    this.eqPresets = const [],
    this.selectedEqPresetId,
  });

  static const maxCrossfadeSeconds = 12;
  final ThemeMode themeMode;
  final int crossfadeSeconds;
  final List<String> importFolders, excludedFolders;
  final bool autoScanOnLaunch, autoImportScanned;
  final List<EqPreset> eqPresets;
  final String? selectedEqPresetId;

  AppSettings copyWith({
    ThemeMode? themeMode,
    int? crossfadeSeconds,
    List<String>? importFolders,
    List<String>? excludedFolders,
    bool? autoScanOnLaunch,
    bool? autoImportScanned,
    List<EqPreset>? eqPresets,
    String? selectedEqPresetId,
    bool clearSelectedPreset = false,
  }) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    crossfadeSeconds: crossfadeSeconds ?? this.crossfadeSeconds,
    importFolders: importFolders ?? this.importFolders,
    excludedFolders: excludedFolders ?? this.excludedFolders,
    autoScanOnLaunch: autoScanOnLaunch ?? this.autoScanOnLaunch,
    autoImportScanned: autoImportScanned ?? this.autoImportScanned,
    eqPresets: eqPresets ?? this.eqPresets,
    selectedEqPresetId: clearSelectedPreset
        ? null
        : selectedEqPresetId ?? this.selectedEqPresetId,
  );
}

abstract class SettingsStore {
  Future<AppSettings> load();
  Future<void> save(AppSettings settings);
}

class FileSettingsStore implements SettingsStore {
  FileSettingsStore(Directory directory)
    : _file = File(p.join(directory.path, 'settings.json'));

  final File _file;

  @override
  Future<AppSettings> load() async {
    try {
      final file = await _file.exists() ? _file : File('${_file.path}.bak');
      if (!await file.exists()) return const AppSettings();
      final value = jsonDecode(await file.readAsString());
      final themeMode = switch (value) {
        {'themeMode': 'light'} => ThemeMode.light,
        {'themeMode': 'dark'} => ThemeMode.dark,
        _ => ThemeMode.system,
      };
      final crossfade = switch (value) {
        {'crossfadeSeconds': final int seconds} => seconds.clamp(
          0,
          AppSettings.maxCrossfadeSeconds,
        ),
        _ => 0,
      };
      if (value is! Map<String, dynamic>) return const AppSettings();
      List<String> paths(String key) => switch (value[key]) {
        final List<dynamic> saved =>
          saved
              .whereType<String>()
              .where((path) => path.trim().isNotEmpty)
              .toSet()
              .toList(),
        _ => const [],
      };
      final presets = <String, EqPreset>{};
      if (value['eqPresets'] case final List<dynamic> saved) {
        for (final entry in saved) {
          final preset = EqPreset.fromJson(entry);
          if (preset != null) presets[preset.id] = preset;
        }
      }
      final selected = value['selectedEqPresetId'];
      return AppSettings(
        themeMode: themeMode,
        crossfadeSeconds: crossfade,
        importFolders: paths('importFolders'),
        excludedFolders: paths('excludedFolders'),
        autoScanOnLaunch: value['autoScanOnLaunch'] == true,
        autoImportScanned: value['autoImportScanned'] == true,
        eqPresets: presets.values.toList(),
        selectedEqPresetId: selected is String && presets.containsKey(selected)
            ? selected
            : null,
      );
    } on FileSystemException {
      return const AppSettings();
    } on FormatException {
      return const AppSettings();
    }
  }

  @override
  Future<void> save(AppSettings settings) => writeJsonAtomically(_file, {
    'themeMode': settings.themeMode.name,
    'crossfadeSeconds': settings.crossfadeSeconds,
    'importFolders': settings.importFolders,
    'excludedFolders': settings.excludedFolders,
    'autoScanOnLaunch': settings.autoScanOnLaunch,
    'autoImportScanned': settings.autoImportScanned,
    'eqPresets': [for (final preset in settings.eqPresets) preset.toJson()],
    'selectedEqPresetId': settings.selectedEqPresetId,
  });
}
