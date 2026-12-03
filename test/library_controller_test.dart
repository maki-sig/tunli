import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tunli/data/library_store.dart';
import 'package:tunli/models/track.dart';
import 'package:tunli/models/track_filter.dart';
import 'package:tunli/models/track_group.dart';
import 'package:tunli/state/library_controller.dart';
import 'package:tunli/state/track_query.dart';

import 'support/fixtures.dart';
import 'support/wave_fixture.dart';

class _RecordingStore extends InMemoryLibraryStore {
  _RecordingStore(List<Track> tracks) : super(tracks: tracks);

  int saves = 0;
  bool failSave = false;

  @override
  Future<void> save(List<Track> tracks) async {
    saves++;
    if (failSave) throw const FileSystemException('Test save failure');
    await super.save(tracks);
  }
}

class _CoverStore extends FileLibraryStore {
  _CoverStore(super.directory);

  int saves = 0;
  String? coverBeforeSave;
  bool failSave = false;

  @override
  Future<void> save(List<Track> tracks) async {
    saves++;
    if (coverBeforeSave case final path?) {
      expect(await File(path).exists(), isTrue);
    }
    if (failSave) throw const FileSystemException('Test save failure');
    await super.save(tracks);
  }
}

void main() {
  test(
    'track edits commit lyrics removal with metadata and preserve shared files',
    () async {
      final track = testTrack('edited');
      final other = testTrack('shared');
      final store = _RecordingStore([]);
      final lyrics = await store.writeLyrics(
        Uint8List.fromList(utf8.encode('Attached')),
        'shared',
        'txt',
      );
      await store.save([
        track.copyWith(lyricsPath: lyrics),
        other.copyWith(lyricsPath: lyrics),
      ]);
      final library = LibraryController(store);
      addTearDown(library.dispose);
      await library.load();

      Future<void> edit() => library.updateTrackDetails(
        track.id,
        title: 'New title',
        artist: track.artist,
        album: track.album,
        genre: track.genre,
        removeLyricsPath: lyrics,
      );
      store.failSave = true;
      await expectLater(edit(), throwsA(isA<FileSystemException>()));
      expect(library.byId(track.id)?.title, track.title);
      expect(await library.lyricsText(track.id), 'Attached');
      expect((await store.load()).first.lyricsPath, lyrics);

      store.failSave = false;
      final savesBefore = store.saves;
      await edit();
      final saved = (await store.load()).first;
      expect(store.saves, savesBefore + 1);
      expect(saved.title, 'New title');
      expect(saved.lyricsPath, isNull);
      expect(await library.lyricsText(other.id), 'Attached');

      await library.setLyrics(
        track.id,
        bytes: Uint8List.fromList(utf8.encode('Replacement')),
        extension: 'txt',
      );
      await edit();
      expect(await library.lyricsText(track.id), 'Replacement');
    },
  );

  test(
    'removeMany persists once and deletes only the selected managed files',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'tunli-bulk-remove-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = _CoverStore(directory);
      final source = File(p.join(directory.path, 'source.wav'));
      await source.writeAsBytes([0, 1, 2]);
      final tracks = [
        for (final id in ['a', 'b', 'c'])
          testTrack(id).copyWith(
            filePath: await store.copyAudio(source.path, id, 'wav'),
            artPath: await store.writeArt(fixtureCover, id, 'png'),
          ),
      ];
      await store.save(tracks);
      final library = LibraryController(store);
      addTearDown(library.dispose);
      await library.load();
      final removals = <Set<String>>[];
      library.addTracksRemovedListener((ids) async => removals.add(ids));
      final savesBefore = store.saves;
      await library.removeMany(['a', 'c', 'c', 'missing']);
      expect(store.saves, savesBefore + 1);
      expect(removals, [
        {'a', 'c'},
      ]);
      expect((await store.load()).map((track) => track.id), ['b']);
      for (final track in tracks) {
        expect(await File(track.filePath).exists(), track.id == 'b');
        expect(await File(track.artPath!).exists(), track.id == 'b');
      }

      await library.removeMany(['missing']);
      await library.removeMany([]);
      expect(store.saves, savesBefore + 1);
      expect(removals, hasLength(1));
    },
  );

  test(
    'managed lyrics survive reload and clean up replacements and removals',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'tunli-lyrics-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = _CoverStore(directory);
      final track = testTrack('lyrics');
      await store.save([track]);
      final library = LibraryController(store);
      addTearDown(library.dispose);
      await library.load();

      Future<void> attach(String text, String extension) => library.setLyrics(
        track.id,
        bytes: Uint8List.fromList(utf8.encode(text)),
        extension: extension,
      );

      const firstText = '[00:04] First';
      await attach(firstText, 'LRC');
      final first = library.byId(track.id)!.lyricsPath!;
      expect(p.dirname(first), p.join(directory.path, 'lyrics'));
      expect(p.extension(first), '.lrc');
      expect(await library.lyricsText(track.id), firstText);
      expect(
        await library.storageUsage(),
        track.fileSize + utf8.encode(firstText).length,
      );
      await library.load();
      expect(library.byId(track.id)!.lyricsPath, first);

      store.failSave = true;
      await expectLater(
        attach('Unsaved', 'txt'),
        throwsA(isA<FileSystemException>()),
      );
      store.failSave = false;
      expect(await library.lyricsText(track.id), firstText);
      expect(
        await Directory(p.dirname(first))
            .list()
            .map((file) => file.path)
            .toList(),
        [first],
      );

      await attach('New lyrics', 'txt');
      final replacement = library.byId(track.id)!.lyricsPath!;
      expect(replacement, isNot(first));
      expect(await File(first).exists(), isFalse);
      expect(await library.lyricsText(track.id), 'New lyrics');
      await library.removeLyrics(track.id);
      expect(await library.lyricsText(track.id), isNull);
      expect((await store.load()).single.lyricsPath, isNull);
      expect(await File(replacement).exists(), isFalse);

      await attach('The file is removed externally', 'txt');
      await File(library.byId(track.id)!.lyricsPath!).delete();
      expect(await library.lyricsText(track.id), isNull);
      await attach('Delete with track', 'txt');
      final deleted = library.byId(track.id)!.lyricsPath!;
      await library.remove(track.id);
      expect(await File(deleted).exists(), isFalse);
      expect(await store.load(), isEmpty);
    },
  );

  test(
    'lyrics paths relocate and reads are confined to managed files',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'tunli-lyrics-paths-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = FileLibraryStore(directory);
      final misplaced = File(p.join(directory.path, 'outside.lrc'));
      await misplaced.writeAsString('outside');
      expect(await store.readLyrics(misplaced.path), isNull);
      final path = await store.writeLyrics(
        Uint8List.fromList([0xff, 0x61]),
        'track',
        'lrc',
      );
      await store.save([
        testTrack(
          'track',
          lyricsPath: p.join('old-container', 'lyrics', 'track.lrc'),
        ),
        testTrack('bad', lyricsPath: '..', artPath: '..'),
      ]);
      final tracks = await store.load();
      expect(tracks.first.lyricsPath, path);
      expect(tracks.last.lyricsPath, isNull);
      expect(tracks.last.artPath, isNull);
      expect(await store.readLyrics(path), '\uFFFDa');
    },
  );

  test(
    'cover replacement rolls back on failure and removal persists',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'tunli-cover-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = _CoverStore(directory);
      final oldArt = await store.writeArt(fixtureCover, 'original', 'png');
      final original = testTrack('track', artPath: oldArt);
      await store.save([original]);
      final library = LibraryController(store);
      addTearDown(library.dispose);
      await library.load();
      store.coverBeforeSave = oldArt;
      var notified = 0;
      library.addListener(() => notified++);
      Future<void> edit({Uint8List? newCover, bool remove = false}) =>
          library.updateTrackDetails(
            original.id,
            title: 'Updated',
            artist: original.artist,
            album: original.album,
            genre: original.genre,
            newArtBytes: newCover,
            newArtExtension: newCover == null ? null : 'png',
            removeArt: remove,
          );

      store.failSave = true;
      await expectLater(
        edit(newCover: fixtureCover),
        throwsA(isA<FileSystemException>()),
      );
      expect(notified, 0);
      expect((await store.load()).single.artPath, oldArt);
      expect(library.tracks.single.title, original.title);
      expect(
        await Directory(p.dirname(oldArt))
            .list()
            .map((file) => file.path)
            .toList(),
        [oldArt],
      );

      store.failSave = false;
      await edit(newCover: fixtureCover);
      final updated = library.tracks.single;
      final newArt = updated.artPath!;
      expect(newArt, isNot(oldArt));
      expect(updated.title, 'Updated');
      expect((await store.load()).single.toJson(), updated.toJson());
      expect(await File(newArt).readAsBytes(), fixtureCover);
      expect(await File(oldArt).exists(), isFalse);
      expect(notified, 1);

      store.coverBeforeSave = newArt;
      await edit(remove: true);
      expect((await store.load()).single.artPath, isNull);
      expect(library.tracks.single.artPath, isNull);
      expect(await File(newArt).exists(), isFalse);
      expect(notified, 2);
      await edit(remove: true);
      expect(notified, 2);
    },
  );

  test(
    'metadata edits are durable and refresh groups, search and sort',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'tunli-edit-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = FileLibraryStore(directory);
      final source = await File(p.join(directory.path, 'source.wav'))
          .writeAsBytes([1, 2, 3]);
      final audio = await store.copyAudio(source.path, 'track', 'wav');
      final track = testTrack(
        'track',
        title: 'Old title',
        artPath: '/art/cover.png',
        favorite: true,
        labelsFromFilename: true,
      ).copyWith(filePath: audio, albumArtist: 'Various artists');
      final other = testTrack('other', album: 'Dusk', title: 'A track');
      await store.save([track, other]);
      final library = LibraryController(store);
      addTearDown(library.dispose);
      await library.load();
      final original = library.byId(track.id)!;
      for (final kind in GroupKind.values) {
        expect(library.groups(kind), isNotEmpty);
      }
      var notified = 0;
      library.addListener(() => notified++);

      await library.updateTrackDetails(
        track.id,
        title: ' New title ',
        artist: ' Atlas ',
        album: ' Dusk ',
        genre: ' Jazz ',
        year: 2024,
        trackNumber: 1 << 32,
      );

      final edited = library.byId(track.id)!;
      expect(notified, 1);
      expect(edited.toJson(), {
        ...original.toJson(),
        'title': 'New title',
        'artist': 'Atlas',
        'album': 'Dusk',
        'albumArtist': 'Various artists',
        'genre': 'Jazz',
        'year': 2024,
        'trackNumber': 1 << 32,
        'labelsFromFilename': false,
      });
      final reopened = await FileLibraryStore(directory).load();
      expect(reopened.first.toJson(), edited.toJson());
      expect(await File(audio).readAsBytes(), [1, 2, 3]);
      expect(library.groups(GroupKind.artist).first.name, 'Atlas');
      expect(library.groups(GroupKind.album).single.tracks, hasLength(2));
      expect(library.groups(GroupKind.genre).last.name, 'Jazz');
      expect(
        queryTracks(library.tracks, 'old title', const TrackFilter()),
        isEmpty,
      );
      expect(queryTracks(library.tracks, 'new title', const TrackFilter()), [
        edited,
      ]);
      expect(
        queryTracks(
          library.tracks,
          '',
          const TrackFilter(sort: TrackSort.album),
        ).map((track) => track.id),
        [track.id, other.id],
      );
    },
  );

  test(
    'clears optional values and skips repeated saves and missing IDs',
    () async {
      final original = testTrack(
        'track',
        labelsFromFilename: true,
      ).copyWith(albumArtist: 'Various artists', year: 2024, trackNumber: 7);
      final store = _RecordingStore([original]);
      final library = LibraryController(store);
      addTearDown(library.dispose);
      await library.load();
      var notified = 0;
      library.addListener(() => notified++);
      Future<void> edit(String id) => library.updateMetadata(
        id,
        title: ' ',
        artist: '',
        album: '',
        genre: '',
      );

      await edit(original.id);
      final track = library.tracks.single;
      expect(track.title, 'Unknown title');
      expect(track.artist, 'Unknown artist');
      expect(track.album, 'Unknown album');
      expect(track.genre, 'Uncategorized');
      expect(track.albumArtist, original.albumArtist);
      expect(track.year, isNull);
      expect(track.trackNumber, isNull);
      expect(track.labelsFromFilename, isFalse);
      await edit(original.id);
      await edit('missing');
      expect(library.tracks.single, same(track));
      expect(notified, 1);
      expect(store.saves, 1);
    },
  );

  test(
    'an unchanged label save records that filename labels were reviewed',
    () async {
      final track = testTrack('track', labelsFromFilename: true);
      final store = _RecordingStore([track]);
      final library = LibraryController(store);
      addTearDown(library.dispose);
      await library.load();

      await library.updateMetadata(
        track.id,
        title: track.title,
        artist: track.artist,
        album: track.album,
        genre: track.genre,
      );

      expect(store.saves, 1);
      expect(library.tracks.single.labelsFromFilename, isFalse);
    },
  );

  test(
    'a failed save leaves library state intact and can be retried',
    () async {
      final track = testTrack('track');
      final store = _RecordingStore([track])..failSave = true;
      final library = LibraryController(store);
      addTearDown(library.dispose);
      await library.load();
      var notified = 0;
      library.addListener(() => notified++);
      Future<void> edit() => library.updateMetadata(
        track.id,
        title: 'New title',
        artist: track.artist,
        album: track.album,
        genre: track.genre,
      );

      await expectLater(edit(), throwsA(isA<FileSystemException>()));
      expect(library.tracks.single, same(track));
      expect(notified, 0);
      expect((await store.load()).single, same(track));

      store.failSave = false;
      await edit();
      expect(library.tracks.single.title, 'New title');
      expect(notified, 1);
    },
  );
}
