import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tunli/core/artwork_format.dart';
import 'package:tunli/core/youtube_gradient_cover.dart';
import 'package:tunli/data/import_service.dart';
import 'package:tunli/data/library_store.dart';
import 'package:tunli/data/metadata_service.dart';
import 'package:tunli/data/youtube_downloader.dart';
import 'package:tunli/models/player_snapshot.dart';
import 'package:tunli/state/library_controller.dart';

import 'support/wave_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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

  test('an explicitly removed pending cover is not restored', () async {
    final source = await writeTestWave(
      File(p.join(sandbox.path, 'Removed - Cover.wav')),
      title: 'Removed',
    );
    final item = ImportFile(p.basename(source.path), source.path);
    await importer.inspect(item);
    expect(item.status, ImportStatus.ready);
    expect(await importer.metadata.cover(source.path), isNotNull);
    item.artCleared = true;
    await importer.importOne(item);
    final saved = (await store.load()).single;
    expect(saved.artPath, isNull);
  });

  test('manual pending tag edits replace fields and keep duration', () {
    const tags = TrackMetadata(
      title: 'Title',
      artist: 'Artist',
      album: 'Album',
      genre: 'Genre',
      albumArtist: 'Album Artist',
      duration: Duration(seconds: 2),
      year: 1999,
      trackNumber: 4,
      labelsFromFilename: true,
    );
    final edited = tags.withDetails(
      title: '',
      artist: 'New Artist',
      album: 'New Album',
      genre: '',
      year: null,
      trackNumber: null,
    );
    expect(edited.title, 'Unknown title');
    expect(edited.artist, 'New Artist');
    expect(edited.album, 'New Album');
    expect(edited.genre, 'Uncategorized');
    expect(edited.year, isNull);
    expect(edited.trackNumber, isNull);
    expect(edited.albumArtist, 'Album Artist');
    expect(edited.duration, const Duration(seconds: 2));
    expect(edited.labelsFromFilename, isFalse);
  });

  test('pending metadata and picked cover persist through import', () async {
    final source = await writeTestWave(
      File(p.join(sandbox.path, 'Title - Artist.wav')),
    );
    final item = ImportFile(p.basename(source.path), source.path);
    await importer.inspect(item);
    item.tags = item.tags!.withDetails(
      title: 'New Title',
      artist: 'New Artist',
      album: 'New Album',
      genre: 'Jazz',
      year: 2024,
      trackNumber: 3,
    );
    item.art = (bytes: fixtureCover, extension: 'png');
    await importer.importOne(item);

    final track = (await store.load()).single;
    expect(track.title, 'New Title');
    expect(track.artist, 'New Artist');
    expect(track.album, 'New Album');
    expect(track.genre, 'Jazz');
    expect(track.year, 2024);
    expect(track.trackNumber, 3);
    expect(track.labelsFromFilename, isFalse);
    expect(await File(track.artPath!).readAsBytes(), fixtureCover);
    expect(
      await File(track.filePath).readAsBytes(),
      await source.readAsBytes(),
    );
  });

  test(
    'YouTube saves a thumbnail-derived gradient and dedupes by video ID',
    () async {
      final source = await writeTestWave(
        File(p.join(sandbox.path, 'fixture.wav')),
      );
      final downloader = _FakeYouTubeDownloader(await source.readAsBytes());
      addTearDown(downloader.close);
      importer = ImportService(library, downloader: downloader);
      final progress = <YouTubeDownloadProgress>[];
      final item = await importer.downloadYouTube(
        _youtubeUrl,
        onProgress: progress.add,
      );
      addTearDown(item.release);
      expect(item.status, ImportStatus.ready);
      expect(item.name, 'Atlas - Latest Song.mp3');
      expect(item.tags?.title, 'Latest Song');
      expect(item.tags?.artist, 'Atlas');
      expect(item.tags?.labelsFromFilename, isTrue);
      expect(item.tags?.album, 'YouTube');
      expect(item.tags?.duration, const Duration(seconds: 2));
      expect(item.size, await source.length());
      expect(item.fingerprint, 'yt:example');
      final gradient = item.art!;
      expect(gradient.extension, 'png');
      expect(artworkExtension(gradient.bytes), 'png');
      expect(gradient.bytes, isNot(equals(fixtureCover)));
      expect(
        gradient.bytes,
        await generateYouTubeGradientCover('example', thumbnail: fixtureCover),
      );
      expect(progress.map((entry) => entry.phase), [
        YouTubeDownloadPhase.converting,
        YouTubeDownloadPhase.preparing,
        YouTubeDownloadPhase.downloading,
        YouTubeDownloadPhase.downloading,
      ]);
      expect(progress.last.fraction, 1.0);
      expect(library.tracks, isEmpty);

      await importer.importOne(item);
      expect(item.status, ImportStatus.done);
      final saved = (await store.load()).single;
      expect(saved.sourceFingerprint, 'yt:example');
      expect(await File(saved.artPath!).readAsBytes(), gradient.bytes);
      expect(
        await File(saved.filePath).readAsBytes(),
        await source.readAsBytes(),
      );
      expect(await downloader.target.parent.exists(), isFalse);

      await expectLater(
        importer.downloadYouTube(_youtubeUrl),
        throwsA(
          isA<YouTubeDownloadException>().having(
            (error) => error.message,
            'message',
            'This video is already in your library.',
          ),
        ),
      );
      expect(downloader.resolveCalls, 1);
      expect(downloader.downloadCalls, 1);
    },
  );

  test(
    'YouTube stages a seeded fallback and releases the file when discarded',
    () async {
      final source = await writeTestWave(
        File(p.join(sandbox.path, 'fixture.wav')),
      );
      final downloader = _FakeYouTubeDownloader(
        await source.readAsBytes(),
        hasThumbnail: false,
        wait: const Duration(milliseconds: 50),
      );
      addTearDown(downloader.close);
      importer = ImportService(library, downloader: downloader);
      final clock = Stopwatch()..start();
      final preparation = <double?>[];
      final item = await importer.downloadYouTube(
        _youtubeUrl,
        onProgress: (progress) {
          if (progress.phase == YouTubeDownloadPhase.preparing) {
            preparation.add(progress.fraction);
          }
          if (progress.phase == YouTubeDownloadPhase.downloading) {
            expect(
              clock.elapsed,
              greaterThanOrEqualTo(const Duration(milliseconds: 450)),
            );
          }
        },
      );
      expect(preparation, [null, closeTo(250 / 450, 0.001), 1.0]);
      expect(item.art?.extension, 'png');
      expect(item.art?.bytes, await generateYouTubeGradientCover('example'));
      await item.release();
      expect(await downloader.target.parent.exists(), isFalse);
    },
  );

  for (final corruptThumbnail in [false, true]) {
    test(
      'YouTube saves a seeded gradient when the thumbnail is ${corruptThumbnail ? 'corrupt' : 'missing'}',
      () async {
        final source = await writeTestWave(
          File(p.join(sandbox.path, 'embedded.wav')),
          title: 'With embedded artwork',
        );
        final downloader = _FakeYouTubeDownloader(
          await source.readAsBytes(),
          hasThumbnail: corruptThumbnail,
          thumbnailBytes: Uint8List.sublistView(fixtureCover, 0, 8),
        );
        addTearDown(downloader.close);
        importer = ImportService(library, downloader: downloader);
        final item = await importer.downloadYouTube(_youtubeUrl);
        addTearDown(item.release);
        expect(item.status, ImportStatus.ready);
        final expected = await generateYouTubeGradientCover('example');
        expect(expected, isNotNull);
        expect(item.art?.bytes, expected);
        expect(await importer.metadata.cover(item.path!), isNotNull);

        await importer.importOne(item);
        expect(item.status, ImportStatus.done);
        final saved = (await store.load()).single;
        expect(await File(saved.artPath!).readAsBytes(), expected);
      },
    );
  }

  for (final remove in [false, true]) {
    test(
      'YouTube import respects cover ${remove ? 'removal' : 'replacement'}',
      () async {
        final source = await writeTestWave(
          File(p.join(sandbox.path, 'tagged.wav')),
          title: 'Original',
        );
        final downloader = _FakeYouTubeDownloader(await source.readAsBytes());
        addTearDown(downloader.close);
        importer = ImportService(library, downloader: downloader);
        final item = await importer.downloadYouTube(_youtubeUrl);
        addTearDown(item.release);
        expect(item.art?.extension, 'png');
        final replacement = await File('assets/tunli_logo.png').readAsBytes();
        item.art = remove ? null : (bytes: replacement, extension: 'png');
        item.artCleared = remove;
        await importer.importOne(item);
        expect(item.status, ImportStatus.done);

        final saved = (await store.load()).single;
        if (remove) {
          expect(saved.artPath, isNull);
        } else {
          expect(await File(saved.artPath!).readAsBytes(), replacement);
        }
      },
    );
  }

  test(
    'YouTube cleans staging after an empty file or interrupted download',
    () async {
      for (final failDownload in [false, true]) {
        final downloader = _FakeYouTubeDownloader(
          failDownload ? [1, 2] : [],
          failDownload: failDownload,
        );
        addTearDown(downloader.close);
        importer = ImportService(library, downloader: downloader);
        await expectLater(
          importer.downloadYouTube(_youtubeUrl),
          throwsA(isA<YouTubeDownloadException>()),
        );
        expect(await downloader.target.parent.exists(), isFalse);
      }
      expect(library.tracks, isEmpty);
    },
  );

  test(
    'an embedded title keeps priority when the artist comes from the filename',
    () async {
      const name = 'Atlas - Filename Title.wav';
      final source = await writeTestWave(
        File(p.join(sandbox.path, name)),
        title: 'Embedded Title',
        artist: null,
      );
      final tags = await const MetadataService().read(
        source.path,
        name,
        desktop: false,
      );
      expect(tags.title, 'Embedded Title');
      expect(tags.artist, 'Atlas');
      expect(tags.labelsFromFilename, isTrue);
    },
  );

  test('untagged audio uses filename and parent folder fallbacks', () async {
    final source = await writeTestWave(
      File(p.join(sandbox.path, '07. Atlas - Last_Song.wav')),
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
    'filename labels use artist first across folders and keep extra separators',
    () async {
      final artistFolder = await Directory(p.join(sandbox.path, 'Atlas'))
          .create();
      for (final (folder, name, title, artist) in [
        (
          sandbox,
          'Tatsuro Yamashita - Fragile.wav',
          'Fragile',
          'Tatsuro Yamashita',
        ),
        (artistFolder, '07. Atlas - Last_Song.wav', 'Last Song', 'Atlas'),
        (artistFolder, 'Mira - Atlas.wav', 'Atlas', 'Mira'),
        (sandbox, 'Atlas - Song - Live.wav', 'Song - Live', 'Atlas'),
        (sandbox, 'Last_Song.wav', 'Last Song', 'Unknown artist'),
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

const _youtubeUrl = 'https://youtu.be/example';

class _FakeYouTubeDownloader extends YouTubeDownloader {
  _FakeYouTubeDownloader(
    this.bytes, {
    this.hasThumbnail = true,
    this.thumbnailBytes,
    this.failDownload = false,
    this.wait = Duration.zero,
  });

  final List<int> bytes;
  final bool hasThumbnail;
  final Uint8List? thumbnailBytes;
  final bool failDownload;
  late File target;
  final Duration wait;
  int resolveCalls = 0;
  int downloadCalls = 0;

  @override
  Future<YouTubeTrackInfo> convert(
    String url, {
    String quality = youTubeAudioQuality,
  }) async {
    expect(url, _youtubeUrl);
    return const YouTubeTrackInfo(
      videoId: 'example',
      title: 'Atlas - Latest Song',
      pageUrl: 'https://provider.example/latest.html',
    );
  }

  @override
  Future<YouTubeResolvedLink> resolveLink(YouTubeTrackInfo info) async {
    resolveCalls++;
    return YouTubeResolvedLink(
      url: Uri.parse('https://audio.example/latest.mp3'),
      pageUrl: info.pageUrl,
      wait: wait,
    );
  }

  @override
  Future<void> download(
    YouTubeResolvedLink link,
    File target, {
    void Function(double? fraction)? onProgress,
  }) async {
    downloadCalls++;
    this.target = target;
    addTearDown(() async {
      if (await target.exists()) await target.delete();
      if (await target.parent.exists()) await target.parent.delete();
    });
    await target.writeAsBytes(bytes);
    if (failDownload) throw const YouTubeDownloadException('Interrupted.');
    onProgress?.call(1);
  }

  @override
  Future<({Uint8List bytes, String extension})?> thumbnail(
    YouTubeTrackInfo info,
  ) async => hasThumbnail
      ? (bytes: thumbnailBytes ?? fixtureCover, extension: 'png')
      : null;
}
