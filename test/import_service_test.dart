import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tunli/data/import_service.dart';
import 'package:tunli/data/library_store.dart';
import 'package:tunli/data/metadata_service.dart';
import 'package:tunli/models/player_snapshot.dart';
import 'package:tunli/state/library_controller.dart';

import 'support/wave_fixture.dart';

void main() {
  late Directory sandbox;
  late Directory support;
  late FileLibraryStore store;
  late LibraryController library;
  late ImportService importer;

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('tunli-library-test-');
    support = Directory(p.join(sandbox.path, 'app'));
    store = FileLibraryStore(support);
    library = LibraryController(store);
    await library.load();
    importer = ImportService(library);
  });

  tearDown(() async {
    await library.flush();
    library.dispose();
    await sandbox.delete(recursive: true);
  });

  test('tagged PCM imports, prefers front artwork and is durable before the import returns', () async {
    final source = await writeTestWave(
      File(p.join(sandbox.path, 'Filename Title - Filename Artist.wav')),
      title: 'Original',
    );
    final item = ImportFile(p.basename(source.path), source.path);
    final duplicate = ImportFile(item.name.toUpperCase(), source.path);
    await importer.inspect(item);
    await importer.inspect(duplicate);
    importer.markDuplicates([item, duplicate]);
    expect(item.status, ImportStatus.ready);
    expect(duplicate.status, ImportStatus.duplicate);
    expect(item.tags?.title, 'Original');
    expect(item.tags?.artist, 'Fixture Artist');
    expect(item.tags?.labelsFromFilename, isFalse);
    expect(item.tags?.album, 'Fixture Album');
    expect(item.tags?.genre, 'Test Genre');
    expect(item.tags?.trackNumber, 2);
    item.tags = item.tags!.withLabels('Edited', '', '', '');
    await importer.importOne(item);
    expect(item.status, ImportStatus.done);

    final reopened = await FileLibraryStore(support).load();
    final saved = reopened.single;
    expect(saved.title, 'Edited');
    expect(saved.labelsFromFilename, isFalse);
    expect(saved.duration, const Duration(seconds: 2));
    expect(
      await File(saved.filePath).readAsBytes(),
      await source.readAsBytes(),
    );
    expect(await File(saved.artPath!).readAsBytes(), fixtureCover);
    expect(
      await library.storageUsage(),
      await source.length() + fixtureCover.length,
    );
    await importer.importOne(duplicate);
    expect(duplicate.status, ImportStatus.duplicate);

    await library.removeAll();
    expect(await store.load(), isEmpty);
    expect(await File(saved.filePath).exists(), isFalse);
    expect(await File(saved.artPath!).exists(), isFalse);
    expect(await source.exists(), isTrue);
  });

  test('untagged audio uses filename and parent folder fallbacks', () async {
    final source = await writeTestWave(
      File(p.join(sandbox.path, '07. Last_Song - Atlas.wav')),
    );
    final tags = await const MetadataService().read(
      source.path,
      p.basename(source.path),
      desktop: true,
    );
    expect(tags.title, 'Last Song');
    expect(tags.artist, 'Atlas');
    expect(tags.labelsFromFilename, isTrue);
    expect(tags.album, p.basename(sandbox.path));
    expect(tags.genre, 'Uncategorized');
    expect(tags.withLabels('Edited', '', '', '').labelsFromFilename, isFalse);
    final item = ImportFile(p.basename(source.path), source.path);
    await importer.inspect(item);
    await importer.importOne(item);
    expect((await store.load()).single.labelsFromFilename, isTrue);
    final empty = File(p.join(sandbox.path, 'empty.wav'))..createSync();
    final pending = ImportFile('empty.wav', empty.path);
    await importer.inspect(pending);
    expect(pending.status, ImportStatus.failed);
  });

  test(
    'filename labels use title first unless the parent matches the artist',
    () async {
      final artistFolder = await Directory(p.join(sandbox.path, 'Atlas'))
          .create();
      for (final (folder, name, title, artist) in [
        (
          sandbox,
          'Fragile - Tatsuro Yamashita.wav',
          'Fragile',
          'Tatsuro Yamashita',
        ),
        (artistFolder, '07. Atlas - Last_Song.wav', 'Last Song', 'Atlas'),
      ]) {
        final source = await writeTestWave(File(p.join(folder.path, name)));
        final tags = await const MetadataService().read(
          source.path,
          name,
          desktop: true,
        );
        expect(tags.title, title);
        expect(tags.artist, artist);
        expect(tags.labelsFromFilename, isTrue);
      }
    },
  );

  test(
    'invalid library JSON is quarantined separately from the player snapshot',
    () async {
      const snapshot = PlayerSnapshot(
        queue: ['a'],
        baseQueue: ['a'],
        currentIndex: 0,
        position: Duration(seconds: 12),
        shuffle: true,
        repeat: RepeatMode.all,
        queueTitle: 'Tracks',
      );
      await store.savePlayer(snapshot);
      await File(p.join(support.path, 'library.json')).writeAsString('{broken');
      expect(await store.load(), isEmpty);
      expect(store.warnings.single, 'The saved library could not be read.');
      expect(
        await support
            .list()
            .where(
              (file) =>
                  p.basename(file.path).startsWith('library.json.corrupt-'),
            )
            .length,
        1,
      );
      expect((await store.loadPlayer())?.toJson(), snapshot.toJson());
    },
  );
}
