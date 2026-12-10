import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:path/path.dart' as p;
import 'package:tunli/data/folder_scan_service.dart';
import 'package:tunli/data/settings_store.dart';
import 'package:tunli/models/eq_preset.dart';
import 'package:tunli/state/settings_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tunli-folder-test-');
  });

  tearDown(() async {
    await root.delete(recursive: true);
  });

  test(
    'Windows device scan skips unavailable paths and respects exclusions',
    () async {
      const channel = MethodChannel('com.tunli.import/folders');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final excluded = p.join(root.path, 'excluded');
      final protected = p.join(root.path, 'protected');
      final missing = p.join(root.path, 'removed-drive');
      for (final path in [excluded, protected, root.path]) {
        await Directory(path).create(recursive: true);
        await File(p.join(path, 'song.wav')).writeAsBytes([1]);
      }
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'localDrives') return [missing, root.path];
        expect(call.method, 'isScanDirectory');
        expect(call.arguments, isNot(excluded));
        return call.arguments != protected;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const scanner = FolderScanService();
      final tracks = await scanner.scanDevice([
        excluded,
      ], isCancelled: () => false).toList();
      expect(tracks.single.path, p.join(root.path, 'song.wav'));
      expect(
        await scanner.scanDevice([], isCancelled: () => true).toList(),
        isEmpty,
      );
    },
    skip: !Platform.isWindows,
  );

  test('recurses through audio folders and skips excluded subtrees', () async {
    final excluded = p.join(root.path, 'recordings');
    for (final path in [
      p.join(root.path, 'song.MP3'),
      p.join(excluded, 'nested', 'skip.wav'),
      p.join(root.path, 'recordings-old', 'keep.wav'),
      p.join(root.path, 'notes.txt'),
    ]) {
      await File(path).create(recursive: true);
      await File(path).writeAsBytes([1, 2, 3]);
    }
    const service = FolderScanService();
    final items = await service.scan(root.path, [excluded]).toList();
    expect(
      items.map((file) => file.name),
      unorderedEquals(['song.MP3', 'keep.wav']),
    );
    expect(items.map((file) => file.size), everyElement(3));
    expect(await service.scan(excluded, [excluded]).toList(), isEmpty);
    await expectLater(
      service.scan(p.join(root.path, 'missing'), []).toList(),
      throwsA(isA<FileSystemException>()),
    );
  });

  test(
    'legacy settings load and folder and equalizer changes round-trip',
    () async {
      await File(p.join(root.path, 'settings.json'))
          .writeAsString('{"themeMode":"dark","crossfadeSeconds":3}');
      final store = FileSettingsStore(root);
      final controller = SettingsController(store);
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.themeMode, ThemeMode.dark);
      expect(controller.crossfadeSeconds, 3);
      expect(controller.current.importFolders, isEmpty);
      expect(controller.current.excludedFolders, isEmpty);
      expect(controller.current.autoScanOnLaunch, isFalse);
      expect(controller.current.autoImportScanned, isFalse);
      expect(controller.current.eqPresets, isEmpty);
      expect(controller.current.selectedEqPresetId, isNull);

      const preset = EqPreset(
        id: 'bass',
        name: 'Bass',
        enabled: true,
        bands: [(frequency: 60000, level: 400)],
      );
      await Future.wait([
        controller.setAutoScanOnLaunch(true),
        controller.setAutoImportScanned(true),
        controller.setFolders([root.path], excluded: false),
        controller.setFolders([
          p.join(root.path, 'recordings'),
        ], excluded: true),
        controller.setEqPresets([preset], 'bass'),
        controller.setThemeMode(ThemeMode.light),
      ]);
      final saved = await store.load();
      expect(saved.themeMode, ThemeMode.light);
      expect(saved.crossfadeSeconds, 3);
      expect(saved.importFolders, [root.path]);
      expect(saved.excludedFolders, [p.join(root.path, 'recordings')]);
      expect(saved.autoScanOnLaunch, isTrue);
      expect(saved.autoImportScanned, isTrue);
      expect(saved.selectedEqPresetId, preset.id);
      expect(saved.eqPresets.single.toJson(), preset.toJson());
    },
  );
}
