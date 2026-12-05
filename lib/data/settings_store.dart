import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:path/path.dart' as p;

import 'atomic_json.dart';

class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.crossfadeSeconds = 0,
  });

  static const maxCrossfadeSeconds = 12;
  final ThemeMode themeMode;
  final int crossfadeSeconds;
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
      return AppSettings(themeMode: themeMode, crossfadeSeconds: crossfade);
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
  });
}
