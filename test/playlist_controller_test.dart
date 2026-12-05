import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tunli/data/library_store.dart';
import 'package:tunli/models/playlist.dart';
import 'package:tunli/playback/player_controller.dart';
import 'package:tunli/state/library_controller.dart';
import 'package:tunli/state/playlist_controller.dart';

import 'support/fixtures.dart';
import 'support/wave_fixture.dart';

class _RecordingStore extends InMemoryLibraryStore {
  _RecordingStore({super.tracks, super.playlists, super.playlistLayout});

  bool rejectSave = false;
  int saves = 0;
  String? lastCover;

  @override
  Future<void> savePlaylists(PlaylistCollection collection) async {
    saves++;
    if (rejectSave) throw StateError('Simulated playlist save failure');
    await super.savePlaylists(collection);
  }

  @override
  Future<String> writeArt(Uint8List bytes, String id, String extension) async =>
      lastCover = await super.writeArt(bytes, id, extension);
}

void main() {
  final a = testTrack('a');
  final b = testTrack('b');
  final c = testTrack('c');
  final now = DateTime.utc(2026);
  late _RecordingStore store;
  late LibraryController library;
  late PlaylistController playlists;

  setUp(() async {
    store = _RecordingStore(tracks: [a, b, c]);
    library = LibraryController(store);
    await library.load();
    playlists = PlaylistController(store, library);
    await playlists.load();
    addTearDown(() {
      playlists.dispose();
      library.dispose();
    });
  });

  test(
    'creates, updates, clears and deletes managed playlist covers',
    () async {
      await expectLater(
        playlists.createPlaylist(name: ' '),
        throwsFormatException,
      );
      final first = await playlists.createPlaylist(
        name: '  Night Drive ',
        coverBytes: fixtureCover,
        coverExtension: 'png',
      );
      final original = first.coverPath!;
      expect(first.name, 'Night Drive');
      expect(first.updatedAt, first.createdAt);
      expect(await store.artworkBytes(original), fixtureCover.length);
      expect((await store.loadPlaylists()).playlists.single, first);

      await playlists.updatePlaylist(
        first.id,
        name: ' Midnight ',
        newCoverBytes: fixtureCover,
      );
      final updated = playlists.byId(first.id)!;
      expect(updated.name, 'Midnight');
      expect(updated.createdAt, first.createdAt);
      expect(updated.coverPath, isNot(original));
      expect(await store.artworkBytes(original), 0);
      expect(await store.artworkBytes(updated.coverPath!), fixtureCover.length);

      await playlists.updatePlaylist(
        first.id,
        name: updated.name,
        removeCover: true,
      );
      expect(playlists.byId(first.id)?.coverPath, isNull);
      expect(await store.artworkBytes(updated.coverPath!), 0);
      final newest = await playlists.createPlaylist(
        name: 'Newest',
        coverBytes: fixtureCover,
      );
      expect(playlists.playlists.map((p) => p.id), [newest.id, first.id]);
      await playlists.deletePlaylist(newest.id);
      expect(await store.artworkBytes(newest.coverPath!), 0);
      await playlists.deletePlaylist(first.id);
      expect((await store.loadPlaylists()).playlists, isEmpty);
      expect((await store.load()).map((track) => track.id), [a.id, b.id, c.id]);
    },
  );

  test('failed cover writes to playlist JSON leave prior state and roll back the new image', () async {
    final item = await playlists.createPlaylist(
      name: 'Original',
      coverBytes: fixtureCover,
    );
    store.rejectSave = true;
    await expectLater(
      playlists.updatePlaylist(
        item.id,
        name: 'Unsaved',
        newCoverBytes: fixtureCover,
      ),
      throwsStateError,
    );
    expect(playlists.byId(item.id), same(item));
    expect(await store.artworkBytes(item.coverPath!), fixtureCover.length);
    expect(await store.artworkBytes(store.lastCover!), 0);
    await expectLater(
      playlists.createPlaylist(
        name: 'Unsaved playlist',
        coverBytes: fixtureCover,
      ),
      throwsStateError,
    );
    expect(await store.artworkBytes(store.lastCover!), 0);
    store.rejectSave = false;
    await playlists.updatePlaylist(item.id, name: 'Saved');
    expect((await store.loadPlaylists()).playlists.single.name, 'Saved');
  });

  test('membership is independent and library deletion prunes playlists and player', () async {
    final player = PlayerController(FakeAudioEngine(), library);
    addTearDown(player.dispose);
    await player.playTrack(b, sourceQueue: [a, b], queueTitle: 'Tracks');
    final one = await playlists.createPlaylist(name: 'One');
    final two = await playlists.createPlaylist(name: 'Two');
    await Future.wait([
      playlists.addTracks(one.id, [b.id, 'unknown', a.id, a.id]),
      playlists.addTracks(two.id, [a.id]),
    ]);
    expect(playlists.byId(one.id)?.trackIds, [a.id, b.id]);
    expect(playlists.byId(two.id)?.trackIds, [a.id]);

    final revision = playlists.revision;
    final saves = store.saves;
    await playlists.addTracks(one.id, [a.id]);
    await playlists.removeTrack(two.id, c.id);
    expect(playlists.revision, revision);
    expect(store.saves, saves);

    await playlists.removeTrack(one.id, a.id);
    expect(playlists.byId(one.id)?.trackIds, [b.id]);
    expect(playlists.byId(two.id)?.trackIds, [a.id]);
    expect(library.byId(a.id), isNotNull);
    await playlists.addTracks(one.id, [a.id]);
    await library.remove(a.id);
    expect(playlists.byId(one.id)?.trackIds, [b.id]);
    expect(playlists.byId(two.id)?.trackIds, isEmpty);
    expect((await store.loadPlaylists()).playlists.map((p) => p.trackIds), [
      isEmpty,
      [b.id],
    ]);
    expect(player.queue, [b]);
  });

  test(
    'Favorites reflects the library and stays first without playlist writes',
    () async {
      expect(playlists.favorites.trackIds, isEmpty);
      expect(playlists.displayedPlaylists.single.isSystem, isTrue);
      final first = await playlists.createPlaylist(name: 'First');
      final second = await playlists.createPlaylist(name: 'Second');
      final savedWrites = store.saves;
      await library.toggleFavorite(c.id);
      await library.toggleFavorite(a.id);
      expect(playlists.favorites.trackIds, [a.id, c.id]);
      expect(playlists.byId(Playlist.favoritesId)?.coverPath, isNull);
      expect(playlists.displayedPlaylists.map((p) => p.id), [
        Playlist.favoritesId,
        second.id,
        first.id,
      ]);
      await library.toggleFavorite(a.id);
      expect(playlists.favorites.trackIds, [c.id]);
      expect(store.saves, savedWrites);
      expect((await store.loadPlaylists()).playlists, [second, first]);
    },
  );

  test('manual mutations aimed at Favorites are silent no-ops', () async {
    final revision = playlists.revision;
    const id = Playlist.favoritesId;
    await playlists.updatePlaylist(id, name: '', newCoverBytes: Uint8List(0));
    await playlists.deletePlaylist(id);
    await playlists.addTracks(id, [a.id]);
    await playlists.removeTrack(id, a.id);
    expect(playlists.favorites.trackIds, isEmpty);
    expect(playlists.playlists, isEmpty);
    expect(playlists.revision, revision);
    expect(store.saves, 0);
    expect(store.lastCover, isNull);
  });

  test(
    'in-memory store discards system playlists and the reserved ID',
    () async {
      final system = Playlist.favorites([a.id]);
      final reserved = Playlist.fromJson(system.toJson());
      final otherStore = InMemoryLibraryStore(playlists: [system, reserved]);
      expect(system.toJson(), isNot(contains('isSystem')));
      expect(reserved.isSystem, isFalse);
      expect((await otherStore.loadPlaylists()).playlists, isEmpty);
      await otherStore.savePlaylists(
        PlaylistCollection(
          layout: PlaylistLayout.grid,
          playlists: [system, reserved],
        ),
      );
      final stored = await otherStore.loadPlaylists();
      expect(stored.playlists, isEmpty);
      expect(stored.layout, PlaylistLayout.grid);
    },
  );

  test('layout saves and playlist mutations preserve each other', () async {
    final first = await playlists.createPlaylist(name: 'First');
    final second = await playlists.createPlaylist(name: 'Second');
    await Future.wait([
      playlists.addTracks(first.id, [a.id, b.id]),
      playlists.setLayout(PlaylistLayout.grid),
      playlists.addTracks(second.id, [c.id]),
    ]);
    final collection = await store.loadPlaylists();
    expect(collection.layout, PlaylistLayout.grid);
    expect(collection.playlists.map((p) => p.id), [second.id, first.id]);
    expect(collection.playlists.map((p) => p.trackIds), [
      [c.id],
      [a.id, b.id],
    ]);
    final restored = PlaylistController(store, library);
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.layout, PlaylistLayout.grid);
    expect(restored.playlists, collection.playlists);
    final revision = playlists.revision;
    final saves = store.saves;
    await playlists.setLayout(PlaylistLayout.grid);
    expect(playlists.revision, revision);
    expect(store.saves, saves);

    store.rejectSave = true;
    await playlists.setLayout(PlaylistLayout.list);
    expect(playlists.layout, PlaylistLayout.grid);
    expect(playlists.revision, revision);
    expect(playlists.takeWarning(), 'The playlist layout could not be saved.');
    expect((await store.loadPlaylists()).layout, PlaylistLayout.grid);
  });

  test('library removal succeeds when playlist save fails and load repairs membership', () async {
    final item = await playlists.createPlaylist(name: 'One');
    await playlists.addTracks(item.id, [a.id, b.id]);
    store.rejectSave = true;
    await library.remove(a.id);
    expect(library.byId(a.id), isNull);
    expect(playlists.takeWarning(), 'The playlists could not be updated.');
    expect(playlists.tracksOf(playlists.byId(item.id)!), [b]);
    expect((await store.loadPlaylists()).playlists.single.trackIds, [
      a.id,
      b.id,
    ]);

    store.rejectSave = false;
    await playlists.load();
    expect((await store.loadPlaylists()).playlists.single.trackIds, [b.id]);
  });

  test('load preserves IDs when the library is empty and repairs once it is available', () async {
    final item = Playlist(
      id: 'saved',
      name: 'Saved',
      trackIds: [a.id, 'missing'],
      createdAt: now,
      updatedAt: now,
    );
    final otherStore = _RecordingStore(
      playlists: [item],
      playlistLayout: PlaylistLayout.grid,
    );
    final otherLibrary = LibraryController(otherStore);
    final otherPlaylists = PlaylistController(otherStore, otherLibrary);
    addTearDown(() {
      otherPlaylists.dispose();
      otherLibrary.dispose();
    });
    await otherLibrary.load();
    await otherPlaylists.load();
    expect(otherPlaylists.playlists.single.trackIds, item.trackIds);
    expect(otherStore.saves, 0);
    await otherLibrary.add(a);
    await otherPlaylists.load();
    expect((await otherStore.loadPlaylists()).playlists.single.trackIds, [
      a.id,
    ]);
    expect(otherStore.saves, 1);
    expect(otherPlaylists.layout, PlaylistLayout.grid);
    expect((await otherStore.loadPlaylists()).layout, PlaylistLayout.grid);
  });

  test(
    'file store relocates covers and handles malformed entries and files',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'tunli-playlists-test-',
      );
      addTearDown(() => dir.delete(recursive: true));
      final fileStore = FileLibraryStore(dir);
      final item = Playlist(
        id: 'mix',
        name: 'Mix',
        trackIds: [a.id, b.id],
        coverPath: p.join(dir.path, 'old', 'cover.png'),
        createdAt: now,
        updatedAt: now.add(const Duration(days: 1)),
      );
      await fileStore.savePlaylists(
        PlaylistCollection(
          playlists: [
            Playlist.favorites([a.id]),
            item,
          ],
          layout: PlaylistLayout.grid,
        ),
      );
      final json = jsonDecode(
        await File(p.join(dir.path, 'playlists.json')).readAsString(),
      ) as Map<String, dynamic>;
      expect(json['layout'], 'grid');
      expect((json['playlists'] as List).map((value) => value['id']), [
        item.id,
      ]);
      final collection = await fileStore.loadPlaylists();
      expect(collection.layout, PlaylistLayout.grid);
      final reloaded = collection.playlists.single;
      final expectedPath = p.join(dir.path, 'art', 'cover.png');
      expect(reloaded.toJson(), {...item.toJson(), 'coverPath': expectedPath});

      final file = File(p.join(dir.path, 'playlists.json'));
      await file.writeAsString(
        jsonEncode({
          'version': 1,
          'playlists': [
            null,
            {'id': 'invalid', 'name': false},
            Playlist.favorites([b.id]).toJson(),
            {
              ...item.toJson(),
              'description': 'Old saved description',
              'trackIds': [a.id, 42, a.id, b.id],
              'createdAt': 'invalid',
            },
          ],
        }),
      );
      final legacy = await fileStore.loadPlaylists();
      expect(legacy.layout, PlaylistLayout.list);
      final repaired = legacy.playlists.single;
      expect(repaired.id, item.id);
      expect(repaired.name, item.name);
      expect(repaired.coverPath, expectedPath);
      await fileStore.savePlaylists(legacy);
      final rewritten =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      expect(rewritten['version'], 1);
      expect((rewritten['playlists'] as List).single, repaired.toJson());
      expect(
        (rewritten['playlists'] as List).single,
        isNot(contains('description')),
      );
      await file.writeAsString(jsonEncode({...json, 'layout': 'unknown'}));
      expect((await fileStore.loadPlaylists()).layout, PlaylistLayout.list);
      expect(repaired.trackIds, [a.id, b.id]);
      expect(
        repaired.createdAt,
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );
      expect(fileStore.warnings, isEmpty);
      await file.writeAsString('{');
      expect((await fileStore.loadPlaylists()).playlists, isEmpty);
      expect(fileStore.warnings, ['The saved playlists could not be read.']);
    },
  );
}
