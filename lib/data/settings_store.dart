import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:path/path.dart' as p;

import 'atomic_json.dart';

abstract class SettingsStore {
  Future<ThemeMode> load();
  Future<void> save(ThemeMode mode);
}

class FileSettingsStore implements SettingsStore {
  FileSettingsStore(Directory directory)
    : _file = File(p.join(directory.path, 'settings.json'));

  final File _file;

  @override
  Future<ThemeMode> load() async {
    try {
      final file = await _file.exists() ? _file : File('${_file.path}.bak');
      if (!await file.exists()) return ThemeMode.system;
      final value = jsonDecode(await file.readAsString());
      return switch (value) {
        {'themeMode': 'light'} => ThemeMode.light,
        {'themeMode': 'dark'} => ThemeMode.dark,
        _ => ThemeMode.system,
      };
    } on FileSystemException {
      return ThemeMode.system;
    } on FormatException {
      return ThemeMode.system;
    }
  }

  @override
  Future<void> save(ThemeMode mode) =>
      writeJsonAtomically(_file, {'themeMode': mode.name});
}
