import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tunli/data/label_repair.dart';
import 'package:tunli/data/library_store.dart';
import 'package:tunli/models/track.dart';
import 'package:tunli/state/library_controller.dart';

import 'support/fixtures.dart';

void main() {
  final legacy = testTrack(
    'legacy',
    title: 'Tatsuro Yamashita',
    artist: 'Fragile',
    genre: 'Uncategorized',
    labelsFromFilename: null,
  );
  final managed = legacy.copyWith(
    filePath: p.join(
      'music',
      '1795321633198094_Fragile_-_Tatsuro_Yamashita.mp3',
    ),
  );

  test('repairs legacy labels once and preserves classified labels', () {
    final repaired = repairLegacyLabels(managed);
    expect(repaired.title, 'Fragile');
    expect(repaired.artist, 'Tatsuro Yamashita');
    expect(repaired.labelsFromFilename, isTrue);
    expect(repairLegacyLabels(repaired), same(repaired));
    final classified = managed.copyWith(labelsFromFilename: false);
    expect(repairLegacyLabels(classified), same(classified));
  });

  test('uses the original name when a managed filename lost characters', () {
    final track = Track.fromJson({
      ...managed.toJson(),
      'artist': 'Fragile!',
      'filePath': p.join(
        'music',
        '1795321633198094_Fragile__-_Tatsuro_Yamashita.mp3',
      ),
      'sourceFingerprint': 'fragile! - tatsuro yamashita.mp3:1024',
    });

    final repaired = repairLegacyLabels(track);
    expect(repaired.title, 'Fragile!');
    expect(repaired.artist, 'Tatsuro Yamashita');
    expect(repaired.labelsFromFilename, isTrue);
  });

  test('loading persists repaired legacy labels', () async {
    final directory = await Directory.systemTemp.createTemp('tunli-repair-');
    addTearDown(() => directory.delete(recursive: true));
    final store = FileLibraryStore(directory);
    final library = LibraryController(store);
    addTearDown(library.dispose);
    await store.save([managed]);
    await library.load();
    expect(library.tracks.single.title, 'Fragile');
    expect(library.tracks.single.artist, 'Tatsuro Yamashita');
    final saved = (await store.load()).single;
    expect(saved.title, 'Fragile');
    expect(saved.artist, 'Tatsuro Yamashita');
    expect(saved.labelsFromFilename, isTrue);
  });
}
