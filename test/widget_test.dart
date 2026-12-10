import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show SemanticsAction;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerScrollEvent;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;
import 'package:tunli/app.dart';
import 'package:tunli/core/constants.dart';
import 'package:tunli/core/youtube_gradient_cover.dart';
import 'package:tunli/core/theme.dart';
import 'package:tunli/data/folder_scan_service.dart';
import 'package:tunli/data/import_service.dart';
import 'package:tunli/data/library_store.dart';
import 'package:tunli/data/lrclib_client.dart';
import 'package:tunli/data/metadata_service.dart';
import 'package:tunli/data/settings_store.dart';
import 'package:tunli/data/youtube_downloader.dart';
import 'package:tunli/models/player_snapshot.dart';
import 'package:tunli/models/playlist.dart';
import 'package:tunli/models/track.dart';
import 'package:tunli/playback/equalizer.dart';
import 'package:tunli/playback/player_controller.dart';
import 'package:tunli/screens/edit_playlist_page.dart';
import 'package:tunli/screens/edit_track_details_page.dart';
import 'package:tunli/screens/full_player_page.dart';
import 'package:tunli/screens/group_detail_page.dart';
import 'package:tunli/screens/library_page.dart';
import 'package:tunli/screens/settings_page.dart';
import 'package:tunli/screens/tracks_page.dart';
import 'package:tunli/state/library_controller.dart';
import 'package:tunli/state/playlist_controller.dart';
import 'package:tunli/state/settings_controller.dart';
import 'package:tunli/widgets/app_bottom_nav.dart';
import 'package:tunli/widgets/artwork.dart';
import 'package:tunli/widgets/fade_popup_menu.dart';
import 'package:tunli/widgets/playlist_cover.dart';
import 'package:tunli/widgets/popup_action_label.dart';
import 'package:tunli/widgets/queue_sheet.dart';
import 'package:tunli/widgets/ring_progress.dart';
import 'package:tunli/widgets/seek_bar.dart';
import 'package:tunli/widgets/track_tile.dart';

import 'support/fixtures.dart';
import 'support/wave_fixture.dart';

class _FakeCoverPicker extends FilePickerPlatform {
  _FakeCoverPicker({
    this.type = FileType.custom,
    this.extensions = const ['jpg', 'jpeg', 'png'],
  });

  final FileType type;
  final List<String>? extensions;
  PlatformFile? cover;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    expect(type, this.type);
    expect(allowedExtensions, extensions);
    return cover;
  }
}

final class _PickedCover extends PlatformFile {
  _PickedCover(this.bytes, {this.reportedLength, this.name = 'cover.jpg'});

  final Uint8List bytes;
  final int? reportedLength;

  @override
  final String name;
  @override
  Uri get uri => Uri.file(name);
  @override
  Never get xFile => throw UnimplementedError();
  @override
  int? lengthSync() => reportedLength;
  @override
  Future<int> length() async => bytes.length;
  @override
  Future<Uint8List> readAsBytes() async => bytes;
  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);
}

class _FakeMetadata extends MetadataService {
  Completer<({Uint8List bytes, String extension})?>? coverRead;
  int coverCalls = 0;

  @override
  Future<({Uint8List bytes, String extension})?> cover(String path) async {
    coverCalls++;
    return await coverRead?.future;
  }
}

class _FakeFolders extends FolderScanService {
  _FakeFolders(this.names);

  final List<String> names;

  @override
  Stream<FolderAudio> scan(String folder, List<String> excluded) async* {
    for (final name in names) {
      yield (name: name, path: '/source/$name', uri: null, size: 100);
    }
  }
}

class _FakeDeviceScan extends _FakeFolders {
  _FakeDeviceScan(super.names, {this.deny = false});

  final bool deny;

  @override
  bool get supportsDeviceScan => true;

  @override
  Stream<FolderAudio> scanDevice(
    List<String> excluded, {
    required bool Function() isCancelled,
  }) async* {
    if (deny) throw const AudioScanPermissionDenied();
    yield* scan('device', excluded);
  }
}

class _FakeImport extends ImportService {
  _FakeImport(super.library) : super(metadata: _FakeMetadata());

  final read = Completer<void>();
  final picks = [
    ImportFile('Fresh.wav', '/source/Fresh.wav'),
    ImportFile('Fresh.wav', '/elsewhere/Fresh.wav'),
  ];

  @override
  bool get supportsFolders => scanFolders != null;

  FolderScanService? scanFolders;

  @override
  FolderScanService get folders => scanFolders ?? super.folders;

  @override
  Future<List<ImportFile>> pickFiles() async => picks;

  @override
  Future<void> inspect(ImportFile item) async {
    await read.future;
    item.size = 100;
    item.tags = const TrackMetadata(
      title: 'Fresh',
      artist: 'Rina',
      album: 'New',
      genre: 'Jazz',
    );
    item.status = ImportStatus.ready;
  }

  Completer<void>? conversionGate, preparationGate, downloadGate;
  YouTubeDownloadException? downloadError;
  Uint8List? downloadCover;
  int downloadCalls = 0;

  @override
  Future<ImportFile> downloadYouTube(
    String url, {
    void Function(YouTubeDownloadProgress)? onProgress,
  }) async {
    downloadCalls++;
    onProgress?.call(
      const YouTubeDownloadProgress(YouTubeDownloadPhase.converting),
    );
    await conversionGate?.future;
    if (downloadError case final error?) throw error;
    onProgress?.call(
      const YouTubeDownloadProgress(YouTubeDownloadPhase.preparing, 0.25),
    );
    await preparationGate?.future;
    onProgress?.call(
      const YouTubeDownloadProgress(YouTubeDownloadPhase.downloading, 0.5),
    );
    await downloadGate?.future;
    return ImportFile(
        'Fresh - Download.mp3',
        '/download/Fresh - Download.mp3',
        fingerprintOverride: 'yt:fresh',
        art: downloadCover == null
            ? null
            : (bytes: downloadCover!, extension: 'png'),
      )
      ..size = 100
      ..tags = const TrackMetadata(
        title: 'Fresh',
        artist: 'Download',
        album: 'YouTube',
        genre: 'Uncategorized',
      )
      ..status = ImportStatus.ready;
  }

  Completer<bool>? importGate;

  @override
  Future<void> importOne(ImportFile item) async {
    if (await importGate?.future == false) {
      item.status = ImportStatus.failed;
      item.error = 'This file could not be imported';
      return;
    }
    final tags = item.tags!;
    await library.add(
      Track(
        id: 'fresh',
        title: tags.title,
        artist: tags.artist,
        album: tags.album,
        genre: tags.genre,
        duration: tags.duration,
        filePath: item.path!,
        fileSize: item.size,
        sourceFingerprint: item.fingerprint,
        addedAt: DateTime.utc(2026),
      ),
    );
    item.status = ImportStatus.done;
  }
}

class _MemorySettingsStore implements SettingsStore {
  ThemeMode mode = ThemeMode.system;
  bool rejectSave = false;
  List<String> importFolders = const [];
  bool autoImportScanned = false;

  @override
  Future<AppSettings> load() async => AppSettings(
    themeMode: mode,
    crossfadeSeconds: crossfadeSeconds,
    importFolders: importFolders,
    autoScanOnLaunch: importFolders.isNotEmpty,
    autoImportScanned: autoImportScanned,
  );

  int crossfadeSeconds = 0;

  @override
  Future<void> save(AppSettings value) async {
    if (rejectSave) throw StateError('Simulated save failure');
    mode = value.themeMode;
    crossfadeSeconds = value.crossfadeSeconds;
  }
}

class _QueryCountingTrack extends Track {
  _QueryCountingTrack()
    : super(
        id: 'counted',
        title: 'Song 000',
        artist: 'Profile Artist',
        album: 'Profile Album',
        genre: 'Jazz',
        duration: const Duration(minutes: 1),
        filePath: '/music/counted.wav',
        fileSize: 1024,
        sourceFingerprint: 'counted.wav:1024',
        addedAt: DateTime.utc(2026),
        labelsFromFilename: false,
      );

  int searchReads = 0;

  @override
  String get searchHaystack {
    searchReads++;
    return super.searchHaystack;
  }
}

class _RejectingPlaylistStore extends InMemoryLibraryStore {
  _RejectingPlaylistStore({required super.tracks});

  String? blockedId;

  @override
  Future<void> savePlaylists(PlaylistCollection collection) async {
    if (collection.playlists.any(
      (playlist) => playlist.id == blockedId && playlist.trackIds.isNotEmpty,
    )) {
      throw StateError('Simulated playlist save failure');
    }
    await super.savePlaylists(collection);
  }
}

class _DelayedSeekEngine extends FakeAudioEngine {
  Completer<void>? seekGate;

  @override
  Future<void> seek(Duration position) async {
    await super.seek(position);
    await seekGate?.future;
  }
}

class _EqualizerAudioEngine extends FakeAudioEngine {
  @override
  final equalizer = const AndroidEqualizer('full-player-test');
}

class _DelayedSourceEngine extends FakeAudioEngine {
  final ready = Completer<void>();

  @override
  Future<void> setSource(String filePath) async {
    await ready.future;
    await super.setSource(filePath);
  }
}

Future<
  ({
    PlayerController player,
    FakeAudioEngine engine,
    LibraryController library,
    PlaylistController playlists,
  })
>
_pumpApp(
  WidgetTester tester,
  List<Track> tracks, {
  bool fakeImport = false,
  LrclibClient? lrclibClient,
  void Function(_FakeImport)? onImporter,
  SettingsStore? settingsStore,
  Key? repaintBoundaryKey,
  FakeAudioEngine? audioEngine,
  LibraryStore? libraryStore,
}) async {
  final store = libraryStore ?? InMemoryLibraryStore(tracks: tracks);
  final library = LibraryController(store);
  await library.load();
  final playlists = PlaylistController(store, library);
  await playlists.load();
  final engine = audioEngine ?? FakeAudioEngine();
  final player = PlayerController(engine, library);
  final settings = SettingsController(settingsStore ?? _MemorySettingsStore());
  await settings.load();
  final importer = fakeImport ? _FakeImport(library) : null;
  if (importer != null) onImporter?.call(importer);
  final app = TunliApp(
    library: library,
    playlists: playlists,
    player: player,
    settings: settings,
    importer: importer,
    lrclibClient: lrclibClient,
    debounce: Duration.zero,
  );
  await tester.pumpWidget(
    repaintBoundaryKey == null
        ? app
        : RepaintBoundary(key: repaintBoundaryKey, child: app),
  );
  await tester.pumpAndSettle();
  return (
    player: player,
    engine: engine,
    library: library,
    playlists: playlists,
  );
}

Future<void> _nav(WidgetTester tester, String name) async {
  await tester.tap(_navDestination(name));
  await tester.pumpAndSettle();
}

Finder _navSemantics(String name) => find.descendant(
  of: find.byType(AppBottomNav),
  matching: find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == name,
  ),
);

Finder _navDestination(String name) =>
    find.descendant(of: _navSemantics(name), matching: find.byType(InkWell));

Future<void> _openPlayer(WidgetTester tester, String title) async {
  await tester.tap(
    find.descendant(
      of: find.byKey(const ValueKey('mini-player')),
      matching: find.text(title),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openFullPlayerMore(WidgetTester tester) async {
  final more = find.byKey(const ValueKey('full-player-more'));
  await tester.ensureVisible(more);
  await tester.tap(more);
  await tester.pumpAndSettle();
}

Future<void> _selectFullPlayerAction(WidgetTester tester, String key) async {
  await _openFullPlayerMore(tester);
  await tester.tap(find.byKey(ValueKey('full-player-$key')));
  await tester.pumpAndSettle();
}

Finder _inFullPlayer(Finder matching) =>
    find.descendant(of: find.byType(FullPlayerPage), matching: matching);

Finder _playerActionWithTooltip(String message) => _inFullPlayer(
  find.byWidgetPredicate(
    (widget) => widget is Tooltip && widget.message == message,
  ),
);

Future<void> _dragQueueRow(WidgetTester tester, int from, int to) async {
  final sheet = find.byType(QueueSheet);
  final handles = find.descendant(
    of: sheet,
    matching: find.byIcon(Icons.drag_indicator),
  );
  final rows = find.descendant(of: sheet, matching: find.byType(QueueRow));
  final start = tester.getCenter(handles.at(from));
  final target = tester.getRect(rows.at(to));
  final gesture = await tester.startGesture(start);
  await tester.pump();
  final direction = to > from ? 1 : -1;
  await gesture.moveBy(Offset(0, 20.0 * direction));
  await tester.pump();
  await gesture.moveTo(Offset(start.dx, target.center.dy - 5 * direction));
  await tester.pump(const Duration(milliseconds: 300));
  await gesture.up();
  await tester.pumpAndSettle();
}

Future<void> _selectTrackAction(
  WidgetTester tester,
  String title,
  String action,
) async {
  await tester.tap(find.byTooltip('Options for $title'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(action));
  await tester.pumpAndSettle();
}

void _expectPopupIcon(
  WidgetTester tester,
  String label,
  IconData icon, {
  Color? color,
}) {
  final item = find.widgetWithText(PopupActionLabel, label);
  expect(item, findsOneWidget);
  final glyph = find.descendant(of: item, matching: find.byIcon(icon));
  expect(tester.widget<Icon>(glyph).size, 18);
  expect(tester.widget<Icon>(glyph).color, color);
  expect(
    tester.getRect(glyph).right,
    lessThan(
      tester
          .getRect(find.descendant(of: item, matching: find.text(label)))
          .left,
    ),
  );
}

Finder _metadataField(String label) => find.descendant(
  of: find.byKey(ValueKey('edit-field-$label')),
  matching: find.byType(TextField),
);

final _themeSelector = find.byKey(const ValueKey('settings-theme-mode'));

Future<void> _selectTheme(WidgetTester tester, String name) async {
  await tester.tap(
    find
        .descendant(of: _themeSelector, matching: find.text(name))
        .hitTestable(),
  );
}

Future<void> _enterMetadata(
  WidgetTester tester,
  String label,
  String value,
) async {
  final field = _metadataField(label);
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
  await tester.pumpAndSettle();
}

void _expectSeparatedControls(
  WidgetTester tester,
  List<Finder> controls, {
  double gap = 4,
}) {
  final bounds = controls.map(tester.getRect).toList();
  for (final control in controls) {
    final size = tester.getSize(control);
    expect(size.width, greaterThanOrEqualTo(controlHeight));
    expect(size.height, greaterThanOrEqualTo(controlHeight));
  }
  for (var i = 1; i < bounds.length; i++) {
    expect(
      bounds[i].left - bounds[i - 1].right,
      greaterThanOrEqualTo(gap - 0.001),
    );
  }
}

double _contrastRatio(Color first, Color second) {
  final a = first.computeLuminance();
  final b = second.computeLuminance();
  return (math.max(a, b) + .05) / (math.min(a, b) + .05);
}

void main() {
  test('full-player progress track has 3:1 contrast in both themes', () {
    for (final palette in [AppPalette.dark, AppPalette.light]) {
      final background = palette.background.computeLuminance();
      final track = Color.alphaBlend(
        palette.progressTrack,
        palette.background,
      ).computeLuminance();
      final contrast =
          (math.max(background, track) + .05) /
          (math.min(background, track) + .05);
      expect(contrast, greaterThanOrEqualTo(3));
    }
  });

  final a = testTrack(
    'a',
    title: 'Long Light',
    artist: 'Rina',
    genre: 'Rock',
    favorite: true,
  );
  final b = testTrack(
    'b',
    title: 'Night Road',
    artist: 'Mira',
    album: 'North',
    genre: 'Jazz',
  );
  final c = testTrack(
    'c',
    title: 'Wide Sky',
    artist: 'Mira',
    album: 'North',
    genre: 'Electronic',
  );

  testWidgets('lyrics replace the cover and the header has no Stop action', (
    tester,
  ) async {
    await _pumpApp(tester, [a]);
    await tester.tap(find.text(a.title));
    await tester.pumpAndSettle();
    await _openPlayer(tester, a.title);
    final semantics = tester.ensureSemantics();
    try {
      await tester.pump();
      expect(find.byKey(const ValueKey('full-player-stop')), findsNothing);
      expect(find.bySemanticsLabel('Stop playback'), findsNothing);
      final cover = find.byKey(const ValueKey('full-player-artwork'));
      final lyrics = find.byKey(const ValueKey('full-player-lyrics'));
      final panel = find.byKey(const ValueKey('full-player-lyrics-panel'));
      final mountedPanel = find.byKey(
        const ValueKey('full-player-lyrics-panel'),
        skipOffstage: false,
      );
      expect(mountedPanel, findsNothing);
      final coverSize = tester.getSize(cover);
      await tester.ensureVisible(lyrics);
      await tester.tap(lyrics);
      await tester.pumpAndSettle();
      expect(cover, findsNothing);
      expect(tester.getSize(panel), coverSize);
      expect(find.text('Lyrics not found'), findsOneWidget);
      expect(find.byKey(const ValueKey('lyrics-import')), findsOneWidget);
      expect(find.bySemanticsLabel('Import .lrc or .txt file'), findsOneWidget);
      await tester.tap(lyrics);
      await tester.pumpAndSettle();
      expect(cover, findsOneWidget);
      expect(panel, findsNothing);
      expect(mountedPanel, findsOneWidget);
      expect(mountedPanel.hitTestable(), findsNothing);
      expect(find.bySemanticsLabel('Import .lrc or .txt file'), findsNothing);
    } finally {
      semantics.dispose();
    }
  });

  for (final scenario in [
    'automatic',
    'details',
    'empty',
    'again',
    'version',
  ]) {
    testWidgets('online lyrics $scenario', (tester) async {
      final details = scenario == 'details';
      final empty = scenario == 'empty';
      final again = scenario == 'again';
      final version = scenario == 'version';
      final menuAction = details || again || version;
      final chooses = details || version;
      if (details) {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 470);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
      }
      final response = Completer<http.Response>();
      var detailsSearches = 0;
      final client = LrclibClient(
        client: MockClient((request) async {
          expect(request.url.queryParameters, {
            'track_name': details ? 'Alternate title' : a.title,
            'artist_name': a.artist,
          });
          if (details && ++detailsSearches == 2) {
            return http.Response('[]', 200);
          }
          return response.future;
        }),
      );
      addTearDown(client.close);
      final app = await _pumpApp(tester, [a], lrclibClient: client);
      if (menuAction) {
        await app.library.setLyrics(
          a.id,
          bytes: Uint8List.fromList(utf8.encode('[00:00] Original lyric')),
          extension: 'lrc',
        );
      }
      await tester.tap(find.text(a.title));
      await tester.pumpAndSettle();
      await _openPlayer(tester, a.title);
      final toggle = find.byKey(const ValueKey('full-player-lyrics'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      final automatic = find.byKey(const ValueKey('lyrics-search-online'));
      final local = find.byKey(const ValueKey('lyrics-import'));
      expect(find.byKey(const ValueKey('lyrics-search-details')), findsNothing);
      if (menuAction) {
        final menu = find.byKey(const ValueKey('lyrics-menu'));
        await tester.ensureVisible(menu);
        await tester.tap(menu);
        await tester.pumpAndSettle();
        for (final (label, icon) in [
          ('Edit lyrics', Icons.edit_note_rounded),
          ('Adjust timing', Icons.schedule_rounded),
          ('Search again', Icons.travel_explore_rounded),
          ('Search with different details', Icons.manage_search_rounded),
          ('Choose a version', Icons.list_alt_rounded),
          ('Remove lyrics', Icons.delete_outline_rounded),
        ]) {
          _expectPopupIcon(tester, label, icon);
        }
        await tester.tap(
          find.byKey(
            ValueKey(
              details
                  ? 'lyrics-menu-search-details'
                  : again
                  ? 'lyrics-menu-search-again'
                  : 'lyrics-menu-choose-version',
            ),
          ),
        );
      } else {
        expect(find.text('Search online'), findsOneWidget);
        expect(tester.getSize(automatic).width, tester.getSize(local).width);
        expect(find.text('Import .lrc or .txt file'), findsOneWidget);
        expect(find.byKey(const ValueKey('lyrics-menu')), findsNothing);
        await tester.ensureVisible(automatic);
        await tester.tap(automatic);
      }
      final fixedSearchElements = <Finder>[];
      final search = find.widgetWithText(FilledButton, 'Search');
      final disclaimer = find.text(
        'Lyrics results are provided by LRCLIB. Availability and accuracy may vary.',
      );
      double dialogExtent() =>
          tester.getBottomLeft(search).dy -
          tester.getTopLeft(find.text('Search lyrics')).dy;
      double? initialExtent;
      double? loadingExtent;
      if (details) {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byTooltip('Close'), findsOneWidget);
        expect(find.widgetWithText(TextButton, 'Cancel'), findsNothing);
        final fields = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        );
        expect(
          tester.widget<TextField>(fields.first).controller!.text,
          a.title,
        );
        expect(
          tester.widget<TextField>(fields.last).controller!.text,
          a.artist,
        );
        for (final (label, field) in [
          ('Track name', fields.first),
          ('Artist name', fields.last),
        ]) {
          expect(
            tester.getRect(find.text(label)).right,
            lessThan(tester.getRect(field).left),
          );
          final clear = find.byTooltip('Clear $label');
          await tester.tap(clear);
          await tester.pump();
          expect(tester.widget<TextField>(field).controller!.text, isEmpty);
          expect(clear, findsNothing);
        }
        await tester.enterText(fields.last, a.artist);
        await tester.enterText(fields.first, 'Alternate title');
        addTearDown(tester.view.resetViewInsets);
        for (final field in [fields.first, fields.last]) {
          await tester.tap(field);
          await tester.pump();
          final editable = find.descendant(
            of: field,
            matching: find.byType(EditableText),
          );
          final focus = tester.widget<EditableText>(editable).focusNode;
          expect(focus.hasFocus, isTrue);
          expect(tester.testTextInput.isVisible, isTrue);

          tester.view.viewInsets = FakeViewPadding(
            bottom: 300 * tester.view.devicePixelRatio,
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(tester.widget<EditableText>(editable).focusNode, same(focus));
          expect(focus.hasFocus, isTrue);
          expect(tester.testTextInput.isVisible, isTrue);
          expect(find.text('Search lyrics').hitTestable(), findsOneWidget);
          expect(search.hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);

          tester.view.resetViewInsets();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(focus.hasFocus, isTrue);
        }
        initialExtent = dialogExtent();
        for (final widget in [
          find.text('Search lyrics'),
          fields.last,
          search,
          disclaimer,
        ]) {
          expect(widget.hitTestable(), findsOneWidget);
          fixedSearchElements.add(widget);
        }
        await tester.tap(search);
      }
      await tester.pump();
      if (details) loadingExtent = dialogExtent();
      if (!menuAction) {
        for (final button in [automatic, local]) {
          expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
        }
      }
      final lyrics = chooses ? 'Plain lyric' : '[00:00] Synced lyric';
      response.complete(
        http.Response(
          jsonEncode([
            if (version || again)
              {
                'trackName': 'Another recording',
                'artistName': a.artist,
                'syncedLyrics': '[00:00] Other',
              },
            if (!empty)
              {
                'trackName': details ? 'Alternate title' : a.title,
                'artistName': a.artist,
                'albumName': 'Online album',
                if (chooses) 'plainLyrics': lyrics else 'syncedLyrics': lyrics,
              },
            if (details)
              for (var i = 1; i <= 18; i++)
                {
                  'trackName': 'Alternate recording $i',
                  'artistName': a.artist,
                  'plainLyrics': 'Other lyric $i',
                },
          ]),
          200,
        ),
      );
      if (chooses) {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      } else {
        await tester.pumpAndSettle();
      }
      if (empty) {
        expect(
          _inFullPlayer(find.text('No lyrics found online.')),
          findsOneWidget,
        );
        expect(tester.widget<OutlinedButton>(automatic).onPressed, isNotNull);
        return;
      }
      if (version) {
        expect(
          find.text(
            'Lyrics results are provided by LRCLIB. Availability and accuracy may vary.',
          ),
          findsOneWidget,
        );
        expect(find.byTooltip('Close'), findsOneWidget);
        expect(find.widgetWithText(TextButton, 'Cancel'), findsNothing);
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(ListView),
          ),
          findsOneWidget,
        );
      }
      if (details) {
        final resultsExtent = dialogExtent();
        expect(resultsExtent, greaterThan(initialExtent!));
        expect(resultsExtent, greaterThan(loadingExtent!));
        final fixedBounds = fixedSearchElements.map(tester.getRect).toList();
        final dialog = find.byType(AlertDialog);
        final results = find
            .descendant(of: dialog, matching: find.byType(Scrollable))
            .last;
        final lastResult = find.byKey(
          const ValueKey('lyrics-search-result-18'),
        );
        await tester.scrollUntilVisible(lastResult, 220, scrollable: results);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(lastResult.hitTestable(), findsOneWidget);
        expect(find.byTooltip('Close').hitTestable(), findsOneWidget);
        for (final widget in fixedSearchElements) {
          expect(widget.hitTestable(), findsOneWidget);
        }
        expect(fixedSearchElements.map(tester.getRect), fixedBounds);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('lyrics-search-result-0')),
          -220,
          scrollable: results,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        await tester.tap(search);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('No lyrics found.'), findsOneWidget);
        expect(disclaimer.hitTestable(), findsOneWidget);
        expect(dialogExtent(), lessThan(resultsExtent));
        await tester.tap(search);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      }
      if (chooses) {
        final result = find.byKey(
          ValueKey(
            version ? 'lyrics-search-result-1' : 'lyrics-search-result-0',
          ),
        );
        await tester.ensureVisible(result);
        await tester.tap(result);
        await tester.pumpAndSettle();
      }
      expect(await app.library.lyricsText(a.id), lyrics);
      expect(
        app.library.byId(a.id)!.lyricsPath,
        endsWith(chooses ? '.txt' : '.lrc'),
      );
      expect(
        find.text(chooses ? 'Plain lyric' : 'Synced lyric'),
        findsOneWidget,
      );
      if (version) {
        final menu = find.byKey(const ValueKey('lyrics-menu'));
        await tester.ensureVisible(menu);
        await tester.tap(menu);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('lyrics-menu-adjust-timing')),
          findsNothing,
        );
      }
    });
  }

  testWidgets('adding synced lyrics persists the file and follows playback', (
    tester,
  ) async {
    final originalPicker = FilePickerPlatform.instance;
    final picker = _FakeCoverPicker(type: FileType.any, extensions: null);
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = originalPicker);
    const source =
        '[00:02] First lyric\n[00:10] Second lyric\n[00:20] Last lyric';
    final bytes = Uint8List.fromList(utf8.encode(source));
    picker.cover = _PickedCover(bytes, name: 'lyrics.csv');
    final app = await _pumpApp(tester, [a, b]);
    await tester.tap(find.text(a.title));
    await tester.pumpAndSettle();
    await _openPlayer(tester, a.title);
    final lyrics = find.byKey(const ValueKey('full-player-lyrics'));
    await tester.ensureVisible(lyrics);
    await tester.tap(lyrics);
    await tester.pumpAndSettle();
    final add = find.byKey(const ValueKey('lyrics-import'));
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(
      _inFullPlayer(find.text('Choose a .lrc or .txt lyrics file.')),
      findsOneWidget,
    );
    expect(await app.library.lyricsText(a.id), isNull);

    picker.cover = _PickedCover(bytes, name: 'lyrics.LRC');
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(await app.library.lyricsText(a.id), source);
    expect((await app.library.store.load()).first.lyricsPath, endsWith('.lrc'));

    final panel = find.byKey(const ValueKey('full-player-lyrics-panel'));
    final first = find.byKey(const ValueKey('lyrics-line-0'));
    await tester.ensureVisible(panel);
    await tester.pumpAndSettle();
    Finder line(int index) => find.byKey(ValueKey('lyrics-line-$index'));
    AnimatedScale scale(int index) => tester.widget<AnimatedScale>(
      find.descendant(of: line(index), matching: find.byType(AnimatedScale)),
    );
    TextStyle style(int index) => tester
        .widget<AnimatedDefaultTextStyle>(
          find.descendant(
            of: line(index),
            matching: find.byType(AnimatedDefaultTextStyle),
          ),
        )
        .style;
    final palette = tester.element(panel).palette;
    double contrast(int index) =>
        _contrastRatio(style(index).color!, palette.raised);
    final firstHeight = tester.getSize(first).height;
    expect(
      tester.widget<Text>(find.text('First lyric')).textAlign,
      TextAlign.center,
    );
    expect(scale(0).scale, 12 / 18);
    expect(contrast(0), greaterThan(contrast(2)));
    expect(style(2).color, Color.lerp(palette.raised, palette.text, .55));

    app.engine.positions.add(const Duration(seconds: 12));
    await tester.pumpAndSettle();
    expect(scale(1).scale, 1);
    expect(scale(0).scale, 12 / 18);
    expect(style(1).fontSize, 18);
    expect(style(1).fontWeight, FontWeight.w600);
    expect(style(1).color, palette.text);
    expect(tester.getSize(first).height, firstHeight);
    await tester.tap(first.hitTestable());
    await tester.pumpAndSettle();
    expect(app.engine.seekCalls.last, const Duration(seconds: 2));

    expect(find.byKey(const ValueKey('lyrics-menu')), findsOneWidget);
    expect(find.text('Remove lyrics'), findsNothing);

    await app.player.next();
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expect(find.byKey(const ValueKey('full-player-artwork')), findsOneWidget);
  });

  testWidgets(
    'distant wrapped lyrics follow playback across full player reopen',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 650);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final app = await _pumpApp(tester, [a, b]);
      final source = List.generate(96, (index) {
        final seconds = (index % 60).toString().padLeft(2, '0');
        final lyric = index < 32 || index >= 72
            ? 'Line $index with a long lyric that wraps across several rows '
                  'in the player so its height differs from the shorter lyrics.'
            : 'Line $index';
        final fraction = index == 0 ? '.5' : '';
        return '[0${index ~/ 60}:$seconds$fraction] $lyric';
      }).join('\n');
      await app.library.setLyrics(
        a.id,
        bytes: Uint8List.fromList(utf8.encode(source)),
        extension: 'lrc',
      );
      await tester.tap(find.text(a.title));
      await tester.pumpAndSettle();
      await _openPlayer(tester, a.title);
      final toggle = find.byKey(const ValueKey('full-player-lyrics'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      final panel = find.byKey(const ValueKey('full-player-lyrics-panel'));
      await tester.ensureVisible(panel);
      await tester.pumpAndSettle();

      double scrollOffset() => tester
          .widget<CustomScrollView>(
            find.descendant(of: panel, matching: find.byType(CustomScrollView)),
          )
          .controller!
          .offset;

      Finder line(int index) => find.byKey(ValueKey('lyrics-line-$index'));
      void expectCentered(int index) {
        expect(line(index).hitTestable(), findsOneWidget);
        expect(
          tester.getCenter(line(index)).dy,
          closeTo(tester.getCenter(panel).dy, 1),
        );
        final row = find.ancestor(
          of: line(index),
          matching: find.byType(Semantics),
        );
        expect(tester.widget<Semantics>(row.first).properties.selected, isTrue);
      }

      expect(line(90), findsNothing);
      await app.player.seek(const Duration(seconds: 90));
      await tester.pumpAndSettle();
      expectCentered(90);

      await app.player.seek(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expectCentered(4);

      await app.player.seek(const Duration(seconds: 88));
      await tester.pump();
      await app.player.seek(const Duration(seconds: 40));
      await tester.pumpAndSettle();
      expectCentered(40);

      await tester.drag(line(40), const Offset(0, -60));
      await tester.pumpAndSettle();
      final sync = find.byKey(const ValueKey('lyrics-sync-active'));
      expect(sync.hitTestable(), findsOneWidget);
      final offset = tester.getCenter(line(40)).dy;
      await app.player.seek(const Duration(seconds: 90));
      await tester.pumpAndSettle();
      expect(tester.getCenter(line(40)).dy, offset);
      final manualOffset = scrollOffset();
      final close = find.byTooltip('Close player');
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(panel, findsNothing);

      await app.player.seek(const Duration(seconds: 89));
      await _openPlayer(tester, a.title);
      expect(panel, findsOneWidget);
      expect(scrollOffset(), closeTo(manualOffset, .1));
      expect(sync.hitTestable(), findsOneWidget);
      await tester.tap(sync);
      await tester.pumpAndSettle();
      expectCentered(89);
      expect(sync, findsNothing);

      final header = find.byKey(const ValueKey('full-player-header'));
      await tester.fling(header, const Offset(0, 70), 1200);
      await tester.pumpAndSettle();
      expect(panel, findsNothing);

      await app.player.seek(const Duration(seconds: 22));
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('mini-player')),
          matching: find.text(a.title),
        ),
      );
      var sawCenteredLine = false;
      final visibleLines = find
          .byWidgetPredicate(
            (widget) =>
                widget is InkWell &&
                widget.key is ValueKey<String> &&
                (widget.key! as ValueKey<String>).value.startsWith(
                  'lyrics-line-',
                ),
          )
          .hitTestable();
      for (var frame = 0; frame < 40; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (visibleLines.evaluate().isEmpty) continue;
        expectCentered(22);
        sawCenteredLine = true;
        break;
      }
      expect(sawCenteredLine, isTrue);
      await tester.pumpAndSettle();

      await app.player.seek(Duration.zero);
      await tester.pumpAndSettle();
      final scrollView = tester.widget<CustomScrollView>(
        find.descendant(of: panel, matching: find.byType(CustomScrollView)),
      );
      expect(scrollView.controller!.offset, 0);

      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await tester.tap(close);
      await tester.pumpAndSettle();
      await _openPlayer(tester, a.title);
      final cover = find.byKey(const ValueKey('full-player-artwork'));
      expect(cover, findsOneWidget);
      expect(panel, findsNothing);

      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await tester.tap(close);
      await tester.pumpAndSettle();
      await app.player.next();
      await tester.pumpAndSettle();
      await _openPlayer(tester, b.title);
      expect(cover, findsOneWidget);
      expect(panel, findsNothing);
    },
  );

  testWidgets('manual lyrics scrolling pauses follow until sync is tapped', (
    tester,
  ) async {
    final app = await _pumpApp(tester, [a]);
    final source = [
      for (var i = 0; i < 22; i++)
        '[00:${(i + 1).toString().padLeft(2, '0')}] Line $i',
    ].join('\n');
    await app.library.setLyrics(
      a.id,
      bytes: Uint8List.fromList(utf8.encode(source)),
      extension: 'lrc',
    );
    await tester.tap(find.text(a.title));
    await tester.pumpAndSettle();
    await _openPlayer(tester, a.title);
    final lyrics = find.byKey(const ValueKey('full-player-lyrics'));
    await tester.ensureVisible(lyrics);
    await tester.tap(lyrics);
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('full-player-lyrics-panel'));
    await tester.ensureVisible(panel);
    await tester.pumpAndSettle();
    final list = find.descendant(
      of: panel,
      matching: find.byType(CustomScrollView),
    );
    final position = tester.widget<CustomScrollView>(list).controller!.position;
    final sync = find.byKey(const ValueKey('lyrics-sync-active'));
    expect(sync, findsNothing);
    expect(position.pixels, 0);
    await tester.drag(list, const Offset(0, -140));
    await tester.pumpAndSettle();
    expect(sync.hitTestable(), findsOneWidget);
    expect(find.byTooltip('Jump to current lyric'), findsOneWidget);
    expect(position.pixels, greaterThan(0));
    await tester.tap(sync);
    await tester.pumpAndSettle();
    expect(sync, findsNothing);
    expect(position.pixels, 0);

    app.engine.positions.add(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    expect(sync, findsNothing);
    expect(position.pixels, greaterThan(0));

    final cover = find.byKey(const ValueKey('full-player-artwork'));
    final lyricsElement = tester.element(panel);
    await tester.tap(lyrics);
    await tester.pump();
    expect(cover, findsOneWidget);
    expect(panel, findsNothing);
    app.engine.positions.add(const Duration(seconds: 10));
    await tester.pumpAndSettle();

    await tester.tap(lyrics);
    await tester.pump();
    expect(cover, findsNothing);
    expect(tester.element(panel), same(lyricsElement));
    final current = find.byKey(const ValueKey('lyrics-line-9'));
    expect(current.hitTestable(), findsOneWidget);
    expect(
      tester.getCenter(current).dy,
      closeTo(tester.getCenter(panel).dy, 1),
    );
    expect(sync, findsNothing);

    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        kind: PointerDeviceKind.mouse,
        position: tester.getCenter(list),
        scrollDelta: const Offset(0, -75),
      ),
    );
    await tester.pumpAndSettle();
    expect(sync, findsOneWidget);
    final manualOffset = position.pixels;
    app.engine.positions.add(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(position.pixels, manualOffset);
    final emphasis = find.descendant(
      of: find.byKey(const ValueKey('lyrics-line-5')),
      matching: find.byType(AnimatedScale),
    );
    expect(tester.widget<AnimatedScale>(emphasis).scale, 1);

    await tester.tap(lyrics);
    await tester.pump();
    expect(panel, findsNothing);
    expect(sync, findsNothing);
    app.engine.positions.add(const Duration(seconds: 12));
    await tester.pumpAndSettle();

    await tester.tap(lyrics);
    await tester.pump();
    expect(tester.element(panel), same(lyricsElement));
    expect(position.pixels, manualOffset);
    expect(sync.hitTestable(), findsOneWidget);
    final active = find.byKey(const ValueKey('lyrics-line-11'));
    await tester.tap(sync);
    await tester.pumpAndSettle();
    expect(sync, findsNothing);
    expect(position.pixels, greaterThan(manualOffset));
    expect(tester.getCenter(active).dy, closeTo(tester.getCenter(panel).dy, 1));
    final resumedOffset = position.pixels;
    app.engine.positions.add(const Duration(seconds: 14));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(resumedOffset));
    expect(sync, findsNothing);
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets(
      'compact synced lyrics respect text scale and reduced motion in $mode',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 470);
        final dispatcher = tester.platformDispatcher;
        dispatcher.textScaleFactorTestValue = 1.5;
        dispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(dispatcher.clearTextScaleFactorTestValue);
        addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
        final app = await _pumpApp(tester, [
          a,
        ], settingsStore: _MemorySettingsStore()..mode = mode);
        const text = 'A longer lyric with several words';
        final source =
            '[00:00]$text\n[00:10]Second\n[00:20]Third\n[00:30]Fourth';
        await app.library.setLyrics(
          a.id,
          bytes: Uint8List.fromList(utf8.encode(source)),
          extension: 'lrc',
        );
        await tester.tap(find.text(a.title));
        await tester.pumpAndSettle();
        await _openPlayer(tester, a.title);
        final toggle = find.byKey(const ValueKey('full-player-lyrics'));
        await tester.ensureVisible(toggle);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        final panel = find.byKey(const ValueKey('full-player-lyrics-panel'));
        await tester.ensureVisible(panel);
        await tester.pumpAndSettle();
        final label = find.text(text);
        final first = find.byKey(const ValueKey('lyrics-line-0'));
        expect(tester.widget<Text>(label).textAlign, TextAlign.center);
        expect(tester.getSize(label).height, greaterThan(18 * 1.5 * 1.35));
        expect(
          tester
              .widget<AnimatedScale>(
                find.descendant(
                  of: first,
                  matching: find.byType(AnimatedScale),
                ),
              )
              .duration,
          Duration.zero,
        );
        final fourth = find.byKey(const ValueKey('lyrics-line-3'));
        final list = tester.widget<CustomScrollView>(
          find.descendant(of: panel, matching: find.byType(CustomScrollView)),
        );
        final position = list.controller!.position;
        position.jumpTo(position.maxScrollExtent);
        await tester.pumpAndSettle();
        final faded = tester.widget<AnimatedDefaultTextStyle>(
          find.descendant(
            of: fourth,
            matching: find.byType(AnimatedDefaultTextStyle),
          ),
        );
        expect(faded.duration, Duration.zero);
        expect(
          faded.style.color,
          Color.lerp(
            tester.element(panel).palette.raised,
            tester.element(panel).palette.text,
            .46,
          ),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('lyrics timing previews, cancels, resets and saves offsets', (
    tester,
  ) async {
    final app = await _pumpApp(tester, [a]);
    const source = '[offset:500]\n[00:01] First lyric\n[00:03] Second lyric';
    await app.library.setLyrics(
      a.id,
      bytes: Uint8List.fromList(utf8.encode(source)),
      extension: 'lrc',
    );
    await tester.tap(find.text(a.title));
    await tester.pumpAndSettle();
    await app.player.seek(const Duration(milliseconds: 250));
    await _openPlayer(tester, a.title);
    final toggle = find.byKey(const ValueKey('full-player-lyrics'));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    final menu = find.byKey(const ValueKey('lyrics-menu'));
    final timing = find.byKey(const ValueKey('lyrics-menu-adjust-timing'));
    final firstLine = find.byKey(const ValueKey('lyrics-line-0'));
    double emphasis() => tester
        .widget<AnimatedScale>(
          find.descendant(of: firstLine, matching: find.byType(AnimatedScale)),
        )
        .scale;
    Future<void> openTiming() async {
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(timing);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
    }

    await openTiming();
    expect(find.text('Adjust timing: +0.5s'), findsOneWidget);
    expect(find.byKey(const ValueKey('lyrics-timing-preview')), findsNothing);
    final later = find.widgetWithText(OutlinedButton, 'Later');
    final earlier = find.widgetWithText(OutlinedButton, 'Earlier');
    expect(tester.getCenter(later).dx, lessThan(tester.getCenter(earlier).dx));
    expect(
      find.descendant(of: later, matching: find.byIcon(Icons.remove_rounded)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: earlier, matching: find.byIcon(Icons.add_rounded)),
      findsOneWidget,
    );
    expect(find.widgetWithText(TextButton, 'Cancel'), findsNothing);
    await tester.tap(earlier);
    await tester.pump();
    expect(find.text('Adjust timing: +1.0s'), findsOneWidget);
    expect(emphasis(), 1);
    expect(await app.library.lyricsText(a.id), source);
    final close = find.byTooltip('Close timing adjustment');
    expect(
      tester.getCenter(close).dx,
      greaterThan(tester.getCenter(find.text('Adjust timing: +1.0s')).dx),
    );
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(await app.library.lyricsText(a.id), source);
    expect(emphasis(), closeTo(12 / 18, .01));

    await openTiming();
    expect(find.text('Adjust timing: +0.5s'), findsOneWidget);
    expect(find.byKey(const ValueKey('lyrics-timing-preview')), findsNothing);
    final reset = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == 'Reset to default',
    );
    expect(
      tester.widget<IconButton>(reset).style,
      tester.element(reset).palette.searchActionStyle,
    );
    await tester.tap(reset);
    await tester.pump();
    expect(find.text('Adjust timing'), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pump();
    expect(find.text('Adjust timing: -0.5s'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(
      await app.library.lyricsText(a.id),
      '[offset:-500]\n[00:01] First lyric\n[00:03] Second lyric',
    );
    expect(app.library.byId(a.id)!.lyricsPath, endsWith('.lrc'));
    await app.player.seek(const Duration(milliseconds: 1250));
    await tester.pumpAndSettle();
    expect(emphasis(), closeTo(12 / 18, .01));
    await app.player.seek(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();
    expect(emphasis(), 1);
    await openTiming();
    expect(find.text('Adjust timing: -0.5s'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  });

  testWidgets('lyrics menu edits and confirms removal of a local attachment', (
    tester,
  ) async {
    final app = await _pumpApp(tester, [a]);
    const initial = '[00:00] Original lyric';
    await app.library.setLyrics(
      a.id,
      bytes: Uint8List.fromList(utf8.encode(initial)),
      extension: 'lrc',
    );
    await _selectTrackAction(tester, a.title, 'Edit');
    expect(find.byKey(const ValueKey('edit-remove-lyrics')), findsNothing);
    expect(find.text('Remove lyrics'), findsNothing);
    await tester.tap(find.byTooltip('Close editor'));
    await tester.pumpAndSettle();

    await tester.tap(find.text(a.title));
    await tester.pumpAndSettle();
    await _openPlayer(tester, a.title);
    final toggle = find.byKey(const ValueKey('full-player-lyrics'));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    final menu = find.byKey(const ValueKey('lyrics-menu'));
    Future<void> select(String key) async {
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
    }

    await select('lyrics-menu-edit');
    final editor = find.byKey(const ValueKey('lyrics-editor-text'));
    expect(find.byTooltip('Close'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Cancel'), findsNothing);
    await tester.enterText(editor, 'Unsaved draft');
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(await app.library.lyricsText(a.id), initial);
    await select('lyrics-menu-edit');
    expect(
      tester
          .widget<TextField>(
            find.descendant(of: editor, matching: find.byType(TextField)),
          )
          .minLines,
      10,
    );
    expect(find.widgetWithText(AlertDialog, 'Lyrics'), findsNothing);
    expect(tester.widget<TextFormField>(editor).initialValue, initial);
    await tester.enterText(editor, '  ');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pump();
    expect(find.text('Enter some lyrics.'), findsOneWidget);
    const edited = '[00:00] Edited lyric';
    await tester.enterText(editor, edited);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(await app.library.lyricsText(a.id), edited);
    final attachment = app.library.byId(a.id)!.lyricsPath!;
    expect(attachment, endsWith('.lrc'));
    expect(find.text('Edited lyric'), findsOneWidget);

    await select('lyrics-menu-remove');
    expect(find.text('Remove lyrics?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(await app.library.lyricsText(a.id), edited);

    await select('lyrics-menu-remove');
    final remove = find.widgetWithText(TextButton, 'Remove');
    expect(
      tester.widget<TextButton>(remove).style!.foregroundColor!.resolve({}),
      tester.element(remove).palette.error,
    );
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(app.library.byId(a.id)!.lyricsPath, isNull);
    expect(await app.library.store.readLyrics(attachment), isNull);
    expect(find.text('Lyrics not found'), findsOneWidget);
    expect(menu, findsNothing);
  });

  testWidgets('full-player equalizer reflects saved and updated settings', (
    tester,
  ) async {
    const channel = MethodChannel('xyz.luan/audioplayers');
    final messenger = tester.binding.defaultBinaryMessenger;
    var enabled = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setEqualizerEnabled') {
        enabled = call.arguments['enabled'] as bool;
      } else {
        expect(call.method, 'getEqualizer');
      }
      return {
        'enabled': enabled,
        'preset': null,
        'presets': <String>[],
        'minLevel': -1500,
        'maxLevel': 1500,
        'bands': <Object>[],
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final semantics = tester.ensureSemantics();
    try {
      await _pumpApp(tester, [a], audioEngine: _EqualizerAudioEngine());
      await tester.tap(find.text(a.title));
      await tester.pumpAndSettle();
      await _openPlayer(tester, a.title);

      final equalizer = find.byKey(const ValueKey('full-player-equalizer'));
      final button = find.descendant(
        of: equalizer,
        matching: find.byType(OutlinedButton),
      );
      void expectEqualizerState(bool active) {
        final tooltip = active ? 'Equalizer on' : 'Equalizer';
        final palette = tester.element(button).palette;
        expect(_playerActionWithTooltip(tooltip), findsOneWidget);
        expect(
          tester.widget<OutlinedButton>(button).style!.side!.resolve({})!.color,
          active ? palette.primary : palette.lineStrong,
        );
        expect(
          tester.getSemantics(button),
          isSemantics(
            label: tooltip,
            isButton: true,
            hasTapAction: true,
            hasToggledState: true,
            isToggled: active,
          ),
        );
      }

      expectEqualizerState(true);
      for (final value in [false, true]) {
        await tester.tap(equalizer);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Enable equalizer'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close equalizer'));
        await tester.pumpAndSettle();
        expectEqualizerState(value);
      }
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'full-player actions share the current track and open equalizer',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final app = await _pumpApp(tester, [a, b]);
      await tester.tap(find.text(a.title));
      await tester.pumpAndSettle();
      Track? shared;
      final navigator = Navigator.of(tester.element(find.byType(AppBottomNav)));
      unawaited(
        navigator.push<void>(
          MaterialPageRoute(
            builder: (_) =>
                FullPlayerPage(onShare: (_, track) async => shared = track),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final more = find.byKey(const ValueKey('full-player-more'));
      expect(find.byKey(const ValueKey('full-player-share')), findsNothing);
      final speed = find.byKey(const ValueKey('full-player-speed'));
      final equalizer = find.byKey(const ValueKey('full-player-equalizer'));
      final actions = [
        speed,
        equalizer,
        find.byKey(const ValueKey('full-player-lyrics')),
        _playerActionWithTooltip('Shuffle off'),
        _playerActionWithTooltip('Repeat off'),
        more,
      ];
      final positions = actions.map(tester.getCenter).toList();
      for (var i = 1; i < positions.length; i++) {
        expect(positions[i].dy, positions.first.dy);
        expect(positions[i].dx, greaterThan(positions[i - 1].dx));
      }
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      for (final (action, tooltip) in [
        (more, 'More options'),
        (equalizer, 'Equalizer'),
        (speed, 'Playback speed, 1x'),
      ]) {
        expect(
          find.descendant(of: action, matching: find.byType(Text)),
          findsNothing,
        );
        expect(
          find.descendant(
            of: action,
            matching: _playerActionWithTooltip(tooltip),
          ),
          findsOneWidget,
        );
        final button = find.descendant(
          of: action,
          matching: find.byType(OutlinedButton),
        );
        expect(
          tester.getSemantics(button),
          isSemantics(
            label: tooltip,
            isButton: true,
            hasTapAction: true,
            hasToggledState: action == equalizer,
          ),
        );
        expect(find.semantics.byLabel(tooltip), findsOne);
        await mouse.moveTo(tester.getCenter(action));
        await tester.pumpAndSettle();
        expect(find.text(tooltip), findsOneWidget);
      }
      await mouse.removePointer();
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(more).dy,
        greaterThan(tester.getBottomLeft(find.byTooltip('Pause')).dy),
      );
      await _openFullPlayerMore(tester);
      for (final (label, icon) in [
        ('Add to playlist', Icons.playlist_add_rounded),
        ('Edit', Icons.edit_outlined),
        ('A-B loop', Icons.loop_rounded),
        ('Share', Icons.share_rounded),
      ]) {
        _expectPopupIcon(tester, label, icon);
      }
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is PopupActionLabel &&
              widget.label.startsWith('Playback speed'),
        ),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('full-player-share')));
      await tester.pumpAndSettle();
      expect(shared, same(a));
      await app.player.next();
      await tester.pumpAndSettle();
      await _selectFullPlayerAction(tester, 'share');
      expect(shared, same(b));

      await tester.tap(equalizer);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'In-app equalizer bands are available on supported Android devices.',
        ),
        findsOneWidget,
      );
      expect(find.text('Open sound settings'), findsOneWidget);
      await tester.tap(find.byTooltip('Close equalizer'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close equalizer'), findsNothing);
      expect(app.player.isPlaying, isTrue);
    },
  );

  testWidgets(
    'full-player More options saves several playlists without removing existing memberships',
    (tester) async {
      final app = await _pumpApp(tester, [a, b]);
      await tester.tap(find.text(a.title));
      await tester.pumpAndSettle();
      await _openPlayer(tester, a.title);

      final save = find.widgetWithText(FilledButton, 'Save');
      final close = find.byTooltip('Close playlist picker');
      await _selectFullPlayerAction(tester, 'add-to-playlist');
      expect(find.text('No playlists yet.'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Cancel'), findsNothing);
      expect(save, findsNothing);
      await tester.tap(close);
      await tester.pumpAndSettle();

      final existing = await app.playlists.createPlaylist(
        name: 'Already added',
      );
      await app.playlists.addTracks(existing.id, [a.id]);
      final first = await app.playlists.createPlaylist(
        name: 'Road mix',
        coverBytes: fixtureCover,
        coverExtension: 'png',
      );
      final second = await app.playlists.createPlaylist(name: 'Quiet mix');
      final unchecked = await app.playlists.createPlaylist(name: 'Other');
      Finder checkbox(Playlist playlist) =>
          find.byKey(ValueKey('add-to-playlist-${playlist.id}'));
      CheckboxListTile tile(Playlist playlist) =>
          tester.widget<CheckboxListTile>(checkbox(playlist));

      await _selectFullPlayerAction(tester, 'add-to-playlist');
      expect(find.text('Favorites'), findsNothing);
      for (final playlist in [existing, first, second, unchecked]) {
        final row = checkbox(playlist);
        final cover = find.descendant(
          of: row,
          matching: find.byType(PlaylistCover),
        );
        expect(tester.getSize(cover), const Size.square(40));
        expect(
          tester.widget<PlaylistCover>(cover).playlist.coverPath,
          playlist.coverPath,
        );
        expect(tile(playlist).controlAffinity, ListTileControlAffinity.leading);
      }
      expect(first.coverPath, isNotNull);
      expect(second.coverPath, isNull);
      expect(tile(existing).value, isTrue);
      expect(tile(existing).onChanged, isNull);
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.tap(checkbox(first));
      await tester.pump();
      expect(tile(first).value, isTrue);
      expect(app.playlists.byId(first.id)!.trackIds, isEmpty);
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(app.playlists.byId(first.id)!.trackIds, isEmpty);

      await _selectFullPlayerAction(tester, 'add-to-playlist');
      expect(tile(first).value, isFalse);
      await tester.tap(checkbox(first));
      await tester.tap(checkbox(second));
      await tester.pump();
      expect(tile(first).value, isTrue);
      expect(tile(second).value, isTrue);
      expect(tile(unchecked).value, isFalse);
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      for (final playlist in [existing, first, second]) {
        expect(app.playlists.byId(playlist.id)!.trackIds, [a.id]);
      }
      expect(app.playlists.byId(unchecked.id)!.trackIds, isEmpty);
      expect(_inFullPlayer(find.text('Added to 2 playlists')), findsOneWidget);

      await _selectFullPlayerAction(tester, 'edit');
      expect(find.byType(EditTrackDetailsPage), findsOneWidget);
      await tester.tap(find.byTooltip('Close editor'));
      await tester.pumpAndSettle();
      expect(find.byType(FullPlayerPage), findsOneWidget);
      expect(app.player.isPlaying, isTrue);
    },
  );

  testWidgets(
    'playlist picker keeps successful additions when a save needs retry',
    (tester) async {
      final store = _RejectingPlaylistStore(tracks: [a]);
      final app = await _pumpApp(tester, [a], libraryStore: store);
      final saved = await app.playlists.createPlaylist(name: 'Ready');
      final blocked = await app.playlists.createPlaylist(name: 'Retry');
      store.blockedId = blocked.id;
      await tester.tap(find.text(a.title));
      await tester.pumpAndSettle();
      await _openPlayer(tester, a.title);
      await _selectFullPlayerAction(tester, 'add-to-playlist');

      Finder checkbox(Playlist playlist) =>
          find.byKey(ValueKey('add-to-playlist-${playlist.id}'));
      final save = find.widgetWithText(FilledButton, 'Save');
      await tester.tap(checkbox(saved));
      await tester.tap(checkbox(blocked));
      await tester.pump();
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(
        find.text('The track could not be added to all selected playlists.'),
        findsOneWidget,
      );
      expect(app.playlists.byId(saved.id)!.trackIds, [a.id]);
      expect(app.playlists.byId(blocked.id)!.trackIds, isEmpty);
      expect(
        tester.widget<CheckboxListTile>(checkbox(saved)).onChanged,
        isNull,
      );
      expect(tester.widget<CheckboxListTile>(checkbox(blocked)).value, isTrue);

      store.blockedId = null;
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(app.playlists.byId(saved.id)!.trackIds, [a.id]);
      expect(app.playlists.byId(blocked.id)!.trackIds, [a.id]);
      expect(_inFullPlayer(find.text('Added to 2 playlists')), findsOneWidget);
    },
  );

  testWidgets(
    'compact A-B loop sheet scrubs to both points and marks the seeker range',
    (tester) async {
      final semantics = tester.ensureSemantics();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 470);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final engine = _DelayedSeekEngine();
      final app = await _pumpApp(tester, [a, b], audioEngine: engine);
      await tester.tap(find.text(a.title));
      await tester.pumpAndSettle();
      await _openPlayer(tester, a.title);

      const start = Duration(seconds: 5);
      const end = Duration(seconds: 12);
      final sheet = find.byType(BottomSheet);
      final timeline = find.byKey(const ValueKey('full-player-progress'));
      final scrubber = find.byKey(const ValueKey('ab-loop-progress'));
      Finder marker(Finder bar) => find.descendant(
        of: bar,
        matching: find.byKey(const ValueKey('seek-bar-loop-range')),
      );
      await _selectFullPlayerAction(tester, 'ab-loop');
      expect(sheet, findsOneWidget);
      expect(scrubber.hitTestable(), findsOneWidget);
      expect(find.byTooltip('Close A-B loop'), findsOneWidget);
      expect(find.text('A: --:--'), findsOneWidget);
      expect(find.text('B: --:--'), findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.text('1:40')),
        findsOneWidget,
      );
      expect(find.text('Loop off'), findsOneWidget);
      expect(marker(timeline), findsNothing);
      final clear = find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == 'Clear loop',
      );
      final save = find.widgetWithText(FilledButton, 'Save');
      final setA = find.widgetWithText(OutlinedButton, 'Set A');
      final setB = find.widgetWithText(OutlinedButton, 'Set B');
      expect(
        tester.widget<IconButton>(clear).style,
        tester.element(clear).palette.searchActionStyle,
      );
      expect(tester.widget<IconButton>(clear).onPressed, isNull);
      expect(tester.widget<OutlinedButton>(setB).onPressed, isNull);

      final bounds = tester.getRect(scrubber);
      Offset pointAt(double fraction) =>
          Offset(bounds.left + bounds.width * fraction, bounds.center.dy);
      final drag = await tester.startGesture(pointAt(.2));
      await drag.moveTo(pointAt(.05));
      await tester.pump();
      expect(
        find.descendant(of: sheet, matching: find.text('0:05')),
        findsOneWidget,
      );
      expect(engine.seekCalls, isEmpty);
      await drag.up();
      await tester.pumpAndSettle();
      expect(engine.seekCalls, [start]);
      expect(app.player.position, start);
      await tester.tap(setA);
      await tester.pump();
      expect(find.text('A: 0:05'), findsOneWidget);
      expect(marker(timeline), findsNothing);
      await tester.tap(setB);
      await tester.pumpAndSettle();
      expect(find.text('Set B at least 0.5 seconds after A.'), findsOneWidget);

      await app.player.pause();
      final gate = engine.seekGate = Completer<void>();
      final updated = tester.getRect(scrubber);
      await tester.tapAt(
        Offset(updated.left + updated.width * .12, updated.center.dy),
      );
      await tester.pump();
      expect(engine.seekCalls, [start, end]);
      expect(tester.widget<OutlinedButton>(setB).onPressed, isNull);
      expect(app.player.position, start);
      gate.complete();
      await tester.pumpAndSettle();
      expect(app.player.position, end);
      await tester.tap(setB);
      await tester.pumpAndSettle();
      expect(find.text('B: 0:12'), findsOneWidget);
      expect(find.text('Loop on'), findsOneWidget);
      expect(app.player.abLoop, (start, end));
      expect(marker(scrubber), findsOneWidget);

      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(app.player.abLoop, (start, end));
      expect(marker(timeline), findsOneWidget);
      final markerSize = tester.getSize(marker(timeline));
      final left = markerSize.width * .05;
      final right = markerSize.width * .12;
      expect(
        tester.renderObject(marker(timeline)),
        paints
          ..line(p1: Offset(left, 10), p2: Offset(right, 10))
          ..line(p1: Offset(left, 10), p2: Offset(left, 21))
          ..line(p1: Offset(right, 10), p2: Offset(right, 21)),
      );
      expect(tester.getSemantics(timeline).hint, 'A-B loop from 0:05 to 0:12');
      await _selectFullPlayerAction(tester, 'ab-loop');
      await tester.tap(clear);
      await tester.pump();
      expect(app.player.abLoop, (null, null));
      expect(find.text('Loop off'), findsOneWidget);
      expect(tester.widget<IconButton>(clear).onPressed, isNull);
      await tester.tap(find.byTooltip('Close A-B loop'));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(marker(timeline), findsNothing);
      semantics.dispose();
    },
  );

  testWidgets('full-player skips wait for a seekable source and clamp taps', (
    tester,
  ) async {
    final engine = _DelayedSourceEngine();
    final app = await _pumpApp(tester, [a], audioEngine: engine);
    final navigator = Navigator.of(tester.element(find.byType(AppBottomNav)));
    unawaited(
      navigator.push<void>(
        MaterialPageRoute(builder: (_) => const FullPlayerPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nothing is playing'), findsOneWidget);

    final load = app.player.playTrack(
      a,
      sourceQueue: [a],
      queueTitle: 'Tracks',
    );
    await tester.pump();
    expect(app.player.isLoading, isTrue);
    await tester.pump();
    final back = _inFullPlayer(find.byTooltip('Back 10 seconds'));
    final forward = _inFullPlayer(find.byTooltip('Forward 10 seconds'));
    final progress = find.byKey(const ValueKey('full-player-progress'));
    IconButton button(String tooltip) => tester.widget<IconButton>(
      _inFullPlayer(
        find.byWidgetPredicate(
          (widget) => widget is IconButton && widget.tooltip == tooltip,
        ),
      ),
    );
    for (final tooltip in ['Back 10 seconds', 'Forward 10 seconds']) {
      expect(button(tooltip).onPressed, isNull);
    }
    expect(button('Previous track').onPressed, isNotNull);
    expect(button('Next track').onPressed, isNotNull);
    expect(tester.widget<SeekBar>(progress).onSeekEnd, isNull);

    engine.ready.complete();
    await load;
    await tester.pumpAndSettle();
    await tester.tap(forward);
    await tester.pumpAndSettle();
    expect(app.player.position, const Duration(seconds: 10));
    await tester.tap(back);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(app.player.position, Duration.zero);
    await app.player.seek(a.duration - const Duration(seconds: 5));
    await tester.tap(forward);
    await tester.pumpAndSettle();
    expect(app.player.position, a.duration);
    expect(app.player.isPlaying, isTrue);
  });

  testWidgets('full-player mode actions expose state and cycle repeat', (
    tester,
  ) async {
    final app = await _pumpApp(tester, [a, b]);
    await tester.tap(find.text(a.title));
    await tester.pumpAndSettle();
    await _openPlayer(tester, a.title);

    void expectMode(String label, {required bool active}) {
      final action = _playerActionWithTooltip(label);
      final button = find.descendant(
        of: action,
        matching: find.byType(OutlinedButton),
      );
      expect(
        tester.getSemantics(button),
        isSemantics(
          label: label,
          isButton: true,
          hasTapAction: true,
          hasToggledState: true,
          isToggled: active,
        ),
      );
      final style = tester.widget<OutlinedButton>(button).style!;
      final palette = tester.element(button).palette;
      expect(
        style.side!.resolve({})!.color,
        active ? palette.primary : palette.lineStrong,
      );
      expect(
        style.backgroundColor!.resolve({}),
        active ? palette.raisedAlt : Colors.transparent,
      );
    }

    expectMode('Shuffle off', active: false);
    expectMode('Repeat off', active: false);
    tester.semantics.performAction(
      find.semantics.byLabel('Shuffle off'),
      SemanticsAction.tap,
    );
    await tester.pumpAndSettle();
    expect(app.player.shuffle, isTrue);
    expectMode('Shuffle on', active: true);
    for (final (before, after) in [
      (RepeatMode.off, RepeatMode.all),
      (RepeatMode.all, RepeatMode.one),
      (RepeatMode.one, RepeatMode.off),
    ]) {
      await tester.tap(_playerActionWithTooltip('Repeat ${before.name}'));
      await tester.pumpAndSettle();
      expect(app.player.repeat, after);
      expectMode('Repeat ${after.name}', active: after != RepeatMode.off);
    }
  });

  testWidgets('speed slider previews presets and applies without pausing', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    final semantics = tester.ensureSemantics();
    try {
      final app = await _pumpApp(tester, [a, b]);
      await tester.tap(find.text(a.title));
      await tester.pumpAndSettle();
      await _openPlayer(tester, a.title);

      final speed = find.byKey(const ValueKey('full-player-speed'));
      final speedButton = find.descendant(
        of: speed,
        matching: find.byType(OutlinedButton),
      );
      Color? speedBorder() => tester
          .widget<OutlinedButton>(speedButton)
          .style
          ?.side
          ?.resolve({})
          ?.color;
      expect(speed.hitTestable(), findsOneWidget);
      expect(speedBorder(), tester.element(speed).palette.lineStrong);
      await tester.tap(speed);
      await tester.pumpAndSettle();
      expect(find.text('Playback speed'), findsOneWidget);
      final slider = find.byType(Slider);
      Slider sliderWidget() => tester.widget<Slider>(slider);
      expect(sliderWidget().min, 0.5);
      expect(sliderWidget().max, 2.0);
      expect(sliderWidget().divisions, 6);
      expect(sliderWidget().value, 1.0);
      expect(tester.getSize(slider).height, controlHeight);
      expect(tester.getSize(find.byType(BottomSheet)).height, lessThan(240));
      expect(
        find.semantics.byPredicate(
          (node) => node.label == 'Playback speed' && node.value == '1x',
        ),
        findsOne,
      );

      Offset pointAt(double fraction) {
        final bounds = tester.getRect(slider);
        return Offset(bounds.left + bounds.width * fraction, bounds.center.dy);
      }

      app.engine.rejectRate = true;
      await tester.tapAt(pointAt(.82));
      await tester.pumpAndSettle();
      expect(find.text('Playback speed could not be changed.'), findsOneWidget);
      expect(app.player.speed, 1.0);
      expect(sliderWidget().value, 1.0);
      expect(app.player.isPlaying, isTrue);

      app.engine.rejectRate = false;
      final drag = await tester.startGesture(pointAt(1 / 3));
      await drag.moveTo(pointAt(.82));
      await tester.pump();
      expect(sliderWidget().value, 1.75);
      expect(app.player.speed, 1.0);
      await drag.up();
      await tester.pumpAndSettle();
      expect(find.text('Playback speed'), findsOneWidget);
      expect(find.text('Playback speed could not be changed.'), findsNothing);
      expect(
        find.semantics.byPredicate(
          (node) => node.label == 'Playback speed' && node.value == '1.75x',
        ),
        findsOne,
      );
      expect(app.engine.rate, 1.75);
      expect(app.engine.sourceCalls, [a.filePath]);
      expect(app.player.isPlaying, isTrue);
      expect((await app.library.store.loadPlayer())?.speed, 1.75);

      await tester.tap(find.byTooltip('Close playback speed'));
      await tester.pumpAndSettle();
      expect(_playerActionWithTooltip('Playback speed, 1.75x'), findsOneWidget);
      expect(speedBorder(), tester.element(speed).palette.primary);
      await tester.tap(speed);
      await tester.pumpAndSettle();
      expect(sliderWidget().value, 1.75);
      tester.semantics.performAction(
        find.semantics.byPredicate(
          (node) => node.label == 'Playback speed' && node.value == '1.75x',
        ),
        SemanticsAction.increase,
      );
      await tester.pumpAndSettle();
      expect(sliderWidget().value, 2.0);
      expect((await app.library.store.loadPlayer())?.speed, 2.0);
      await app.player.setSpeed(1.0);
      await tester.tap(find.byTooltip('Close playback speed'));
      await tester.pumpAndSettle();
      expect(_playerActionWithTooltip('Playback speed, 1x'), findsOneWidget);
      expect(speedBorder(), tester.element(speed).palette.lineStrong);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'editing a playing track updates search, groups and both players',
    (tester) async {
      final app = await _pumpApp(tester, [
        a.copyWith(albumArtist: 'Various artists'),
        b,
        c,
      ]);
      await tester.tap(find.text(a.title));
      await tester.pumpAndSettle();
      const position = Duration(seconds: 23);
      await app.player.seek(position);
      await tester.pumpAndSettle();

      await _nav(tester, 'Library');
      await tester.tap(
        find.descendant(
          of: find.byType(LibraryPage),
          matching: find.text(a.artist),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Back to library'), findsOneWidget);
      await _selectTrackAction(tester, a.title, 'Edit');
      expect(find.text('Edit'), findsOneWidget);
      expect(_metadataField('Album artist'), findsNothing);
      for (final (label, value) in [
        ('Title', ' New Dawn '),
        ('Artist', ' Aria '),
        ('Album', ' Daybreak '),
        ('Genre', ' Folk '),
        ('Year', '2025'),
        ('Track number', '9'),
      ]) {
        await _enterMetadata(tester, label, value);
      }
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final updated = app.library.byId(a.id)!;
      expect(updated.albumArtist, 'Various artists');
      expect(updated.year, 2025);
      expect(updated.trackNumber, 9);
      expect(updated.favorite, isTrue);
      expect(find.byTooltip('Back to library'), findsNothing);
      expect(find.text('Aria'), findsNWidgets(2));
      await tester.tap(find.text('Albums'));
      await tester.pumpAndSettle();
      expect(find.text('Daybreak'), findsOneWidget);
      await tester.tap(find.text('Genres'));
      await tester.pumpAndSettle();
      expect(find.text('Folk'), findsOneWidget);

      await _nav(tester, 'Tracks');
      final row = find.byKey(ValueKey(a.id));
      expect(
        find.descendant(of: row, matching: find.text('New Dawn')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('Aria · Daybreak')),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), a.title);
      await tester.pumpAndSettle();
      expect(row, findsNothing);
      await tester.enterText(find.byType(TextField), 'New Dawn');
      await tester.pumpAndSettle();
      expect(row, findsOneWidget);
      final mini = find.byKey(const ValueKey('mini-player'));
      expect(
        find.descendant(of: mini, matching: find.text('Aria')),
        findsOneWidget,
      );
      await _openPlayer(tester, 'New Dawn');
      expect(_inFullPlayer(find.text('New Dawn')), findsOneWidget);
      expect(_inFullPlayer(find.text('Aria · Daybreak')), findsOneWidget);
      expect(app.player.current, same(updated));
      expect(app.player.position, position);
      expect(app.player.isPlaying, isTrue);
      expect(app.engine.sourceCalls, [a.filePath]);
      expect(app.engine.playCalls, 1);
      expect(app.engine.pauseCalls, 0);

      await tester.tap(find.text('View all'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(QueueRow, b.title), findsWidgets);
      await app.library.updateMetadata(
        b.id,
        title: 'Midnight Road',
        artist: b.artist,
        album: b.album,
        genre: b.genre,
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(QueueRow, b.title), findsNothing);
      expect(find.widgetWithText(QueueRow, 'Midnight Road'), findsWidgets);
      expect(app.player.queue.map((track) => track.id), [a.id, b.id, c.id]);
      expect(app.engine.sourceCalls, [a.filePath]);
    },
  );

  testWidgets(
    'invalid metadata shows inline errors and closing Edit discards the draft',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      final app = await _pumpApp(tester, [
        a.copyWith(year: 2024, trackNumber: 7),
      ]);
      await _selectTrackAction(tester, a.title, 'Edit');
      await tester.ensureVisible(_metadataField('Title'));
      expect(
        tester.widget<TextField>(_metadataField('Title')).controller!.text,
        a.title,
      );
      await _enterMetadata(tester, 'Title', 'Canceled edit');
      await _enterMetadata(tester, 'Year', '10000');
      await _enterMetadata(tester, 'Track number', '-2');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a year from 0 to 9999.'), findsOneWidget);
      expect(find.text('Enter a positive track number.'), findsOneWidget);
      expect(app.library.tracks.single.title, a.title);
      final clearNumber = find.byTooltip('Clear Track number');
      await tester.ensureVisible(clearNumber);
      await tester.tap(clearNumber);
      await tester.pumpAndSettle();
      expect(find.text('Enter a positive track number.'), findsNothing);
      expect(find.text('Enter a year from 0 to 9999.'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear Year'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a year from 0 to 9999.'), findsNothing);
      expect(find.text('Cancel'), findsNothing);
      await tester.tap(find.byTooltip('Close editor'));
      await tester.pumpAndSettle();
      expect(find.text(a.title), findsOneWidget);
      expect(app.library.tracks.single.year, 2024);
      expect(app.library.tracks.single.trackNumber, 7);
      await _selectTrackAction(tester, a.title, 'Edit');
      expect(
        tester.widget<TextField>(_metadataField('Title')).controller!.text,
        a.title,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the editor keeps the draft when saving fails', (tester) async {
    var attempts = 0;
    TrackDetailsEdit? saved;
    final firstWrite = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openEditTrackDetails(
                context,
                a.copyWith(artPath: 'art/original.png'),
                onSave: (edit) async {
                  if (++attempts == 1) await firstWrite.future;
                  saved = edit;
                },
              ),
              child: const Text('Open editor'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    await _enterMetadata(tester, 'Title', 'Retained draft');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    final saving = find.widgetWithText(FilledButton, 'Saving…');
    expect(tester.widget<FilledButton>(saving).onPressed, isNull);
    expect(tester.getRect(saving).top, lessThan(80));
    final remove = find.byKey(const ValueKey('remove-cover-button'));
    expect(tester.widget<IconButton>(remove).onPressed, isNull);
    expect(tester.widget<TextField>(_metadataField('Title')).enabled, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(EditTrackDetailsPage), findsOneWidget);
    firstWrite.completeError(StateError('Test save failure'));
    await tester.pumpAndSettle();
    expect(
      find.text('Track details could not be saved. Try again.'),
      findsOneWidget,
    );
    expect(
      tester.widget<TextField>(_metadataField('Title')).controller!.text,
      'Retained draft',
    );
    expect(saved, isNull);
    expect(tester.widget<IconButton>(remove).onPressed, isNotNull);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsNothing);
    expect(saved?.title, 'Retained draft');
  });

  testWidgets('Edit clears fields and dismisses the keyboard outside inputs', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    final track = a.copyWith(year: 2024);
    final app = await _pumpApp(tester, [track]);
    await tester.tap(find.text(a.title));
    await tester.pumpAndSettle();
    await _selectTrackAction(tester, a.title, 'Edit');
    expect(find.byType(AppBottomNav), findsNothing);
    expect(find.byKey(const ValueKey('mini-player')), findsNothing);

    for (final label in ['Title', 'Artist', 'Album', 'Genre', 'Year']) {
      expect(find.byTooltip('Clear $label'), findsOneWidget);
    }
    expect(find.byTooltip('Clear Track number'), findsNothing);
    final title = _metadataField('Title');
    await tester.showKeyboard(title);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Clear Title'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(title).controller!.text, isEmpty);
    expect(find.byTooltip('Clear Title'), findsNothing);
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.showKeyboard(title);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(4, 300));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);

    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    await tester.showKeyboard(title);
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Save');
    expect(save.hitTestable(), findsOneWidget);
    expect(tester.getRect(save).top, lessThan(80));
    await tester.ensureVisible(title);
    await tester.drag(title, const Offset(0, -80));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);

    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close editor'));
    await tester.pumpAndSettle();
    expect(find.byType(EditTrackDetailsPage), findsNothing);
    expect(find.byType(AppBottomNav), findsOneWidget);
    expect(find.byKey(const ValueKey('mini-player')), findsOneWidget);
    expect(app.library.tracks.single.title, a.title);
  });

  testWidgets('Edit labels respond to field state and theme', (tester) async {
    final store = _MemorySettingsStore()..mode = ThemeMode.light;
    await _pumpApp(tester, [a], settingsStore: store);
    final settings = tester.widget<TunliApp>(find.byType(TunliApp)).settings;
    await _selectTrackAction(tester, a.title, 'Edit');

    TextStyle labelStyle(String name) =>
        tester.widget<Text>(find.byKey(ValueKey('edit-label-$name'))).style!;
    EditableText input(String name) => tester.widget<EditableText>(
      find.descendant(
        of: _metadataField(name),
        matching: find.byType(EditableText),
      ),
    );

    expect(labelStyle('Title').fontSize, labelText.fontSize);
    expect(labelStyle('Title').color, AppPalette.light.muted);
    expect(labelStyle('Year').fontSize, labelText.fontSize);
    expect(labelStyle('Year').color, AppPalette.light.muted);
    expect(input('Title').textCapitalization, TextCapitalization.words);
    expect(input('Year').textCapitalization, TextCapitalization.none);

    await _enterMetadata(tester, 'Year', '2024');
    expect(labelStyle('Year').fontSize, labelText.fontSize);
    expect(labelStyle('Year').color, AppPalette.light.muted);
    await tester.ensureVisible(_metadataField('Title'));
    await tester.showKeyboard(_metadataField('Title'));
    await tester.pumpAndSettle();
    expect(labelStyle('Year').color, AppPalette.light.muted);
    expect(labelStyle('Title').color, AppPalette.light.muted);

    await settings.setThemeMode(ThemeMode.dark);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 40));
    expect(
      labelStyle('Title').color,
      isNot(anyOf(AppPalette.light.muted, AppPalette.dark.muted)),
    );
    await tester.pumpAndSettle();
    expect(labelStyle('Title').fontSize, labelText.fontSize);
    expect(labelStyle('Title').color, AppPalette.dark.muted);
    expect(labelStyle('Year').color, AppPalette.dark.muted);
  });

  for (final width in [320.0, 680.0, 1000.0]) {
    testWidgets('Edit centers cover and actions at $width px', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      final track = a.copyWith(artPath: 'art/original.png');
      final settings = _MemorySettingsStore()
        ..mode = width == 680 ? ThemeMode.light : ThemeMode.dark;
      await _pumpApp(tester, [track], settingsStore: settings);
      await _selectTrackAction(tester, track.title, 'Edit');

      final page = find.byType(EditTrackDetailsPage);
      expect(find.byType(Dialog), findsNothing);
      expect(tester.getSize(page), Size(width, 568));
      final form = find.descendant(of: page, matching: find.byType(Form));
      expect(
        tester.getSize(form).width,
        math.min(width, 720) - 2 * AppSpacing.edge,
      );
      final preview = tester.getRect(
        find.byKey(const ValueKey('cover-preview')),
      );
      final dividers = find.descendant(
        of: page,
        matching: find.byType(Divider),
      );
      expect(dividers, findsNothing);
      expect(preview.width, width == 320 ? 136 : 184);
      expect(preview.height, preview.width);
      expect(preview.center.dx, closeTo(tester.getCenter(form).dx, .5));
      final change = find.widgetWithText(OutlinedButton, 'Change cover');
      final remove = find.byKey(const ValueKey('remove-cover-button'));
      expect(find.byTooltip('Remove cover'), findsOneWidget);
      expect(find.text('Remove cover'), findsNothing);
      final changeBounds = tester.getRect(change);
      final removeBounds = tester.getRect(remove);
      expect(changeBounds.top - preview.bottom, moreOrLessEquals(AppSpacing.m));
      expect(changeBounds.width, lessThanOrEqualTo(176));
      expect(removeBounds.left - changeBounds.right, AppSpacing.s);
      expect(removeBounds.center.dy, closeTo(changeBounds.center.dy, .5));
      final actionRow = changeBounds.expandToInclude(removeBounds);
      expect(actionRow.width, lessThanOrEqualTo(232));
      expect(actionRow.center.dx, closeTo(preview.center.dx, .5));
      expect(removeBounds.width, greaterThanOrEqualTo(44));
      Finder coverButtonInk(Finder button) =>
          find.descendant(of: button, matching: find.byType(InkWell));
      final removeInkFinder = coverButtonInk(remove);
      final changeInkFinder = coverButtonInk(change);
      expect(
        tester.getSize(removeInkFinder).height,
        tester.getSize(changeInkFinder).height,
      );
      final removeInk = tester.widget<InkWell>(removeInkFinder);
      final changeInk = tester.widget<InkWell>(changeInkFinder);
      final removeBorder = removeInk.customBorder! as OutlinedBorder;
      expect(removeBorder, changeInk.customBorder);
      expect(removeBorder.side.style, BorderStyle.solid);
      for (final state in [
        WidgetState.hovered,
        WidgetState.focused,
        WidgetState.pressed,
      ]) {
        final changeOverlay = changeInk.overlayColor!.resolve({state});
        expect(changeOverlay, isNotNull);
        expect(removeInk.overlayColor!.resolve({state}), changeOverlay);
      }
      final removeIcon = find.descendant(
        of: remove,
        matching: find.byIcon(Icons.close_rounded),
      );
      final iconContext = tester.element(removeIcon);
      final iconLuminance = IconTheme.of(iconContext).color!.computeLuminance();
      final backgroundLuminance = Theme.of(iconContext).scaffoldBackgroundColor
          .computeLuminance();
      expect(
        (math.max(iconLuminance, backgroundLuminance) + .05) /
            (math.min(iconLuminance, backgroundLuminance) + .05),
        greaterThanOrEqualTo(3),
      );
      for (final action in [change, remove]) {
        expect(action.hitTestable(), findsOneWidget);
        expect(tester.getSize(action).height, greaterThanOrEqualTo(44));
      }

      final artist = tester.getRect(_metadataField('Artist'));
      final artistLabel = tester.getRect(
        find.byKey(const ValueKey('edit-label-Artist')),
      );
      final album = tester.getRect(_metadataField('Album'));
      expect(
        album.top - math.max(artist.bottom, artistLabel.bottom),
        moreOrLessEquals(12),
      );
      for (final label in ['Title', 'Artist', 'Album']) {
        final external = tester.getRect(
          find.byKey(ValueKey('edit-label-$label')),
        );
        final field = _metadataField(label);
        final input = tester.getRect(field);
        expect(input.left, artist.left);
        expect(external.right, lessThanOrEqualTo(input.left));
        expect(external.top, lessThan(input.bottom));
        expect(
          find.descendant(of: field, matching: find.text(label)),
          findsNothing,
        );
        final decoration = tester.widget<TextField>(field).decoration!;
        expect(decoration.labelText, isNull);
        expect(decoration.hintText, isNull);
      }

      final yearField = _metadataField('Year');
      final numberField = _metadataField('Track number');
      await tester.ensureVisible(numberField);
      await tester.pumpAndSettle();
      final year = tester.getRect(yearField);
      final number = tester.getRect(numberField);
      if (width == 320) {
        expect(number.left, year.left);
        expect(number.top - year.bottom, moreOrLessEquals(12));
      } else {
        expect(number.left - year.right, moreOrLessEquals(128));
        expect(number.top, year.top);
      }
      final save = find.widgetWithText(FilledButton, 'Save');
      expect(save.hitTestable(), findsOneWidget);
      final titleBounds = tester.getRect(find.text('Edit'));
      final saveBounds = tester.getRect(save);
      expect(saveBounds.center.dy, closeTo(titleBounds.center.dy, 8));
      expect(saveBounds.left, greaterThan(titleBounds.right));
      expect(saveBounds.top, lessThan(80));
      if (width == 320) {
        final semantics = tester.ensureSemantics();
        try {
          final title = _metadataField('Title');
          await tester.ensureVisible(title);
          await tester.showKeyboard(title);
          await tester.pumpAndSettle();
          final titleSemantics = find.semantics.byLabel('Title');
          expect(titleSemantics, findsOne);
          expect(
            titleSemantics
                .evaluate()
                .single
                .getSemanticsData()
                .flagsCollection
                .isTextField,
            isTrue,
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          final artistInput = find.descendant(
            of: _metadataField('Artist'),
            matching: find.byType(EditableText),
          );
          expect(
            tester.widget<EditableText>(artistInput).focusNode.hasFocus,
            isTrue,
          );
        } finally {
          semantics.dispose();
        }
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Edit centers the form when it fits and keeps Save above scrolling',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(680, 1100);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pumpApp(tester, [a.copyWith(artPath: 'art/original.png')]);
      await _selectTrackAction(tester, a.title, 'Edit');

      final form = find.byType(Form);
      final scroll = find.byType(SingleChildScrollView);
      final save = find.widgetWithText(FilledButton, 'Save');
      ScrollPosition position() => tester
          .state<ScrollableState>(
            find.ancestor(of: form, matching: find.byType(Scrollable)),
          )
          .position;
      final insetOffset = (AppSpacing.s - AppSpacing.l) / 2;
      expect(
        tester.getCenter(form).dy,
        closeTo(tester.getCenter(scroll).dy + insetOffset, .5),
      );
      expect(position().maxScrollExtent, 0);
      final saveTop = tester.getTopLeft(save).dy;

      tester.view.physicalSize = const Size(320, 430);
      await tester.pumpAndSettle();
      expect(position().maxScrollExtent, greaterThan(0));
      final lastField = _metadataField('Track number');
      await tester.ensureVisible(lastField);
      await tester.pumpAndSettle();
      expect(position().pixels, greaterThan(0));
      expect(lastField.hitTestable(), findsOneWidget);
      expect(save.hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(save).dy, saveTop);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Edit centers a single Change cover button without artwork', (
    tester,
  ) async {
    await _pumpApp(tester, [a]);
    await _selectTrackAction(tester, a.title, 'Edit');
    final form = find.descendant(
      of: find.byType(EditTrackDetailsPage),
      matching: find.byType(Form),
    );
    final change = find.widgetWithText(OutlinedButton, 'Change cover');
    expect(find.byTooltip('Remove cover'), findsNothing);
    expect(change.hitTestable(), findsOneWidget);
    expect(tester.getCenter(change).dx, closeTo(tester.getCenter(form).dx, .5));
    expect(tester.getSize(change).width, 176);
  });

  testWidgets('cover removal previews fallback and only persists on Save', (
    tester,
  ) async {
    final track = a.copyWith(artPath: 'art/original.png');
    final app = await _pumpApp(tester, [track]);
    await tester.tap(find.text(track.title));
    await tester.pumpAndSettle();
    final preview = find.byKey(const ValueKey('cover-preview'));
    final remove = find.byTooltip('Remove cover');
    Future<void> markForRemoval() async {
      await _selectTrackAction(tester, track.title, 'Edit');
      expect(tester.widget<Artwork>(preview).path, track.artPath);
      final center = tester.getCenter(preview).dx;
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(tester.widget<Artwork>(preview).path, isNull);
      expect(remove, findsNothing);
      final change = find.widgetWithText(OutlinedButton, 'Change cover');
      expect(tester.getCenter(preview).dx, center);
      expect(tester.getCenter(change).dx, center);
      expect(tester.getSize(change).width, 176);
    }

    await markForRemoval();
    await tester.tap(find.byTooltip('Close editor'));
    await tester.pumpAndSettle();
    expect(app.library.tracks.single.artPath, track.artPath);
    await markForRemoval();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect((await app.library.store.load()).single.artPath, isNull);
    expect(app.player.current?.artPath, isNull);
    expect(app.engine.sourceCalls, [track.filePath]);
    expect(app.player.isPlaying, isTrue);
  });

  testWidgets('a picked cover is validated and previewed before saving', (
    tester,
  ) async {
    final originalPicker = FilePickerPlatform.instance;
    final picker = _FakeCoverPicker();
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = originalPicker);
    final app = await _pumpApp(tester, [a]);
    await _selectTrackAction(tester, a.title, 'Edit');
    final change = find.widgetWithText(OutlinedButton, 'Change cover');
    final preview = find.byKey(const ValueKey('cover-preview'));
    final bounds = tester.getRect(preview);
    picker.cover = _PickedCover(fixtureCover, reportedLength: artworkLimit + 1);
    await tester.tap(change);
    await tester.pumpAndSettle();
    expect(find.text('Choose a cover up to 5 MB.'), findsOneWidget);
    picker.cover = _PickedCover(Uint8List(8));
    await tester.tap(change);
    await tester.pumpAndSettle();
    expect(find.text('Choose a valid JPG or PNG.'), findsOneWidget);

    picker.cover = _PickedCover(fixtureCover);
    await tester.runAsync(() async {
      final onPressed = tester.widget<OutlinedButton>(change).onPressed!;
      await (onPressed as Future<void> Function())();
    });
    await tester.pumpAndSettle();
    expect(tester.widget<Artwork>(preview).bytes, fixtureCover);
    expect(find.byTooltip('Remove cover').hitTestable(), findsOneWidget);
    expect(tester.getRect(preview), bounds);
    expect(app.library.tracks.single.artPath, isNull);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final saved = (await app.library.store.load()).single;
    expect(saved.artPath, endsWith('.png'));
    expect(
      await app.library.store.artworkBytes(saved.artPath!),
      fixtureCover.length,
    );
  });

  testWidgets(
    'batch playlist actions dedupe additions and remove only memberships',
    (tester) async {
      final app = await _pumpApp(tester, [a, b]);
      final target = await app.playlists.createPlaylist(name: 'Batch mix');
      final other = await app.playlists.createPlaylist(name: 'Other mix');
      await app.playlists.addTracks(target.id, [a.id]);
      await app.playlists.addTracks(other.id, [a.id, b.id]);

      await tester.longPress(find.byKey(ValueKey(a.id)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(b.id)));
      await tester.pumpAndSettle();
      final add = find.byKey(
        const ValueKey('tracks-selection-add-to-playlist'),
      );
      expect(
        find.descendant(
          of: add,
          matching: find.byIcon(Icons.playlist_add_rounded),
        ),
        findsOneWidget,
      );
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close playlist picker'));
      await tester.pumpAndSettle();
      final tracksBar = find.byKey(const ValueKey('tracks-selection-bar'));
      expect(tracksBar, findsOneWidget);
      expect(find.text('2 selected'), findsOneWidget);
      await tester.tap(add);
      await tester.pumpAndSettle();
      final partial = find.byKey(ValueKey('add-to-playlist-${target.id}'));
      final complete = find.byKey(ValueKey('add-to-playlist-${other.id}'));
      expect(tester.widget<CheckboxListTile>(partial).value, isFalse);
      expect(tester.widget<CheckboxListTile>(complete).value, isTrue);
      expect(tester.widget<CheckboxListTile>(complete).onChanged, isNull);
      await tester.tap(partial);
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(app.playlists.byId(target.id)!.trackIds, [a.id, b.id]);
      expect(find.text('Added 1 song to Batch mix'), findsOneWidget);
      expect(tracksBar, findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await _nav(tester, 'Playlists');
      await tester.tap(find.byKey(ValueKey('playlist-row-${target.id}')));
      await tester.pumpAndSettle();
      final first = find.widgetWithText(TrackTile, a.title);
      final second = find.widgetWithText(TrackTile, b.title);
      await tester.longPress(first);
      await tester.pumpAndSettle();
      final cancel = find.byKey(const ValueKey('playlist-selection-cancel'));
      expect(tester.widget<IconButton>(cancel).tooltip, 'Cancel selection');
      expect(
        find.descendant(of: cancel, matching: find.text('Cancel')),
        findsNothing,
      );
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      expect(first, findsOneWidget);
      expect(
        find.byKey(const ValueKey('playlist-selection-bar')),
        findsNothing,
      );
      await tester.longPress(first);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(first, findsOneWidget);
      expect(
        find.byKey(const ValueKey('playlist-selection-bar')),
        findsNothing,
      );
      await tester.longPress(first);
      await tester.pumpAndSettle();
      await tester.tap(second);
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
      final remove = find.byKey(const ValueKey('playlist-selection-remove'));
      final action = tester.widget<IconButton>(remove);
      expect(action.tooltip, 'Remove from playlist');
      final removePalette = tester.element(remove).palette;
      expect(action.style!.foregroundColor!.resolve({}), removePalette.error);
      expect(action.style!.side, removePalette.searchActionStyle.side);
      expect(action.style!.shape, removePalette.searchActionStyle.shape);
      expect(
        action.style!.backgroundColor,
        removePalette.searchActionStyle.backgroundColor,
      );
      expect(
        find.descendant(
          of: remove,
          matching: find.byIcon(Icons.remove_circle_outline_rounded),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: remove, matching: find.byType(Text)),
        findsNothing,
      );
      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(app.playlists.byId(target.id)!.trackIds, isEmpty);
      expect(
        find.byKey(const ValueKey('playlist-selection-bar')),
        findsNothing,
      );
      expect(app.playlists.byId(other.id)!.trackIds, [a.id, b.id]);
      expect(app.library.tracks.map((track) => track.id), [a.id, b.id]);
    },
  );

  testWidgets('Tracks toggles selection and Cancel restores tap-to-play', (
    tester,
  ) async {
    final app = await _pumpApp(tester, [a, b, c]);
    final first = find.byKey(ValueKey(a.id));
    final second = find.byKey(ValueKey(b.id));
    final bar = find.byKey(const ValueKey('tracks-selection-bar'));
    final semantics = tester.ensureSemantics();
    try {
      await tester.longPress(first);
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      expect(find.byTooltip('Options for ${a.title}'), findsNothing);
      expect(find.text('Play next'), findsNothing);
      final selected = tester.widget<Semantics>(
        find.descendant(
          of: first,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.selected == true,
          ),
        ),
      );
      expect(selected.properties.hint, 'Deselect ${a.title}');
      final cancel = find.byKey(const ValueKey('tracks-selection-cancel'));
      final add = find.byKey(
        const ValueKey('tracks-selection-add-to-playlist'),
      );
      final remove = find.byKey(const ValueKey('tracks-selection-remove'));
      final action = tester.widget<IconButton>(remove);
      expect(action.tooltip, 'Remove from library');
      final removePalette = tester.element(remove).palette;
      expect(action.style!.foregroundColor!.resolve({}), removePalette.error);
      expect(action.style!.side, removePalette.searchActionStyle.side);
      expect(action.style!.shape, removePalette.searchActionStyle.shape);
      expect(
        action.style!.backgroundColor,
        removePalette.searchActionStyle.backgroundColor,
      );
      expect(
        find.descendant(
          of: remove,
          matching: find.byIcon(Icons.delete_outline_rounded),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: remove, matching: find.byType(Text)),
        findsNothing,
      );
      expect(tester.widget<IconButton>(cancel).tooltip, 'Cancel selection');
      expect(
        find.descendant(of: cancel, matching: find.text('Cancel')),
        findsNothing,
      );
      expect(
        tester.getCenter(cancel).dx,
        lessThan(tester.getCenter(remove).dx),
      );
      expect(tester.getCenter(remove).dx, lessThan(tester.getCenter(add).dx));
      final chrome = tester.widget<Material>(bar);
      final palette = tester.element(bar).palette;
      expect(chrome.color, palette.raised);
      expect(chrome.clipBehavior, Clip.antiAlias);
      final shape = chrome.shape! as RoundedRectangleBorder;
      expect(shape.borderRadius, AppRadius.standard);
      expect(shape.side.color, palette.lineStrong);
      expect(tester.getSize(bar).height, 58);
      expect(tester.getSize(bar).width, lessThanOrEqualTo(720));

      await tester.tap(second);
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
      expect(app.player.current, isNull);
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      await tester.tap(second);
      await tester.pumpAndSettle();
      expect(bar, findsNothing);

      await tester.longPress(first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tracks-selection-cancel')));
      await tester.pumpAndSettle();
      expect(bar, findsNothing);
      expect(app.library.tracks, hasLength(3));
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(app.player.current?.id, a.id);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('dismissing song removal keeps the selection', (tester) async {
    final app = await _pumpApp(tester, [a, b]);
    await tester.longPress(find.byKey(ValueKey(a.id)));
    await tester.pumpAndSettle();
    final remove = find.byKey(const ValueKey('tracks-selection-remove'));
    Future<void> openConfirmation() async {
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(
        find.text('Remove “${a.title}” from your Tunli library?'),
        findsOneWidget,
      );
    }

    await openConfirmation();
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);

    await openConfirmation();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);

    await openConfirmation();
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('1 selected'), findsOneWidget);
    expect(app.library.tracks, [a, b]);

    await openConfirmation();
    await tester.tap(find.widgetWithText(TextButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(app.library.tracks, [b]);
  });

  testWidgets(
    'Tracks removes selected tracks and updates the queue and playlists',
    (tester) async {
      final app = await _pumpApp(tester, [a, b, c]);
      await app.playlists.createPlaylist(name: 'Bulk removal');
      final playlist = app.playlists.playlists.single;
      await app.playlists.addTracks(playlist.id, [a.id, b.id, c.id]);
      final first = find.byKey(ValueKey(a.id));
      await tester.tap(first);
      await tester.pumpAndSettle();
      await tester.longPress(first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(b.id)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tracks-selection-remove')));
      await tester.pumpAndSettle();
      expect(
        find.text('Remove 2 songs from your Tunli library?'),
        findsOneWidget,
      );
      expect(app.library.tracks.map((track) => track.id), [a.id, b.id, c.id]);
      await tester.tap(find.widgetWithText(TextButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byKey(const ValueKey('tracks-selection-bar')), findsNothing);
      expect(app.library.tracks.map((track) => track.id), [c.id]);
      expect(app.player.queue.map((track) => track.id), [c.id]);
      expect(app.player.current?.id, isNot(a.id));
      expect(app.playlists.playlists.single.trackIds, [c.id]);
    },
  );

  testWidgets(
    'Tracks clears selection on search, filter, tab change and back',
    (tester) async {
      await _pumpApp(tester, [a, b, c]);
      final first = find.byKey(ValueKey(a.id));
      final bar = find.byKey(const ValueKey('tracks-selection-bar'));
      Future<void> select() async {
        await tester.longPress(first);
        await tester.pumpAndSettle();
        expect(bar, findsOneWidget);
      }

      await select();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(bar, findsNothing);

      await select();
      await _nav(tester, 'Library');
      await _nav(tester, 'Tracks');
      expect(bar, findsNothing);

      await select();
      await tester.tap(find.byKey(const ValueKey('tracks-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'Rock'));
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();
      expect(bar, findsNothing);
      await tester.tap(find.byTooltip('Remove Rock filter'));
      await tester.pumpAndSettle();

      await select();
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('tracks-search')),
          matching: find.byType(EditableText),
        ),
        b.title,
      );
      await tester.pumpAndSettle();
      expect(bar, findsNothing);
      expect(first, findsNothing);
    },
  );

  testWidgets('track menu still plays, changes favorites and removes tracks', (
    tester,
  ) async {
    final app = await _pumpApp(tester, [a]);
    final options = find.byTooltip('Options for ${a.title}');
    await tester.tap(options);
    await tester.pumpAndSettle();
    for (final (label, icon) in [
      ('Play', Icons.play_arrow_rounded),
      ('Play next', Icons.queue_play_next_rounded),
      ('Add to queue', Icons.add_to_queue_rounded),
      ('Unfavorite', Icons.favorite_border_rounded),
      ('Edit', Icons.edit_outlined),
    ]) {
      _expectPopupIcon(tester, label, icon);
    }
    _expectPopupIcon(
      tester,
      'Remove from library',
      Icons.delete_outline_rounded,
      color: tester.element(find.text('Remove from library')).palette.error,
    );

    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();
    expect(app.player.current?.id, a.id);
    expect(app.player.isPlaying, isTrue);

    await _selectTrackAction(tester, a.title, 'Unfavorite');
    expect(app.library.byId(a.id)?.favorite, isFalse);

    await tester.tap(options);
    await tester.pumpAndSettle();
    _expectPopupIcon(tester, 'Favorite', Icons.favorite_rounded);
    await tester.tap(find.text('Remove from library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(app.library.tracks, isEmpty);
    expect(app.player.current, isNull);
  });

  testWidgets('empty launch has five destinations and import action', (
    tester,
  ) async {
    await _pumpApp(tester, []);
    expect(find.text('No tracks yet'), findsOneWidget);
    expect(find.byKey(const ValueKey('mini-player')), findsNothing);
    await tester.tap(find.text('Import music'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('import-content')), findsOneWidget);
    await _nav(tester, 'Library');
    expect(find.text('Your library is empty'), findsOneWidget);
    await _nav(tester, 'Settings');
    expect(find.text('Appearance'), findsOneWidget);
    await _nav(tester, 'Tracks');
    expect(find.text('No tracks yet'), findsOneWidget);
  });

  testWidgets('creates, edits, and deletes a playlist at narrow width', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await _pumpApp(tester, [a, b]);
    await _nav(tester, 'Playlists');
    expect(
      find.byKey(const ValueKey('playlist-row-favorites')),
      findsOneWidget,
    );
    expect(app.playlists.playlists, isEmpty);
    final create = find.byKey(const ValueKey('new-playlist'));
    expect(create.hitTestable(), findsOneWidget);
    await tester.tap(create);
    await tester.pumpAndSettle();

    final name = find.byKey(const ValueKey('playlist-name'));
    final save = find.byKey(const ValueKey('playlist-save'));
    expect(save.hitTestable(), findsOneWidget);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Enter a playlist name.'), findsOneWidget);
    await tester.ensureVisible(name);
    final clearName = find.byTooltip('Clear playlist name');
    expect(clearName, findsNothing);
    await tester.enterText(name, 'Draft name');
    await tester.pump();
    await tester.tap(clearName);
    await tester.pump();
    expect(tester.widget<TextFormField>(name).initialValue, isEmpty);
    expect(clearName, findsNothing);
    await tester.enterText(name, '  Night Drive  ');
    await tester.tap(save);
    await tester.pumpAndSettle();

    final item = app.playlists.playlists.single;
    expect(item.name, 'Night Drive');
    await tester.tap(find.byKey(ValueKey('playlist-row-${item.id}')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('playlist-add-songs')).hitTestable(),
      findsOneWidget,
    );
    expect(find.byTooltip('Delete playlist').hitTestable(), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('playlist-add-songs')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('add-songs-apply')).hitTestable(),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('add-song-${a.id}')).hitTestable(),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Close song picker'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit playlist'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(name);
    expect(clearName.hitTestable(), findsOneWidget);
    await tester.tap(clearName);
    await tester.pump();
    expect(tester.widget<TextFormField>(name).initialValue, isEmpty);
    await tester.enterText(name, '  Morning Drive  ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Morning Drive'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete playlist'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('playlist-row-favorites')),
      findsOneWidget,
    );
    expect(app.playlists.playlists, isEmpty);
    expect(app.library.tracks, [a, b]);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Favorites is pinned and follows library changes in its open detail',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await _pumpApp(tester, [a.copyWith(favorite: true), b]);
      await _nav(tester, 'Playlists');
      final row = find.byKey(const ValueKey('playlist-row-favorites'));
      final cover = find.byKey(const ValueKey('playlist-cover-favorites'));
      final heart = find.byKey(const ValueKey('favorites-heart'));
      expect(find.descendant(of: cover, matching: heart), findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.text('Favorites')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.textContaining('1 track')),
        findsOneWidget,
      );
      expect(row.hitTestable(), findsOneWidget);
      await tester.tap(row);
      await tester.pumpAndSettle();
      final hero = find.byKey(const ValueKey('playlist-detail-cover'));
      expect(find.descendant(of: hero, matching: heart), findsOneWidget);
      expect(find.text('Every song you favorite appears here.'), findsNothing);
      expect(find.widgetWithText(TrackTile, a.title), findsOneWidget);
      for (final key in [
        'playlist-edit',
        'playlist-delete',
        'playlist-add-songs',
      ]) {
        expect(find.byKey(ValueKey(key)), findsNothing);
      }
      expect(find.widgetWithText(FilledButton, 'Play'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('playlist-detail-search-toggle')),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Options for ${a.title}'));
      await tester.pumpAndSettle();
      expect(find.text('Remove from playlist'), findsNothing);
      expect(find.text('Remove from library'), findsNothing);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Unfavorite'), findsOneWidget);
      await tester.tap(find.text('Unfavorite'));
      await tester.pumpAndSettle();
      expect(find.text('No favorites yet'), findsOneWidget);
      expect(find.widgetWithText(TrackTile, a.title), findsNothing);
      final play = find.widgetWithText(FilledButton, 'Play');
      expect(tester.widget<FilledButton>(play).onPressed, isNull);
      await app.library.toggleFavorite(b.id);
      await app.library.flush();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TrackTile, b.title), findsOneWidget);
      await tester.tap(play);
      await tester.pumpAndSettle();
      expect(app.player.queueTitle, 'Playlist: Favorites');
      expect(app.player.queue.map((track) => track.id), [b.id]);
      expect(app.playlists.playlists, isEmpty);
      expect((await app.library.store.loadPlaylists()).playlists, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('playlist grid fits narrow screens and persists the layout', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final app = await _pumpApp(tester, [a]);
    await _nav(tester, 'Playlists');
    final toggle = find.byKey(const ValueKey('playlists-layout'));
    expect(toggle.hitTestable(), findsOneWidget);
    final item = await app.playlists.createPlaylist(
      name: 'A long playlist name that needs an ellipsis',
    );
    final other = await app.playlists.createPlaylist(name: 'Second');
    await app.library.toggleFavorite(a.id);
    await app.library.flush();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('playlists-sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<Object>, 'Name'));
    await tester.pumpAndSettle();
    final favoritesRow = find.byKey(const ValueKey('playlist-row-favorites'));
    final otherRow = find.byKey(ValueKey('playlist-row-${other.id}'));
    expect(
      tester.getTopLeft(favoritesRow).dy,
      lessThan(tester.getTopLeft(otherRow).dy),
    );
    expect(find.byKey(ValueKey('playlist-row-${item.id}')), findsOneWidget);
    final card = find.byKey(ValueKey('playlist-card-${item.id}'));
    final otherCard = find.byKey(ValueKey('playlist-card-${other.id}'));
    expect(card, findsNothing);

    Finder segment(String label) =>
        find.descendant(of: toggle, matching: find.byTooltip(label));
    final listControl = segment('List');
    final gridControl = segment('Grid');
    final layout = tester.widget<SegmentedButton<PlaylistLayout>>(toggle);
    final palette = tester.element(toggle).palette;
    final reference = palette.searchActionStyle;
    expect(layout.style?.side, reference.side);
    expect(layout.style?.shape, reference.shape);
    expect(
      layout.style?.backgroundColor?.resolve({}),
      reference.backgroundColor?.resolve({}),
    );
    expect(
      layout.style?.backgroundColor?.resolve({WidgetState.selected}),
      Color.alphaBlend(palette.playing, palette.background),
    );
    expect(layout.style?.visualDensity, VisualDensity.standard);
    expect(layout.style?.tapTargetSize, MaterialTapTargetSize.shrinkWrap);
    final create = find.byKey(const ValueKey('new-playlist'));
    expect(tester.getTopLeft(toggle).dx, AppSpacing.edge);
    expect(
      tester.getRect(create).left - tester.getRect(toggle).right,
      AppSpacing.s,
    );
    expect(tester.getCenter(toggle).dy, tester.getCenter(create).dy);
    for (final control in [listControl, gridControl]) {
      final face = find.descendant(of: create, matching: find.byType(Material));
      expect(tester.getRect(control).top, tester.getRect(face).top);
      expect(tester.getRect(control).bottom, tester.getRect(face).bottom);
      final icon = find.descendant(of: control, matching: find.byType(Icon));
      expect(tester.widget<Icon>(icon).size, 18);
    }
    await tester.tap(gridControl);
    await tester.pumpAndSettle();
    expect(app.playlists.layout, PlaylistLayout.grid);
    expect(
      (await app.library.store.loadPlaylists()).layout,
      PlaylistLayout.grid,
    );
    expect(find.byKey(ValueKey('playlist-row-${item.id}')), findsNothing);
    expect(card.hitTestable(at: const Alignment(0, -.5)), findsOneWidget);
    expect(otherCard.hitTestable(), findsOneWidget);
    final favoritesCard = find.byKey(const ValueKey('playlist-card-favorites'));
    expect(favoritesCard.hitTestable(), findsOneWidget);
    expect(
      find.descendant(
        of: favoritesCard,
        matching: find.byKey(const ValueKey('favorites-heart')),
      ),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(favoritesCard).dy,
      tester.getTopLeft(otherCard).dy,
    );
    expect(
      tester.getTopLeft(favoritesCard).dx,
      lessThan(tester.getTopLeft(otherCard).dx),
    );
    expect(
      tester.getTopLeft(card).dy,
      greaterThan(tester.getTopLeft(otherCard).dy),
    );
    expect(
      find.byKey(const ValueKey('new-playlist')).hitTestable(),
      findsOneWidget,
    );

    final grid = find.byKey(const PageStorageKey('playlists-grid'));
    int columns() =>
        (tester.widget<GridView>(grid).gridDelegate
                as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount;
    expect(columns(), 2);
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    expect(card.hitTestable(), findsOneWidget);
    for (final (width, count) in [(700.0, 3), (1000.0, 4)]) {
      tester.view.physicalSize = Size(width, 700);
      await tester.pumpAndSettle();
      expect(columns(), count);
    }
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('playlist-detail-cover')), findsOneWidget);
    await tester.tap(find.byTooltip('Back to playlists'));
    await tester.pumpAndSettle();
    expect(card, findsOneWidget);
    await tester.tap(listControl);
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(find.byKey(ValueKey('playlist-row-${item.id}')), findsOneWidget);
    expect(app.playlists.layout, PlaylistLayout.list);
    expect(tester.takeException(), isNull);
  });

  testWidgets('playlist list and grid restore their own scroll positions', (
    tester,
  ) async {
    final app = await _pumpApp(tester, [a]);
    for (var i = 0; i < 24; i++) {
      await app.playlists.createPlaylist(name: 'Playlist $i');
    }
    await _nav(tester, 'Playlists');
    final list = find.byKey(const PageStorageKey('playlists-list'));
    final grid = find.byKey(const PageStorageKey('playlists-grid'));
    double offset(Finder view) => tester
        .state<ScrollableState>(
          find.descendant(of: view, matching: find.byType(Scrollable)),
        )
        .position
        .pixels;

    await tester.drag(list, const Offset(0, -320));
    await tester.pumpAndSettle();
    final listOffset = offset(list);
    expect(listOffset, greaterThan(0));
    await tester.tap(find.byTooltip('Grid'));
    await tester.pumpAndSettle();
    expect(offset(grid), 0);
    await tester.drag(grid, const Offset(0, -500));
    await tester.pumpAndSettle();
    final gridOffset = offset(grid);
    expect(gridOffset, greaterThan(0));
    await tester.tap(find.byTooltip('List'));
    await tester.pumpAndSettle();
    expect(offset(list), listOffset);
    await tester.tap(find.byTooltip('Grid'));
    await tester.pumpAndSettle();
    expect(offset(grid), gridOffset);
  });

  testWidgets('Playlists search, filter and sort work in list and grid', (
    tester,
  ) async {
    final app = await _pumpApp(tester, [a]);
    final empty = await app.playlists.createPlaylist(name: 'Empty mix');
    final mix = await app.playlists.createPlaylist(name: 'Night Mix');
    await app.playlists.addTracks(mix.id, [a.id]);
    await _nav(tester, 'Playlists');
    final search = find.byKey(const ValueKey('playlists-search'));
    final input = find.descendant(
      of: search,
      matching: find.byType(EditableText),
    );
    final filter = find.byKey(const ValueKey('playlists-filter'));
    final sort = find.byKey(const ValueKey('playlists-sort'));
    expect(
      tester.getTopLeft(search).dy,
      greaterThan(
        tester.getBottomLeft(find.byKey(const ValueKey('new-playlist'))).dy,
      ),
    );
    expect(
      tester.getTopLeft(filter).dx,
      greaterThan(tester.getTopRight(search).dx),
    );
    expect(
      tester.getTopLeft(sort).dx,
      greaterThan(tester.getTopRight(filter).dx),
    );

    final favorite = find.byKey(const ValueKey('playlist-row-favorites'));
    final emptyRow = find.byKey(ValueKey('playlist-row-${empty.id}'));
    final mixRow = find.byKey(ValueKey('playlist-row-${mix.id}'));
    await tester.tap(sort);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<Object>, 'Name'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(favorite).dy,
      lessThan(tester.getTopLeft(mixRow).dy),
    );
    expect(
      tester.getTopLeft(mixRow).dy,
      lessThan(tester.getTopLeft(emptyRow).dy),
    );
    await tester.tap(sort);
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<Object>, 'Descending'),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(emptyRow).dy,
      lessThan(tester.getTopLeft(mixRow).dy),
    );

    await tester.enterText(input, ' nIgHt ');
    await tester.pumpAndSettle();
    expect(mixRow, findsOneWidget);
    expect(favorite, findsNothing);
    expect(emptyRow, findsNothing);
    await tester.tap(mixRow);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back to playlists'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(input).controller.text, ' nIgHt ');
    await tester.enterText(input, '');
    await tester.pumpAndSettle();

    await tester.tap(filter);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SwitchListTile, 'Non-empty only'));
    await tester.tap(find.text('Apply filters'));
    await tester.pumpAndSettle();
    expect(emptyRow, findsNothing);
    expect(
      tester
          .widget<Badge>(
            find.descendant(of: filter, matching: find.byType(Badge)),
          )
          .isLabelVisible,
      isTrue,
    );
    await tester.tap(find.byTooltip('Grid'));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('playlist-card-${mix.id}')), findsOneWidget);
    expect(find.byKey(ValueKey('playlist-card-${empty.id}')), findsNothing);

    await tester.enterText(input, 'Empty');
    await tester.pumpAndSettle();
    expect(find.text('No matching playlists'), findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('playlist-card-${empty.id}')), findsOneWidget);
  });

  testWidgets(
    'playlist detail plays filtered and sorted tracks and can add while searching',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await _pumpApp(tester, [a, b, c]);
      final mix = await app.playlists.createPlaylist(name: 'Road');
      await app.playlists.addTracks(mix.id, [a.id, b.id]);
      await _nav(tester, 'Playlists');
      await tester.tap(find.byKey(ValueKey('playlist-row-${mix.id}')));
      await tester.pumpAndSettle();

      final add = find.byKey(const ValueKey('playlist-add-songs'));
      final search = find.byKey(const ValueKey('playlist-detail-search'));
      final toggle = find.byKey(
        const ValueKey('playlist-detail-search-toggle'),
      );
      expect(search, findsNothing);
      expect(
        tester
            .widget<IconButton>(
              find.descendant(of: toggle, matching: find.byType(IconButton)),
            )
            .tooltip,
        'Search tracks',
      );
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<IconButton>(
              find.descendant(of: toggle, matching: find.byType(IconButton)),
            )
            .tooltip,
        'Hide search',
      );
      expect(
        find.descendant(of: toggle, matching: find.byIcon(Icons.close_rounded)),
        findsOneWidget,
      );
      final input = find.descendant(
        of: search,
        matching: find.byType(EditableText),
      );
      final filter = find.byKey(const ValueKey('playlist-detail-filter'));
      final sort = find.byKey(const ValueKey('playlist-detail-sort'));
      expect(
        tester.getTopLeft(search).dy,
        greaterThan(tester.getBottomLeft(add).dy),
      );
      await tester.enterText(input, 'nothing here');
      await tester.pumpAndSettle();
      expect(find.text('No matching tracks'), findsOneWidget);
      expect(find.text('This playlist is empty'), findsNothing);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Play'))
            .onPressed,
        isNull,
      );
      await tester.ensureVisible(find.text('Clear search'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear search'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(input);
      await tester.pumpAndSettle();
      await tester.enterText(input, 'mira');
      await tester.pumpAndSettle();
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(search, findsNothing);
      expect(find.byKey(ValueKey(a.id)), findsNothing);
      expect(
        tester
            .widget<IconButton>(
              find.descendant(of: toggle, matching: find.byType(IconButton)),
            )
            .tooltip,
        'Search tracks',
      );
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(input).controller.text, 'mira');
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      final newSong = find.byKey(ValueKey('add-song-${c.id}'));
      await tester.ensureVisible(newSong);
      await tester.pumpAndSettle();
      await tester.tap(newSong);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-songs-apply')));
      await tester.pumpAndSettle();
      expect(app.playlists.byId(mix.id)?.trackIds, [a.id, b.id, c.id]);
      final detailTracks = find
          .descendant(
            of: find.byKey(const ValueKey('playlist-detail-scroll')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(ValueKey(c.id)),
        80,
        scrollable: detailTracks,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(c.id)).hitTestable(), findsOneWidget);
      expect(find.byKey(ValueKey(a.id)), findsNothing);
      await tester.ensureVisible(filter);
      await tester.pumpAndSettle();
      await tester.tap(filter);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(440, 900);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(CheckboxListTile, 'Mira'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Mira'));
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();
      await tester.enterText(input, '');
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(a.id)), findsNothing);

      await tester.ensureVisible(sort);
      await tester.pumpAndSettle();
      await tester.tap(sort);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<Object>, 'Descending'),
      );
      await tester.pumpAndSettle();
      final play = find.widgetWithText(FilledButton, 'Play');
      await tester.ensureVisible(play);
      await tester.pumpAndSettle();
      await tester.tap(play);
      await tester.pumpAndSettle();
      expect(app.player.queueTitle, 'Playlist: Road');
      expect(app.player.queue, [c, b]);
      expect(app.playlists.byId(mix.id)?.trackIds, [a.id, b.id, c.id]);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (tab, group) in [
    ('Artists', 'Shared artist'),
    ('Albums', 'Shared album'),
    ('Genres', 'Shared genre'),
  ]) {
    testWidgets('$tab detail keeps query state when the search row is hidden', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final first = a.copyWith(
        title: 'Zulu song',
        artist: 'Shared artist',
        album: 'Shared album',
        genre: 'Shared genre',
        trackNumber: 1,
      );
      final second = b.copyWith(
        title: 'Alpha song',
        artist: 'Shared artist',
        album: 'Shared album',
        genre: 'Shared genre',
        trackNumber: 2,
      );
      final app = await _pumpApp(tester, [first, second]);
      await _nav(tester, 'Library');
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      await tester.tap(find.text(group));
      await tester.pumpAndSettle();

      final play = find.widgetWithText(FilledButton, 'Play');
      expect(play, findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Shuffle'), findsOneWidget);
      final toggle = find.byKey(const ValueKey('group-detail-search-toggle'));
      final search = find.byKey(const ValueKey('group-detail-search'));
      final filter = find.byKey(const ValueKey('group-detail-filter'));
      final sort = find.byKey(const ValueKey('group-detail-sort'));
      expect(search, findsNothing);
      expect(
        find.descendant(
          of: toggle,
          matching: find.byIcon(Icons.search_rounded),
        ),
        findsOneWidget,
      );
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(filter.hitTestable(), findsOneWidget);
      expect(sort.hitTestable(), findsOneWidget);
      expect(
        find.descendant(of: toggle, matching: find.byIcon(Icons.close_rounded)),
        findsOneWidget,
      );

      if (tab == 'Albums') {
        expect(
          tester.getTopLeft(find.byKey(ValueKey(first.id))).dy,
          lessThan(tester.getTopLeft(find.byKey(ValueKey(second.id))).dy),
        );
        await tester.tap(sort);
        await tester.pumpAndSettle();
        final number = find.widgetWithText(
          CheckedPopupMenuItem<Object>,
          'Track number',
        );
        expect(
          tester.widget<CheckedPopupMenuItem<Object>>(number).checked,
          isTrue,
        );
        final descending = find.widgetWithText(
          CheckedPopupMenuItem<Object>,
          'Descending',
        );
        await tester.ensureVisible(descending);
        await tester.pumpAndSettle();
        expect(descending.hitTestable(), findsOneWidget);
        await tester.tap(descending);
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(find.byKey(ValueKey(second.id))).dy,
          lessThan(tester.getTopLeft(find.byKey(ValueKey(first.id))).dy),
        );
      }
      await tester.enterText(
        find.descendant(of: search, matching: find.byType(EditableText)),
        'alpha',
      );
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(search, findsNothing);
      expect(find.byKey(ValueKey(first.id)), findsNothing);
      await tester.tap(play);
      await tester.pumpAndSettle();
      expect(app.player.queue, [second]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('adds songs through the picker and plays the playlist queue', (
    tester,
  ) async {
    final app = await _pumpApp(tester, [a, b]);
    await _nav(tester, 'Playlists');
    await tester.tap(find.byKey(const ValueKey('new-playlist')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('playlist-name')), 'Mix');
    await tester.tap(find.byKey(const ValueKey('playlist-save')));
    await tester.pumpAndSettle();
    final playlist = app.playlists.playlists.single;
    await tester.tap(find.byKey(ValueKey('playlist-row-${playlist.id}')));
    await tester.pumpAndSettle();

    final add = find.byKey(const ValueKey('playlist-add-songs'));
    final playAction = find.widgetWithText(FilledButton, 'Play');
    expect(tester.widget<IconButton>(add).tooltip, 'Add songs');
    expect(find.text('Add songs'), findsNothing);
    expect(
      tester.getTopLeft(playAction).dx,
      lessThan(tester.getTopLeft(add).dx),
    );
    expect(tester.getTopLeft(add).dy, tester.getTopLeft(playAction).dy);
    expect(tester.widget<FilledButton>(playAction).onPressed, isNull);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Shuffle'),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(add);
    await tester.pumpAndSettle();
    final sheet = find.byKey(const ValueKey('add-songs-sheet'));
    final apply = find.byKey(const ValueKey('add-songs-apply'));
    final search = find.descendant(of: sheet, matching: find.byType(TextField));
    final songA = find.byKey(ValueKey('add-song-${a.id}'));
    final songB = find.byKey(ValueKey('add-song-${b.id}'));
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);
    await tester.enterText(search, b.title.toUpperCase());
    await tester.pumpAndSettle();
    expect(songA, findsNothing);
    await tester.tap(songB);
    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    await tester.tap(songA);
    await tester.pumpAndSettle();
    expect(find.text('Add 2 tracks'), findsOneWidget);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(find.byType(TrackTile), findsNWidgets(2));
    expect(app.playlists.byId(playlist.id)?.trackIds, [a.id, b.id]);

    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();
    expect(app.player.queueTitle, 'Playlist: Mix');
    expect(app.player.current, a);
    expect(app.player.queue, [a, b]);
    await tester.tap(find.text('Shuffle'));
    await tester.pumpAndSettle();
    expect(app.player.shuffle, isTrue);
    expect(app.player.baseQueue, [a, b]);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(
      find.text('Every library track is already in this playlist.'),
      findsOneWidget,
    );
    expect(songA, findsNothing);
    expect(songB, findsNothing);
  });

  testWidgets(
    'removes a song from one playlist while keeping the other and the library',
    (tester) async {
      final app = await _pumpApp(tester, [a]);
      final first = await app.playlists.createPlaylist(name: 'One');
      final second = await app.playlists.createPlaylist(name: 'Two');
      await app.playlists.addTracks(first.id, [a.id]);
      await app.playlists.addTracks(second.id, [a.id]);
      await _nav(tester, 'Playlists');
      await tester.tap(find.byKey(ValueKey('playlist-row-${first.id}')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TrackTile, a.title), findsOneWidget);
      await tester.tap(find.byTooltip('Options for ${a.title}'));
      await tester.pumpAndSettle();
      _expectPopupIcon(
        tester,
        'Remove from playlist',
        Icons.remove_circle_outline_rounded,
      );
      await tester.tap(find.text('Remove from playlist'));
      await tester.pumpAndSettle();
      expect(find.text('This playlist is empty'), findsOneWidget);
      expect(app.playlists.byId(first.id)?.trackIds, isEmpty);
      expect(app.library.byId(a.id), a);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('playlist-row-${second.id}')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TrackTile, a.title), findsOneWidget);
      expect(app.playlists.byId(second.id)?.trackIds, [a.id]);
    },
  );

  for (final width in [320.0, 680.0]) {
    testWidgets('playlist and track editors share layout at width $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 900);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pumpApp(tester, [a.copyWith(artPath: 'art/song.png')]);
      await _selectTrackAction(tester, a.title, 'Edit');

      final change = find.widgetWithText(OutlinedButton, 'Change cover');
      final close = find.byTooltip('Close editor');
      Finder face(Finder control) =>
          find.descendant(of: control, matching: find.byType(Material)).first;
      final referenceCover = tester.getSize(
        find.byKey(const ValueKey('cover-preview')),
      );
      final referenceChange = tester.getSize(face(change));
      final trackRemove = find.byKey(const ValueKey('remove-cover-button'));
      final referenceRemove = tester.getSize(trackRemove);
      final referenceSave = tester.getSize(
        face(find.widgetWithText(FilledButton, 'Save')),
      );
      await tester.tap(close);
      await tester.pumpAndSettle();

      final date = DateTime(2026);
      final edit = Playlist(
        id: 'styled',
        name: 'Styled playlist',
        coverPath: 'art/playlist.png',
        createdAt: date,
        updatedAt: date,
      );
      for (final playlist in [null, edit]) {
        final context = tester.element(find.byType(AppBottomNav));
        unawaited(
          openPlaylistEditor(context, playlist: playlist, onSave: (_) async {}),
        );
        await tester.pumpAndSettle();

        final preview = find.byKey(const ValueKey('playlist-cover-preview'));
        final title = find.text(
          playlist == null ? 'New playlist' : 'Edit playlist',
        );
        final save = find.byKey(const ValueKey('playlist-save'));
        expect(tester.getSize(preview), referenceCover);
        expect(tester.getSize(face(save)), referenceSave);
        expect(
          tester.getCenter(close).dx,
          lessThan(tester.getCenter(title).dx),
        );
        expect(tester.getCenter(title).dx, lessThan(tester.getCenter(save).dx));
        expect(find.byType(Divider), findsNothing);
        if (playlist != null) {
          expect(tester.getSize(face(change)), referenceChange);
          final removeButton = find.byKey(
            const ValueKey('playlist-remove-cover'),
          );
          expect(tester.getSize(removeButton), referenceRemove);
          expect(
            tester
                .widget<IconButton>(removeButton)
                .style!
                .minimumSize!
                .resolve({})!
                .height,
            40,
          );
          expect(
            tester.getCenter(change).dy,
            tester.getCenter(removeButton).dy,
          );
          expect(
            tester.getRect(removeButton).left - tester.getRect(change).right,
            closeTo(AppSpacing.s, .01),
          );
        }

        final field = find.byKey(const ValueKey('playlist-name'));
        final box = tester.getRect(find.text('Name'));
        final input = tester.getRect(field);
        expect(box.width, width == 320 ? 88 : 104);
        expect(input.left - box.right, closeTo(AppSpacing.m, .01));
        expect(box.top - input.top, closeTo(AppSpacing.m, .01));
        expect(find.byType(TextFormField), findsOneWidget);
        await tester.tap(close);
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('picks and removes a playlist cover', (tester) async {
    final previousPicker = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _FakeCoverPicker()
      ..cover = _PickedCover(fixtureCover);
    addTearDown(() => FilePickerPlatform.instance = previousPicker);
    final app = await _pumpApp(tester, [a]);
    await _nav(tester, 'Playlists');
    await tester.tap(find.byKey(const ValueKey('new-playlist')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('playlist-name')),
      'Cover mix',
    );
    final change = find.widgetWithText(OutlinedButton, 'Change cover');
    await tester.runAsync(() async {
      final onPressed = tester.widget<OutlinedButton>(change).onPressed!;
      await (onPressed as Future<void> Function())();
    });
    await tester.pumpAndSettle();
    final preview = find.byKey(const ValueKey('playlist-cover-preview'));
    expect(tester.widget<Artwork>(preview).bytes, fixtureCover);
    final save = find.byKey(const ValueKey('playlist-save'));
    await tester.tap(save);
    await tester.pumpAndSettle();

    final item = app.playlists.playlists.single;
    expect(item.coverPath, endsWith('.png'));
    final row = find.byKey(ValueKey('playlist-row-${item.id}'));
    expect(
      tester
          .widget<Artwork>(
            find.descendant(of: row, matching: find.byType(Artwork)),
          )
          .path,
      item.coverPath,
    );
    await tester.tap(row);
    await tester.pumpAndSettle();
    final detail = find.byKey(const ValueKey('playlist-detail-cover'));
    expect(
      tester.widget<PlaylistCover>(detail).playlist.coverPath,
      item.coverPath,
    );
    await tester.tap(find.byTooltip('Edit playlist'));
    await tester.pumpAndSettle();
    expect(find.text('Remove cover'), findsNothing);
    await tester.tap(find.byTooltip('Remove cover'));
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(app.playlists.byId(item.id)?.coverPath, isNull);
    expect(tester.widget<PlaylistCover>(detail).playlist.coverPath, isNull);
    expect(await app.library.store.artworkBytes(item.coverPath!), 0);
  });

  testWidgets('Tracks search-row Sort and Filter share the same sort state', (
    tester,
  ) async {
    await _pumpApp(tester, [a, b, c]);
    final search = find.byKey(const ValueKey('tracks-search'));
    final filter = find.byKey(const ValueKey('tracks-filter'));
    final sort = find.byKey(const ValueKey('tracks-sort'));
    final shuffle = find.byKey(const ValueKey('tracks-shuffle'));
    expect(find.text('Play all'), findsNothing);
    final controls = [search, filter, sort, shuffle];
    for (var i = 1; i < controls.length; i++) {
      expect(
        tester.getTopLeft(controls[i]).dx,
        greaterThan(tester.getTopRight(controls[i - 1]).dx),
      );
      expect(tester.getSize(controls[i]), const Size.square(controlHeight));
    }
    expect(
      tester.widget<FadePopupMenuButton<Object>>(sort).style,
      tester.element(sort).palette.searchActionStyle,
    );
    expect(
      tester.widget<IconButton>(shuffle).style,
      tester.element(shuffle).palette.searchActionStyle,
    );

    Finder row(String id) => find.byKey(ValueKey(id));
    await tester.tap(sort);
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<Object>, 'Artist'),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(row(b.id)).dy,
      lessThan(tester.getTopLeft(row(a.id)).dy),
    );

    await tester.tap(sort);
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<Object>, 'Descending'),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(row(a.id)).dy,
      lessThan(tester.getTopLeft(row(b.id)).dy),
    );
    await tester.tap(sort);
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<Object>, 'Title'),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(row(c.id)).dy,
      lessThan(tester.getTopLeft(row(a.id)).dy),
    );

    await tester.tap(filter);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Title'))
          .selected,
      isTrue,
    );
    expect(find.text('Descending'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Album'));
    await tester.tap(find.text('Apply filters'));
    await tester.pumpAndSettle();
    await tester.tap(sort);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<CheckedPopupMenuItem<Object>>(
            find.widgetWithText(CheckedPopupMenuItem<Object>, 'Album'),
          )
          .checked,
      isTrue,
    );
    expect(
      tester
          .widget<CheckedPopupMenuItem<Object>>(
            find.widgetWithText(CheckedPopupMenuItem<Object>, 'Descending'),
          )
          .checked,
      isFalse,
    );
  });

  testWidgets('Tracks search-row Shuffle plays only matching tracks', (
    tester,
  ) async {
    final app = await _pumpApp(tester, [a, b, c]);
    final search = find.descendant(
      of: find.byKey(const ValueKey('tracks-search')),
      matching: find.byType(EditableText),
    );
    final shuffle = find.byKey(const ValueKey('tracks-shuffle'));
    await tester.enterText(search, 'Mira');
    await tester.pumpAndSettle();
    await tester.tap(shuffle);
    await tester.pumpAndSettle();
    expect(app.player.isPlaying, isTrue);
    expect(app.player.shuffle, isTrue);
    expect(
      app.player.queue.map((track) => track.id),
      unorderedEquals([b.id, c.id]),
    );
    await tester.enterText(search, 'Nothing matches this');
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(shuffle).onPressed, isNull);
  });

  testWidgets(
    'track search, filters, current indicator and filtered playback queue',
    (tester) async {
      final app = await _pumpApp(tester, [a, b, c]);
      await tester.enterText(find.byType(TextField), '  mira NORTH ');
      await tester.pumpAndSettle();
      expect(find.text(a.title), findsNothing);
      expect(find.text(b.title), findsOneWidget);
      await tester.tap(find.byTooltip('Filter tracks'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'Jazz'));
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'Jazz'), findsOneWidget);
      expect(find.text(c.title), findsNothing);
      await tester.tap(find.text(b.title));
      await tester.pumpAndSettle();
      expect(app.player.queue.map((track) => track.id), [b.id]);
      expect(
        find.descendant(
          of: find.byKey(ValueKey(b.id)),
          matching: find.byIcon(Icons.graphic_eq_rounded),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Pause'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(ValueKey(b.id)),
          matching: find.byIcon(Icons.pause_rounded),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Remove Jazz filter'));
      await tester.pumpAndSettle();
      expect(find.text(c.title), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Absent');
      await tester.pumpAndSettle();
      expect(find.text('Nothing matches “Absent”'), findsOneWidget);
      await tester.tap(find.byTooltip('Close search'));
      await tester.pumpAndSettle();
      expect(find.text(a.title), findsOneWidget);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isFalse,
      );
    },
  );

  testWidgets(
    'mini and full players share controls and the scrubber commits once',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await _pumpApp(tester, [a, b, c]);
      await tester.tap(find.text(a.title));
      await tester.pumpAndSettle();
      await app.player.seek(const Duration(seconds: 50));
      await tester.pumpAndSettle();
      final mini = find.byKey(const ValueKey('mini-player-ring'));
      expect(tester.widget<RingProgress>(mini).progress, .5);
      await _nav(tester, 'Import');
      expect(mini, findsOneWidget);
      await _openPlayer(tester, a.title);
      expect(find.text('Now playing'), findsNothing);
      expect(
        tester.getSemantics(_inFullPlayer(find.text(a.title))),
        isSemantics(label: a.title, isHeader: true),
      );
      final bar = find.byKey(const ValueKey('full-player-progress'));
      expect(tester.widget<SeekBar>(bar).progress, .5);
      expect(tester.getSemantics(bar).value, '50 percent');
      final before = app.engine.seekCalls.length;
      final rect = tester.getRect(bar);
      await tester.tapAt(Offset(rect.left + rect.width * .25, rect.center.dy));
      await tester.pumpAndSettle();
      expect(app.engine.seekCalls.length, before + 1);
      expect(app.engine.seekCalls.last.inSeconds, closeTo(25, 1));
      final drag = await tester.startGesture(
        Offset(rect.left + rect.width * .25, rect.center.dy),
      );
      await drag.moveTo(Offset(rect.left + rect.width * .75, rect.center.dy));
      await tester.pump();
      expect(app.engine.seekCalls.length, before + 1);
      await drag.up();
      await tester.pumpAndSettle();
      expect(app.engine.seekCalls.length, before + 2);
      expect(app.engine.seekCalls.last.inSeconds, closeTo(75, 1));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(app.engine.seekCalls.last.inSeconds, closeTo(85, 1));
      await tester.tapAt(
        Offset(rect.left + rect.width * .5, rect.bottom - 2),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(app.engine.seekCalls.last.inSeconds, closeTo(50, 1));

      await tester.tap(_playerActionWithTooltip('Repeat off'));
      await tester.pumpAndSettle();
      expect(app.player.repeat, RepeatMode.all);
      await tester.tap(_playerActionWithTooltip('Repeat all'));
      await tester.pumpAndSettle();
      expect(app.player.repeat, RepeatMode.one);
      await tester.tap(_playerActionWithTooltip('Shuffle off'));
      await tester.pumpAndSettle();
      expect(app.player.shuffle, isTrue);
      await tester.tap(_playerActionWithTooltip('Shuffle on'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(QueueRow, b.title));
      await tester.pumpAndSettle();
      expect(app.player.current?.id, b.id);
      await tester.tap(find.text('View all'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove Wide Sky from queue'));
      await tester.pumpAndSettle();
      expect(app.player.queue, [a, b]);
      await tester.tap(find.byTooltip('Close queue'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close player'));
      await tester.pumpAndSettle();
      expect(mini, findsOneWidget);
      semantics.dispose();
    },
  );

  testWidgets('queue rows can be reordered by dragging their handles', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await _pumpApp(tester, [a, b, c]);
    await app.player.playTrack(a, sourceQueue: [a, b, c], queueTitle: 'Tracks');
    await tester.pumpAndSettle();
    await _openPlayer(tester, a.title);
    expect(find.byIcon(Icons.drag_indicator), findsNothing);
    final viewAll = find.text('View all');
    await tester.ensureVisible(viewAll);
    await tester.tap(viewAll);
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.drag_indicator), findsNWidgets(3));
    await tester.tap(find.byTooltip('Reorder ${b.title}'));
    await tester.pumpAndSettle();
    expect(app.player.current, a);

    await _dragQueueRow(tester, 0, 1);
    expect(app.player.queue, [b, a, c]);
    expect(app.player.current, a);
    expect(app.player.currentIndex, 1);

    await _dragQueueRow(tester, 1, 0);
    expect(app.player.queue, [a, b, c]);
    expect(app.player.currentIndex, 0);
    expect(app.engine.sourceCalls, [a.filePath]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('full player paints a rounded progress track and focus tint', (
    tester,
  ) async {
    final app = await _pumpApp(tester, [a]);
    await tester.tap(find.text(a.title));
    await tester.pumpAndSettle();
    await app.player.seek(const Duration(milliseconds: 1));
    await _openPlayer(tester, a.title);

    final bar = find.byKey(const ValueKey('full-player-progress'));
    final paint = find.descendant(of: bar, matching: find.byType(CustomPaint));
    final palette = tester.element(bar).palette;
    final size = tester.getSize(paint);
    RRect roundedTrack(double width) => RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, width, size.height),
      Radius.circular(size.height / 2),
    );

    expect(
      tester.renderObject(paint),
      paints
        ..rrect(rrect: roundedTrack(size.width), color: palette.progressTrack)
        ..rrect(rrect: roundedTrack(size.height), color: palette.primary),
    );
    await tester.tap(bar);
    await tester.pumpAndSettle();
    expect(
      tester.renderObject(paint),
      paints
        ..rrect(
          rrect: roundedTrack(size.width),
          color: Color.lerp(palette.progressTrack, palette.text, .35),
        )
        ..rrect(rrect: roundedTrack(size.width / 2), color: palette.primary),
    );
  });

  testWidgets(
    'full-player queue divider spans the layout and rows stay capped',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await _pumpApp(tester, [a, b]);
      await tester.tap(find.text(a.title));
      await tester.pumpAndSettle();
      await _openPlayer(tester, a.title);

      final divider = _inFullPlayer(find.byType(Divider));
      final row = _inFullPlayer(find.byType(QueueRow));
      expect(divider, findsOneWidget);
      expect(row, findsOneWidget);
      for (final (viewport, left, width, rowWidth) in [
        (const Size(400, 900), 0.0, 400.0, 400.0),
        (const Size(650, 900), 0.0, 650.0, 420.0),
        (const Size(1280, 720), 652.0, 458.0, 420.0),
      ]) {
        tester.view.physicalSize = viewport;
        await tester.pumpAndSettle();
        final line = tester.getRect(divider);
        final content = tester.getRect(row);
        expect(line.left, left);
        expect(line.width, width);
        expect(content.width, rowWidth);
        expect(content.center.dx, line.center.dx);
      }
    },
  );

  testWidgets('mini player swipes change tracks and leave taps working', (
    tester,
  ) async {
    final app = await _pumpApp(tester, [a, b, c]);
    await tester.tap(find.text(a.title));
    await tester.pumpAndSettle();
    final mini = find.byKey(const ValueKey('mini-player'));
    Finder button(String label) =>
        find.descendant(of: mini, matching: find.byTooltip(label));

    await tester.fling(mini, const Offset(-120, 0), 1000);
    await tester.pumpAndSettle();
    expect(app.player.current, b);
    expect(find.byType(FullPlayerPage), findsNothing);

    await tester.flingFrom(
      tester.getCenter(button('Pause')),
      const Offset(120, 0),
      1000,
      deviceKind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(app.player.current, a);
    expect(app.player.isPlaying, isTrue);
    expect(app.engine.pauseCalls, 0);

    await tester.tap(button('Pause'));
    await tester.pumpAndSettle();
    expect(app.player.isPlaying, isFalse);
    await tester.tap(button('Play'));
    await tester.pumpAndSettle();
    expect(app.player.isPlaying, isTrue);
    await tester.tap(button('Next track'));
    await tester.pumpAndSettle();
    expect(app.player.current, b);
    await tester.tap(button('Previous track'));
    await tester.pumpAndSettle();
    expect(app.player.current, a);

    await _nav(tester, 'Library');
    await _openPlayer(tester, a.title);
    expect(find.byType(FullPlayerPage), findsOneWidget);
  });

  testWidgets(
    'mini player uses distance, direction, and speed to commit a swipe',
    (tester) async {
      final app = await _pumpApp(tester, [a, b, c]);
      await tester.tap(find.text(a.title));
      await tester.pumpAndSettle();
      final mini = find.byKey(const ValueKey('mini-player'));
      Finder title(Track track) =>
          find.descendant(of: mini, matching: find.text(track.title));
      final position = tester.getTopLeft(title(a));
      final bounds = tester.getRect(mini);
      expect(tester.widget<Material>(mini).clipBehavior, Clip.antiAlias);

      final shortDrag = await tester.startGesture(bounds.center);
      await shortDrag.moveBy(
        const Offset(-29, 0),
        timeStamp: const Duration(milliseconds: 250),
      );
      await tester.pump();
      final displaced = tester.getTopLeft(title(a)).dx;
      expect(displaced, lessThan(position.dx));
      await shortDrag.up(timeStamp: const Duration(milliseconds: 500));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(
        tester.getTopLeft(title(a)).dx,
        inExclusiveRange(displaced, position.dx),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(title(a)), position);
      expect(app.player.current, a);

      await tester.drag(mini, const Offset(-65, -130));
      await tester.pumpAndSettle();
      expect(app.player.current, a);
      expect(tester.getTopLeft(title(a)), position);

      final flick = await tester.startGesture(bounds.center);
      for (var step = 1; step <= 4; step++) {
        await flick.moveBy(
          const Offset(-8, 0),
          timeStamp: Duration(milliseconds: step * 8),
        );
      }
      await flick.up(timeStamp: const Duration(milliseconds: 36));
      await tester.pumpAndSettle();
      expect(app.player.current, b);

      await app.player.seek(const Duration(seconds: 9));
      final slowSwipe = await tester.startGesture(bounds.center);
      await slowSwipe.moveBy(
        const Offset(42, 0),
        timeStamp: const Duration(milliseconds: 400),
      );
      await slowSwipe.up(timeStamp: const Duration(milliseconds: 650));
      await tester.pumpAndSettle();
      expect(app.player.current, b);
      expect(app.player.position, Duration.zero);
    },
  );

  testWidgets(
    'mini player bounds the slide across track changes and cancellation',
    (tester) async {
      final app = await _pumpApp(tester, [a, b, c]);
      await tester.tap(find.text(a.title));
      await tester.pumpAndSettle();
      final mini = find.byKey(const ValueKey('mini-player'));
      double titleLeft(Track track) => tester
          .getTopLeft(
            find.descendant(of: mini, matching: find.text(track.title)),
          )
          .dx;
      final bounds = tester.getRect(mini);
      final restingLeft = titleLeft(a);
      final drag = await tester.startGesture(bounds.center);
      await drag.moveBy(const Offset(-180, 0));
      await tester.pump();
      final draggedLeft = titleLeft(a);
      expect(restingLeft - draggedLeft, inInclusiveRange(0, 56));
      expect(tester.getRect(mini), bounds);

      app.engine.complete();
      await tester.pumpAndSettle();
      expect(app.player.current, b);
      expect(titleLeft(b), draggedLeft);
      await drag.cancel();
      await tester.pumpAndSettle();
      expect(app.player.current, b);
      expect(titleLeft(b), restingLeft);
      expect(tester.getRect(mini), bounds);
    },
  );

  testWidgets(
    'mini player offers track actions and resets instantly with reduced motion',
    (tester) async {
      final dispatcher = tester.platformDispatcher;
      dispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      final app = await _pumpApp(tester, [a, b, c]);
      await tester.tap(find.text(a.title));
      await tester.pumpAndSettle();
      final mini = find.byKey(const ValueKey('mini-player'));
      final group = find.semantics.byLabel('Mini player');
      expect(
        find.semantics.byPredicate(
          (node) => node.getSemanticsData().hint == 'Open full player',
        ),
        findsOne,
      );
      tester.semantics.customAction(
        group,
        const CustomSemanticsAction(label: 'Next track'),
      );
      await tester.pumpAndSettle();
      expect(app.player.current, b);
      tester.semantics.customAction(
        group,
        const CustomSemanticsAction(label: 'Previous track'),
      );
      await tester.pumpAndSettle();
      expect(app.player.current, a);

      double titleLeft(Track track) => tester
          .getTopLeft(
            find.descendant(of: mini, matching: find.text(track.title)),
          )
          .dx;
      final restingLeft = titleLeft(a);
      final point = tester.getCenter(mini);
      final drag = await tester.startGesture(
        point,
        kind: PointerDeviceKind.trackpad,
      );
      await drag.panZoomUpdate(point, pan: const Offset(-88, 0));
      await tester.pump();
      expect(titleLeft(a), lessThan(restingLeft));
      await drag.panZoomEnd();
      await tester.pump();
      await tester.pump();
      expect(app.player.current, b);
      expect(titleLeft(b), restingLeft);
    },
  );

  testWidgets(
    'library keeps each search and opens details without hiding player',
    (tester) async {
      final app = await _pumpApp(tester, [a, b, c]);
      await _nav(tester, 'Library');
      await tester.enterText(find.byType(TextField), 'mira');
      await tester.pumpAndSettle();
      expect(find.text('Rina'), findsNothing);
      await tester.tap(find.text('Albums'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'north');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Artists'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'mira',
      );
      await tester.tap(find.text('Mira'));
      await tester.pumpAndSettle();
      expect(find.text('ARTIST'), findsOneWidget);
      await tester.tap(find.text(b.title));
      await tester.pumpAndSettle();
      expect(app.player.queue.map((track) => track.id), [b.id, c.id]);
      expect(find.byKey(const ValueKey('mini-player')), findsOneWidget);
      expect(find.byType(AppBottomNav), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('ARTIST'), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'mira',
      );
      await tester.tap(find.text('Albums'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'north',
      );
      await tester.tap(find.byTooltip('Filter library by genre'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'Jazz'));
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('North'));
      await tester.pumpAndSettle();
      expect(find.text(c.title), findsNothing);
      await tester.tap(find.byKey(ValueKey(b.id)));
      await tester.pumpAndSettle();
      expect(app.player.queue.map((track) => track.id), [b.id]);
    },
  );

  testWidgets('library artwork appears on albums and track rows', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final track = a.copyWith(artPath: 'art/original.png');
    await _pumpApp(tester, [track]);
    await _nav(tester, 'Library');
    final artwork = find.descendant(
      of: find.byType(LibraryPage),
      matching: find.byType(Artwork),
    );

    void expectArtwork(List<double> sizes) {
      final covers = tester.widgetList<Artwork>(artwork);
      expect(covers.map((cover) => cover.size), unorderedEquals(sizes));
      expect(covers.map((cover) => cover.path), everyElement(track.artPath));
    }

    for (final (tab, name, hasGroupArtwork) in [
      ('Artists', track.artist, false),
      ('Genres', track.genre, false),
      ('Albums', track.album, true),
    ]) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expectArtwork([if (hasGroupArtwork) 40]);

      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      expectArtwork([if (hasGroupArtwork) 64, 44]);
      await tester.tap(find.byTooltip('Back to library'));
      await tester.pumpAndSettle();
    }

    tester.view.physicalSize = const Size(520, 600);
    await tester.pumpAndSettle();
    expect(find.byKey(const PageStorageKey('library-album-grid')), findsOne);
    expect(tester.widget<Artwork>(artwork).path, track.artPath);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Settings shows library storage and confirms clearing it', (
    tester,
  ) async {
    final app = await _pumpApp(tester, [a, b]);
    await _nav(tester, 'Import');
    expect(find.widgetWithText(TextButton, 'Remove all'), findsNothing);
    await _nav(tester, 'Settings');

    final card = find.byKey(const ValueKey('settings-storage'));
    final remove = find.descendant(
      of: card,
      matching: find.widgetWithText(TextButton, 'Remove all'),
    );
    expect(find.text('Storage'), findsOneWidget);
    expect(find.textContaining('2 tracks · 2.0 KB'), findsOneWidget);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(find.text('Remove all music?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(app.library.tracks, [a, b]);

    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, 'Remove all'),
      ),
    );
    await tester.pumpAndSettle();
    expect(app.library.tracks, isEmpty);
    expect(find.text('0 tracks · 0 B'), findsOneWidget);
    expect(tester.widget<TextButton>(remove).onPressed, isNull);
  });

  testWidgets('Settings cannot clear the library while Import is saving', (
    tester,
  ) async {
    late _FakeImport importer;
    final app = await _pumpApp(
      tester,
      [a],
      fakeImport: true,
      onImporter: (value) => importer = value,
    );
    importer.read.complete();
    final gate = importer.importGate = Completer<bool>();
    await _nav(tester, 'Import');
    await tester.tap(find.text('Choose files'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import 1 track'));
    await tester.pump();
    await _nav(tester, 'Settings');

    final remove = find.widgetWithText(TextButton, 'Remove all');
    expect(tester.widget<TextButton>(remove).onPressed, isNull);
    gate.complete(true);
    await tester.pumpAndSettle();
    expect(tester.widget<TextButton>(remove).onPressed, isNotNull);
    expect(app.library.tracks, hasLength(2));
  });

  testWidgets('tracks with the same album have distinct missing covers', (
    tester,
  ) async {
    final first = a.copyWith(album: 'YouTube');
    final second = b.copyWith(album: 'YouTube');
    await _pumpApp(tester, [first, second]);

    Finder coverFor(Track track) => find.descendant(
      of: find.byKey(ValueKey(track.id)),
      matching: find.byType(Artwork),
    );
    Gradient? gradientFor(Finder artwork) {
      final fallback = find.descendant(
        of: artwork,
        matching: find.byType(DecoratedBox),
      );
      return (tester.widget<DecoratedBox>(fallback).decoration as BoxDecoration)
          .gradient;
    }

    final firstGradient = gradientFor(coverFor(first));
    final secondGradient = gradientFor(coverFor(second));
    expect(firstGradient, isA<LinearGradient>());
    expect(secondGradient, isA<LinearGradient>());
    expect(firstGradient, isNot(secondGradient));

    await tester.tap(find.text(first.title));
    await tester.pumpAndSettle();
    await _openPlayer(tester, first.title);
    expect(
      gradientFor(find.byKey(const ValueKey('full-player-artwork'))),
      firstGradient,
    );
  });

  testWidgets(
    'launch folder scan skips known fingerprints and enforces the cap',
    (tester) async {
      final config = _MemorySettingsStore()..importFolders = ['/source'];
      await _pumpApp(
        tester,
        [],
        fakeImport: true,
        settingsStore: config,
        onImporter: (importer) {
          importer.read.complete();
          importer.scanFolders = _FakeFolders([
            'song0.wav',
            for (var i = 0; i <= folderImportLimit; i++) 'song$i.wav',
          ]);
        },
      );
      await _nav(tester, 'Import');
      expect(find.textContaining('Scan limit reached.'), findsOneWidget);
      expect(
        find.textContaining('500 queued, 0 imported, 1 skipped'),
        findsOneWidget,
      );
    },
  );

  testWidgets('auto-import skips files already in the library', (tester) async {
    final config = _MemorySettingsStore()
      ..importFolders = ['/source']
      ..autoImportScanned = true;
    final app = await _pumpApp(
      tester,
      [],
      fakeImport: true,
      settingsStore: config,
      onImporter: (importer) {
        importer.read.complete();
        importer.scanFolders = _FakeFolders(['song.wav', 'song.wav']);
      },
    );
    expect(app.library.tracks.single.sourceFingerprint, 'song.wav:100');
    await _nav(tester, 'Import');
    expect(
      find.textContaining('0 queued, 1 imported, 1 skipped'),
      findsOneWidget,
    );
  });

  testWidgets(
    'Auto import queues device tracks even with automatic importing enabled',
    (tester) async {
      final app = await _pumpApp(
        tester,
        [],
        fakeImport: true,
        settingsStore: _MemorySettingsStore()..autoImportScanned = true,
        onImporter: (importer) {
          importer.read.complete();
          importer.scanFolders = _FakeDeviceScan(['Device.wav', 'Device.wav']);
        },
      );
      await _nav(tester, 'Import');
      expect(find.text('Scan folders'), findsOneWidget);
      await tester.tap(find.text('Auto import'));
      await tester.pumpAndSettle();
      expect(app.library.tracks, isEmpty);
      expect(find.text('Import 1 track'), findsOneWidget);
      expect(
        find.textContaining('1 queued, 0 imported, 1 skipped'),
        findsOneWidget,
      );
    },
  );

  testWidgets('Auto import explains audio access after permission denial', (
    tester,
  ) async {
    await _pumpApp(
      tester,
      [],
      fakeImport: true,
      onImporter: (importer) {
        importer.scanFolders = _FakeDeviceScan([], deny: true);
      },
    );
    await _nav(tester, 'Import');
    await tester.tap(find.text('Auto import'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Allow audio access in Android Settings'),
      findsOneWidget,
    );
    expect(find.text('Choose folder'), findsOneWidget);
  });

  testWidgets('Import shows a blank YouTube URL field', (tester) async {
    final app = await _pumpApp(tester, []);
    await _nav(tester, 'Import');

    final heading = find.text('Download From YT URL');
    final field = find.byKey(const ValueKey('yt-url-field'));
    expect(heading, findsOneWidget);
    expect(field.hitTestable(), findsOneWidget);
    final semantics = tester.ensureSemantics();
    try {
      await tester.pump();
      expect(find.semantics.byLabel(RegExp(r'^YouTube URL\b')), findsOne);
    } finally {
      semantics.dispose();
    }
    expect(
      tester.getTopLeft(field).dy,
      greaterThan(tester.getBottomLeft(heading).dy),
    );

    final input = tester.widget<TextField>(field);
    expect(input.controller!.text, isEmpty);
    expect(input.keyboardType, TextInputType.url);
    expect(input.textInputAction, TextInputAction.done);
    expect(input.decoration!.hintText, 'Paste a YouTube URL');

    const url = 'https://www.youtube.com/watch?v=test';
    await tester.enterText(field, url);
    await tester.pump();
    expect(input.controller!.text, url);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(heading);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);

    expect(input.controller!.text, url);
    expect(app.library.tracks, isEmpty);
    expect(find.text('Pending Files'), findsNothing);
  });

  testWidgets(
    'YouTube download keeps progress across tabs and stages a track',
    (tester) async {
      late _FakeImport importer;
      final app = await _pumpApp(
        tester,
        [],
        fakeImport: true,
        onImporter: (value) => importer = value,
      );
      final cover = await tester.runAsync(
        () => generateYouTubeGradientCover('fresh', thumbnail: fixtureCover),
      );
      expect(cover, isNotNull);
      importer.downloadCover = cover;
      final conversion = importer.conversionGate = Completer<void>();
      final preparation = importer.preparationGate = Completer<void>();
      final download = importer.downloadGate = Completer<void>();
      await _nav(tester, 'Import');

      final field = find.byKey(const ValueKey('yt-url-field'));
      final button = find.byKey(const ValueKey('yt-download-button'));
      final progress = find.byKey(const ValueKey('yt-download-progress'));
      expect(
        tester.getRect(button).left,
        greaterThan(tester.getRect(field).right),
      );
      final input = tester.element(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      final fill = InputDecorator.containerOf(input)!;
      final face = tester.getRect(
        find.descendant(of: button, matching: find.byType(Material)),
      );
      expect(fill.localToGlobal(Offset.zero).dy, face.top);
      expect(fill.size.height, face.height);
      await tester.enterText(field, 'https://youtu.be/fresh');
      await tester.tap(button);
      await tester.pump();
      expect(importer.downloadCalls, 1);
      expect(find.text('Converting link...'), findsOneWidget);
      expect(tester.widget<LinearProgressIndicator>(progress).value, isNull);
      expect(tester.widget<IconButton>(button).onPressed, isNull);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Choose files'),
            )
            .onPressed,
        isNull,
      );

      await tester.tap(_navDestination('Tracks'));
      await tester.pump();
      conversion.complete();
      await tester.pump();
      await _nav(tester, 'Import');
      expect(tester.widget<LinearProgressIndicator>(progress).value, 0.25);
      expect(find.text('Preparing download 25%'), findsOneWidget);
      preparation.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<LinearProgressIndicator>(progress).value, 0.5);
      expect(find.text('Downloading 50%'), findsOneWidget);
      download.complete();
      await tester.pumpAndSettle();
      expect(progress, findsNothing);
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      final pending = find.ancestor(
        of: find.text('Fresh - Download.mp3'),
        matching: find.byType(Card),
      );
      final artwork = find.descendant(
        of: pending,
        matching: find.byType(Artwork),
      );
      expect(tester.widget<Artwork>(artwork).bytes, cover);
      expect(app.library.tracks, isEmpty);

      await tester.enterText(field, 'https://youtu.be/fresh');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        find.text('This video is already in the pending list.'),
        findsOneWidget,
      );
      expect(find.text('Fresh - Download.mp3'), findsOneWidget);
      expect(importer.downloadCalls, 2);

      await tester.tap(find.widgetWithText(FilledButton, 'Import 1 track'));
      await tester.pumpAndSettle();
      expect(app.library.tracks.single.title, 'Fresh');
    },
  );

  testWidgets(
    'YouTube download shows validation and service errors on a narrow screen',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      const captureKey = ValueKey('youtube-controls-capture');
      late _FakeImport importer;
      await _pumpApp(
        tester,
        [],
        fakeImport: true,
        repaintBoundaryKey: captureKey,
        onImporter: (value) => importer = value,
      );
      await _nav(tester, 'Import');
      final field = find.byKey(const ValueKey('yt-url-field'));
      final button = find.byKey(const ValueKey('yt-download-button'));
      final error = find.byKey(const ValueKey('yt-download-error'));
      await tester.ensureVisible(button);
      expect(
        tester.getRect(button).left,
        greaterThan(tester.getRect(field).right),
      );
      final input = tester.element(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      final fill = InputDecorator.containerOf(input)!;
      final face = tester.getRect(
        find.descendant(of: button, matching: find.byType(Material)),
      );
      expect(fill.localToGlobal(Offset.zero).dy, face.top);
      expect(fill.size.height, face.height);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(captureKey),
      );
      final fieldX = tester.getCenter(field).dx.floor();
      final buttonX = face.left.ceil() + 5;
      final top = face.top.round();
      final bottom = face.bottom.round();
      final spans = await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final bytes = (await image.toByteData())!;
          int pixel(int x, int y) => bytes.getUint32((y * image.width + x) * 4);
          (int, int) paintedSpan(int x) {
            final backdrop = pixel(x, top - 2);
            final rows = [
              for (var y = top - 2; y <= bottom + 2; y++)
                if (pixel(x, y) != backdrop) y,
            ];
            return (rows.first, rows.last);
          }

          return (paintedSpan(fieldX), paintedSpan(buttonX));
        } finally {
          image.dispose();
        }
      });
      expect(spans, ((top, bottom - 1), (top, bottom - 1)));
      expect(tester.getCenter(button).dy, tester.getCenter(field).dy);
      expect(tester.widget<IconButton>(button).tooltip, 'Download audio');
      expect(
        find.text('Paste a YouTube link to download audio.'),
        findsNothing,
      );
      expect(tester.takeException(), isNull);

      await tester.enterText(field, 'https://example.com/video');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(error).data,
        startsWith('Enter a YouTube link'),
      );
      expect(importer.downloadCalls, 0);

      const url = 'https://youtu.be/fresh';
      await tester.enterText(field, url);
      await tester.pumpAndSettle();
      expect(error, findsNothing);
      importer.downloadError = const YouTubeDownloadException(
        'Video unavailable.',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(error).data, 'Video unavailable.');
      expect(tester.widget<TextField>(field).controller!.text, url);
      expect(tester.widget<IconButton>(button).onPressed, isNotNull);
      expect(importer.downloadCalls, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Import groups sources in cards and centers its content and actions',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1000, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      late _FakeImport importer;
      await _pumpApp(
        tester,
        [],
        fakeImport: true,
        onImporter: (value) => importer = value,
      );
      await _nav(tester, 'Import');

      final content = find.byKey(const ValueKey('import-content'));
      final contentBounds = tester.getRect(content);
      expect(contentBounds.width, 720);
      expect(contentBounds.center.dx, 500);

      final local = find.byKey(const ValueKey('import-local-card'));
      final url = find.byKey(const ValueKey('import-url-card'));
      expect(tester.widget(local), isA<Card>());
      expect(tester.widget(url), isA<Card>());
      expect(
        find.descendant(
          of: local,
          matching: find.text('MP3, M4A/AAC, WAV, FLAC, OGG/Opus'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: url,
          matching: find.byKey(const ValueKey('yt-url-field')),
        ),
        findsOneWidget,
      );
      final localHeading = tester.getRect(find.text('From This Device'));
      final urlHeading = tester.getRect(find.text('Download From YT URL'));
      final localCard = tester.getRect(local);
      final urlCard = tester.getRect(url);
      expect(localCard.top - localHeading.bottom, AppSpacing.s);
      expect(urlHeading.top - localCard.bottom, AppSpacing.xl);
      expect(urlCard.top - urlHeading.bottom, AppSpacing.s);
      expect(find.text('STORAGE'), findsNothing);
      expect(find.widgetWithText(TextButton, 'Remove all'), findsNothing);

      await tester.tap(find.text('Choose files'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final bar = find.byKey(const ValueKey('import-action-bar'));
      final material = tester.widget<Material>(bar);
      final palette = tester.element(bar).palette;
      final shape = material.shape! as RoundedRectangleBorder;
      expect(material.color, palette.raised);
      expect(material.clipBehavior, Clip.antiAlias);
      expect(shape.borderRadius, AppRadius.standard);
      expect(shape.side.color, palette.lineStrong);
      final bounds = tester.getRect(bar);
      expect(bounds.width, 720);
      expect(bounds.center.dx, contentBounds.center.dx);
      expect(bounds.left, greaterThanOrEqualTo(AppSpacing.m));
      expect(1000 - bounds.right, greaterThanOrEqualTo(AppSpacing.m));
      final actions = tester.getRect(
        find.descendant(of: bar, matching: find.byType(OverflowBar)),
      );
      expect(actions.left - bounds.left, AppSpacing.m);
      expect(bounds.right - actions.right, AppSpacing.m);
      expect(
        tester.getTopLeft(find.byType(AppBottomNav)).dy - bounds.bottom,
        AppSpacing.s,
      );
      importer.read.complete();
      await tester.pumpAndSettle();

      final clear = find.text('Clear list');
      await tester.ensureVisible(clear);
      await tester.tap(clear);
      await tester.pump();
      expect(bar, findsOneWidget);
      await tester.pumpAndSettle();
      expect(bar, findsNothing);
    },
  );

  testWidgets('import action bar floats above the mini player', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late _FakeImport importer;
    await _pumpApp(
      tester,
      [a],
      fakeImport: true,
      onImporter: (value) => importer = value,
    );
    await tester.tap(find.text(a.title));
    await tester.pumpAndSettle();
    await _nav(tester, 'Import');
    await tester.tap(find.text('Choose files'));
    importer.read.complete();
    await tester.pumpAndSettle();

    final bar = tester.getRect(find.byKey(const ValueKey('import-action-bar')));
    final mini = tester.getRect(find.byKey(const ValueKey('mini-player')));
    expect(
      mini.top - bar.bottom,
      moreOrLessEquals(AppSpacing.s + AppSpacing.xs),
    );
    expect(bar.center.dx, moreOrLessEquals(mini.center.dx));
    expect(bar.width, mini.width);
  });

  testWidgets('import waits for metadata, marks duplicates and accepts edits', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    late _FakeImport importer;
    final app = await _pumpApp(
      tester,
      [],
      fakeImport: true,
      onImporter: (value) => importer = value,
    );
    await _nav(tester, 'Import');
    final content = find.byKey(const ValueKey('import-content'));
    final urlField = find.byKey(const ValueKey('yt-url-field'));
    expect(tester.getSize(content).width, 320);
    expect(urlField.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Choose files'));
    await tester.pump();
    expect(tester.widget<TextField>(urlField).enabled, isNot(false));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('import-local-card')),
        matching: find.byType(LinearProgressIndicator),
      ),
      findsOneWidget,
    );
    final disabled = find.widgetWithText(FilledButton, 'Import 0 tracks');
    expect(tester.widget<FilledButton>(disabled).onPressed, isNull);
    importer.read.complete();
    await tester.pumpAndSettle();
    final duplicate = find.textContaining('Duplicate');
    await tester.scrollUntilVisible(
      duplicate,
      100,
      scrollable: find
          .descendant(of: content, matching: find.byType(Scrollable))
          .first,
    );
    await tester.pumpAndSettle();
    expect(duplicate.hitTestable(), findsOneWidget);
    expect(
      find.ancestor(of: duplicate, matching: find.byType(Card)),
      findsOneWidget,
    );
    expect(find.textContaining('Title: Fresh'), findsNWidgets(2));
    expect(find.textContaining('Artist: Rina'), findsNWidgets(2));
    final editMetadata = find.byTooltip('Edit metadata for Fresh.wav');
    await tester.ensureVisible(editMetadata);
    await tester.pumpAndSettle();
    await tester.tap(editMetadata);
    await tester.pumpAndSettle();
    expect(find.byType(EditTrackDetailsPage), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(AppBottomNav), findsNothing);
    expect(find.text('Cancel'), findsNothing);
    expect(find.byKey(const ValueKey('edit-label-Title')), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-label-Year')), findsOneWidget);
    expect(_metadataField('Year'), findsOneWidget);
    expect(_metadataField('Track number'), findsOneWidget);

    await _enterMetadata(tester, 'Title', 'Discarded edit');
    expect(find.byTooltip('Clear Title'), findsOneWidget);
    await tester.tap(find.byTooltip('Close editor'));
    await tester.pumpAndSettle();
    expect(importer.picks.first.tags?.title, 'Fresh');

    await tester.tap(editMetadata);
    await tester.pumpAndSettle();
    await _enterMetadata(tester, 'Title', 'Fresh Edit');
    await _enterMetadata(tester, 'Year', '2024');
    await _enterMetadata(tester, 'Track number', '3');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(importer.picks.first.tags?.year, 2024);
    expect(importer.picks.first.tags?.trackNumber, 3);
    expect(find.textContaining('Year: 2024'), findsOneWidget);
    expect(find.textContaining('Track: 3'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Import 1 track'));
    await tester.pumpAndSettle();
    expect(app.library.tracks.single.title, 'Fresh Edit');
    expect(find.byKey(const ValueKey('import-action-bar')), findsNothing);
    expect(find.text('Pending Files'), findsNothing);
    expect(find.textContaining('Duplicate'), findsNothing);
    await _nav(tester, 'Tracks');
    expect(find.text('Fresh Edit'), findsOneWidget);
  });

  for (final succeeds in [true, false]) {
    testWidgets(
      'cancelling import keeps unstarted files when the current file ${succeeds ? 'succeeds' : 'fails'}',
      (tester) async {
        late _FakeImport importer;
        await _pumpApp(
          tester,
          [],
          fakeImport: true,
          onImporter: (value) => importer = value,
        );
        final remaining = ImportFile('Remaining.wav', '/source/Remaining.wav');
        importer.picks.add(remaining);
        importer.read.complete();
        final gate = importer.importGate = Completer<bool>();
        await _nav(tester, 'Import');
        await tester.tap(find.text('Choose files'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Import 2 tracks'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        gate.complete(succeeds);
        await tester.pumpAndSettle();

        expect(remaining.status, ImportStatus.ready);
        expect(find.byKey(const ValueKey('import-action-bar')), findsOneWidget);
        expect(
          find.text(succeeds ? 'Import 1 track' : 'Import 2 tracks'),
          findsOneWidget,
        );
        expect(
          find.textContaining('This file could not be imported'),
          succeeds ? findsNothing : findsOneWidget,
        );
      },
    );
  }

  testWidgets('pending editor saves removal of a staged cover', (tester) async {
    late _FakeImport importer;
    final app = await _pumpApp(
      tester,
      [],
      fakeImport: true,
      onImporter: (value) => importer = value,
    );
    final item = importer.picks.first
      ..art = (bytes: fixtureCover, extension: 'png');
    importer.read.complete();
    await _nav(tester, 'Import');
    await tester.tap(find.text('Choose files'));
    await tester.pumpAndSettle();
    final edit = find.byTooltip('Edit metadata for Fresh.wav');
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();

    final preview = find.byKey(const ValueKey('cover-preview'));
    expect(tester.widget<Artwork>(preview).bytes, fixtureCover);
    expect((importer.metadata as _FakeMetadata).coverCalls, 0);
    await tester.tap(find.byTooltip('Remove cover'));
    await tester.pumpAndSettle();
    expect(tester.widget<Artwork>(preview).bytes, isNull);
    expect(item.art?.bytes, fixtureCover);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(item.art, isNull);
    expect(item.artCleared, isTrue);

    await tester.tap(find.text('Import 1 track'));
    await tester.pumpAndSettle();
    expect(app.library.tracks.single.title, 'Fresh');
  });

  testWidgets('pending editor reads embedded art and saves a picked cover', (
    tester,
  ) async {
    final originalPicker = FilePickerPlatform.instance;
    final picker = _FakeCoverPicker()..cover = _PickedCover(fixtureCover);
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = originalPicker);

    late _FakeImport importer;
    await _pumpApp(
      tester,
      [],
      fakeImport: true,
      settingsStore: _MemorySettingsStore()..mode = ThemeMode.light,
      onImporter: (value) => importer = value,
    );
    final metadata = importer.metadata as _FakeMetadata;
    final coverRead = metadata.coverRead = Completer();
    final item = importer.picks.first;
    importer.read.complete();
    await _nav(tester, 'Import');
    await tester.tap(find.text('Choose files'));
    await tester.pumpAndSettle();
    final edit = find.byTooltip('Edit metadata for Fresh.wav');
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pump();
    expect(metadata.coverCalls, 1);
    expect(edit, findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Import 1 track'),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(edit);
    await tester.pump();
    expect(metadata.coverCalls, 1);
    coverRead.complete((bytes: fixtureCover, extension: 'png'));
    await tester.pumpAndSettle();

    final preview = find.byKey(const ValueKey('cover-preview'));
    expect(tester.widget<Artwork>(preview).bytes, fixtureCover);
    await tester.tap(find.byTooltip('Remove cover'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(item.artCleared, isTrue);

    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(tester.widget<Artwork>(preview).bytes, isNull);
    expect(metadata.coverCalls, 1);
    final change = find.widgetWithText(OutlinedButton, 'Change cover');
    await tester.runAsync(() async {
      final onPressed = tester.widget<OutlinedButton>(change).onPressed!;
      await (onPressed as Future<void> Function())();
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(item.art?.bytes, fixtureCover);
    expect(item.art?.extension, 'png');
    expect(item.artCleared, isFalse);
  });

  for (final (width, height) in [
    (320.0, 568.0),
    (360.0, 640.0),
    (530.0, 568.0),
    (576.0, 568.0),
    (768.0, 768.0),
    (1280.0, 720.0),
  ]) {
    testWidgets('player and tabs fit at $width px with 1.3x text', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, height);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      final track = a.copyWith(
        title: 'A very long track title that needs more than a line to display',
      );
      await _pumpApp(tester, [
        track,
        b,
        c,
        for (var i = 0; i < 4; i++) testTrack('queue-$i', title: 'Queue $i'),
      ]);
      await tester.tap(find.text(track.title));
      await tester.pumpAndSettle();
      final mini = find.byKey(const ValueKey('mini-player'));
      final card = tester.widget<Material>(mini);
      final cardBounds = tester.getRect(mini);
      final navBounds = tester.getRect(find.byType(AppBottomNav));
      expect(card.color, tester.element(mini).palette.raised);
      expect(
        find.descendant(of: mini, matching: find.byType(Artwork)),
        findsNothing,
      );
      expect(
        (card.shape as RoundedRectangleBorder).borderRadius,
        AppRadius.standard,
      );
      expect(cardBounds.width, lessThanOrEqualTo(720));
      expect(cardBounds.left, greaterThanOrEqualTo(AppSpacing.m));
      expect(cardBounds.center.dx, moreOrLessEquals(width / 2));
      expect(navBounds.top - cardBounds.bottom, moreOrLessEquals(AppSpacing.s));
      _expectSeparatedControls(tester, [
        for (final tooltip in ['Previous track', 'Pause', 'Next track'])
          find.byTooltip(tooltip),
      ]);
      _expectSeparatedControls(tester, [
        for (final label in [
          'Tracks',
          'Library',
          'Playlists',
          'Import',
          'Settings',
        ])
          _navDestination(label),
      ], gap: 8);
      await _nav(tester, 'Library');
      await tester.tap(find.text('Albums'));
      await tester.pumpAndSettle();
      await _nav(tester, 'Import');
      await _nav(tester, 'Settings');
      expect(_themeSelector.hitTestable(), findsOneWidget);
      await _openPlayer(tester, track.title);
      expect(
        find.byKey(const ValueKey('full-player-progress')),
        findsOneWidget,
      );
      final bar = find.byKey(const ValueKey('full-player-progress'));
      final art = find.byKey(const ValueKey('full-player-artwork'));
      final compact = height - 44 < 620;
      final playerTitle = tester.widget<Text>(
        _inFullPlayer(find.text(track.title)),
      );
      expect(playerTitle.style?.fontSize, compact ? 16 : 20);
      final seekBar = tester.widget<SeekBar>(bar);
      final palette = tester.element(bar).palette;
      final barBounds = tester.getRect(bar);
      final timerTop = tester.getTopLeft(find.text('0:00')).dy;
      expect(barBounds.height, 32);
      expect(seekBar.trackHeight, 4);
      expect(seekBar.color, palette.primary);
      expect(seekBar.trackColor, palette.progressTrack);
      expect(
        timerTop - (barBounds.center.dy + seekBar.trackHeight / 2),
        moreOrLessEquals(compact ? 14.0 : 16.0),
      );
      final actions = [
        for (final action in ['speed', 'equalizer', 'lyrics'])
          find.byKey(ValueKey('full-player-$action')),
        for (final mode in ['Shuffle off', 'Repeat off'])
          _playerActionWithTooltip(mode),
        find.byKey(const ValueKey('full-player-more')),
      ];
      for (final action in actions) {
        expect(action.hitTestable(), findsOneWidget);
      }
      final rows = <double, List<Finder>>{};
      for (final action in actions) {
        final top = tester.getTopLeft(action).dy;
        (rows[top] ??= []).add(action);
      }
      expect(rows.length, width == 320 || width == 576 ? 2 : 1);
      for (final row in rows.values) {
        _expectSeparatedControls(tester, row, gap: AppSpacing.s);
      }
      if (rows.length == 2) {
        final firstRowBottom = tester.getBottomLeft(rows.values.first.first).dy;
        expect(
          rows.keys.last - firstRowBottom,
          greaterThanOrEqualTo(AppSpacing.s - .001),
        );
      }
      expect(tester.getSize(bar).width, tester.getSize(art).width);
      expect(
        tester.getRect(bar).top - tester.getRect(art).bottom,
        greaterThanOrEqualTo(AppSpacing.m),
      );
      expect(
        find.descendant(
          of: find.byType(FullPlayerPage),
          matching: find.byType(RingProgress),
        ),
        findsNothing,
      );
      _expectSeparatedControls(tester, [
        for (final tooltip in [
          'Back 10 seconds',
          'Previous track',
          'Pause',
          'Next track',
          'Forward 10 seconds',
        ])
          _inFullPlayer(find.byTooltip(tooltip)),
      ]);
      expect(
        _inFullPlayer(find.byType(QueueRow)),
        findsNWidgets(compact ? 4 : 5),
      );
      final viewQueue = find.text('View all');
      await tester.ensureVisible(viewQueue);
      expect(viewQueue.hitTestable(), findsOneWidget);
      await tester.tap(viewQueue);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close queue').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('search fields keep accessible names and aligned actions', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final semantics = tester.ensureSemantics();
    try {
      const captureKey = ValueKey('search-action-backgrounds');
      await _pumpApp(tester, [a, b, c], repaintBoundaryKey: captureKey);

      Future<int> buttonBackground(Finder button) async {
        final bounds = tester.getRect(button);
        final x = (bounds.left + 7).floor();
        final y = bounds.center.dy.floor();
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(captureKey),
        );
        return (await tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            final bytes = (await image.toByteData())!;
            return bytes.getUint32((y * image.width + x) * 4);
          } finally {
            image.dispose();
          }
        }))!;
      }

      final tracksSearch = tester
          .getSize(find.byKey(const ValueKey('tracks-search')))
          .height;
      final tracksFilter = tester
          .getSize(find.byKey(const ValueKey('tracks-filter')))
          .height;
      expect(tracksFilter, moreOrLessEquals(tracksSearch));
      expect(
        tester.widget<TextField>(find.byType(TextField)).decoration!.hintText,
        isNull,
      );
      expect(find.text('Search tracks'), findsNothing);
      final tracksSemantics = find.semantics.byLabel('Search tracks');
      expect(tracksSemantics, findsOne);
      expect(
        tracksSemantics
            .evaluate()
            .single
            .getSemanticsData()
            .flagsCollection
            .isTextField,
        isTrue,
      );

      await _nav(tester, 'Library');
      expect(
        tester.widget<TextField>(find.byType(TextField)).decoration!.hintText,
        isNull,
      );
      expect(find.text('Search artists'), findsNothing);
      expect(find.semantics.byLabel('Search artists'), findsOne);
      final librarySearch = tester
          .getSize(find.byKey(const ValueKey('library-search-artist')))
          .height;
      expect(
        tester.getSize(find.byKey(const ValueKey('library-filter'))).height,
        moreOrLessEquals(librarySearch),
      );
      final sort = find.byKey(const ValueKey('library-sort'));
      final sortSize = tester.getSize(sort);
      final sortBackground = await buttonBackground(sort);
      final sortStyle = tester.widget<FadePopupMenuButton<bool>>(sort).style;
      final searchDecoration = tester
          .widget<TextField>(find.byType(TextField))
          .decoration!;
      expect(sortSize.height, moreOrLessEquals(librarySearch));

      await _nav(tester, 'Import');
      final urlField = find.byKey(const ValueKey('yt-url-field'));
      final download = find.byKey(const ValueKey('yt-download-button'));
      expect(tester.getSize(urlField).height, librarySearch);
      expect(tester.getSize(download), sortSize);
      expect(await buttonBackground(download), sortBackground);
      expect(tester.widget<IconButton>(download).style, sortStyle);
      final urlDecoration = tester.widget<TextField>(urlField).decoration!;
      expect(urlDecoration.constraints, searchDecoration.constraints);
      expect(urlDecoration.contentPadding, searchDecoration.contentPadding);
      expect(
        urlDecoration.prefixIconConstraints,
        searchDecoration.prefixIconConstraints,
      );
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'close search exits typing with either a pointer or the keyboard',
    (tester) async {
      await _pumpApp(tester, [a, b, c]);
      final field = find.byType(TextField);
      final close = find.byTooltip('Close search');
      final input = tester.widget<EditableText>(find.byType(EditableText));
      expect(close, findsNothing);

      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(input.controller.text, isEmpty);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(close.hitTestable(), findsOneWidget);
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(input.focusNode.hasFocus, isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(close, findsNothing);

      await tester.enterText(field, b.title);
      await tester.pumpAndSettle();
      expect(input.controller.text, b.title);
      expect(find.text(a.title), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(input.focusNode.hasFocus, isFalse);
      expect(close.hitTestable(), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(input.controller.text, isEmpty);
      expect(find.text(a.title), findsOneWidget);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(close, findsNothing);
    },
  );

  testWidgets('bottom navigation keeps accessible icon destinations', (
    tester,
  ) async {
    final dispatcher = tester.platformDispatcher;
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    await _pumpApp(tester, []);
    final nav = find.byType(AppBottomNav);
    expect(find.descendant(of: nav, matching: find.byType(Text)), findsNothing);
    final palette = tester.element(nav).palette;
    final clear = palette.selection.withValues(alpha: 0);
    Finder indicator(int index) => find.byKey(ValueKey('nav-indicator-$index'));
    BoxDecoration decoration(int index) =>
        tester
                .widget<DecoratedBox>(
                  find.descendant(
                    of: indicator(index),
                    matching: find.byType(DecoratedBox),
                  ),
                )
                .decoration
            as BoxDecoration;

    Icon iconAt(String name) => tester.widget<Icon>(
      find.descendant(of: _navDestination(name), matching: find.byType(Icon)),
    );

    void expectDestination(String name, {required bool selected}) {
      final destination = _navDestination(name);
      final icon = iconAt(name);
      expect(icon.size, 22);
      final palette = tester.element(destination).palette;
      expect(icon.color, selected ? palette.primary : palette.muted);
      expect(
        find.descendant(
          of: _navSemantics(name),
          matching: find.byWidgetPredicate(
            (widget) => widget is Tooltip && widget.message == name,
          ),
        ),
        findsOneWidget,
      );
      final accessible = tester.widget<Semantics>(_navSemantics(name));
      expect(accessible.properties.selected, selected);
      expect(accessible.properties.button, isTrue);
    }

    expectDestination('Tracks', selected: true);
    expectDestination('Library', selected: false);
    expectDestination('Playlists', selected: false);
    expectDestination('Import', selected: false);
    expect(
      tester.getRect(indicator(2)),
      tester.getRect(_navDestination('Playlists')),
    );
    final tracksBounds = tester.getRect(_navDestination('Tracks'));
    expect(tracksBounds.height, 48);
    expect(tester.getRect(indicator(0)), tracksBounds);
    expect(AppPalette.dark.selection, AppPalette.dark.playing);
    expect(AppPalette.light.selection, AppPalette.light.playing);
    for (final name in ['Tracks', 'Library']) {
      final tab = tester.widget<InkWell>(_navDestination(name));
      expect(tab.splashFactory, NoSplash.splashFactory);
      final overlay = tab.overlayColor!;
      for (final state in [
        WidgetState.hovered,
        WidgetState.pressed,
        WidgetState.focused,
      ]) {
        expect(overlay.resolve({state}), Colors.transparent);
      }
    }
    expect(decoration(0).color, palette.selection);
    expect(decoration(0).borderRadius, AppRadius.standard);
    expect(decoration(1).color, clear);
    await tester.tap(_navDestination('Library'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(decoration(1).color, isNot(anyOf(clear, palette.selection)));
    expect(
      iconAt('Library').color,
      isNot(anyOf(palette.primary, palette.muted)),
    );
    await tester.pumpAndSettle();
    expectDestination('Tracks', selected: false);
    expectDestination('Library', selected: true);
    expectDestination('Settings', selected: false);
    expect(decoration(0).color, clear);
    expect(decoration(1).color, palette.selection);
    expect(
      tester.getRect(indicator(1)),
      tester.getRect(_navDestination('Library')),
    );

    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    await tester.pump();
    await tester.tap(_navDestination('Settings'));
    await tester.pump();
    expectDestination('Settings', selected: true);
    expect(decoration(1).color, clear);
    expect(decoration(4).color, palette.selection);
  });

  testWidgets('navbar keeps its tint when a hovered tab becomes active', (
    tester,
  ) async {
    await _pumpApp(tester, []);
    final palette = tester.element(find.byType(AppBottomNav)).palette;
    BoxDecoration decoration(int index) =>
        tester
                .widget<DecoratedBox>(
                  find.descendant(
                    of: find.byKey(ValueKey('nav-indicator-$index')),
                    matching: find.byType(DecoratedBox),
                  ),
                )
                .decoration
            as BoxDecoration;

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);

    await mouse.moveTo(tester.getCenter(_navDestination('Library')));
    await tester.pumpAndSettle();
    expect(decoration(1).color, palette.playing);

    await tester.tap(_navDestination('Library'));
    await tester.pump();
    // The click frame must keep the full tint, not fall back to alpha 0.
    expect(decoration(1).color, palette.playing);
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(decoration(1).color, palette.playing);
    }

    await mouse.moveTo(tester.getCenter(_navDestination('Tracks')));
    await tester.pumpAndSettle();
    // Leaving the now-selected tab keeps the active tint.
    expect(decoration(1).color, palette.playing);
    expect(decoration(0).color, palette.playing);
  });

  testWidgets('crossfade slider previews while dragging and saves on release', (
    tester,
  ) async {
    final store = _MemorySettingsStore();
    final app = await _pumpApp(tester, [], settingsStore: store);
    await _nav(tester, 'Settings');
    expect(find.text('Playback'), findsNothing);
    expect(find.text('Off'), findsOneWidget);
    expect(find.text('Crossfade duration'), findsOneWidget);
    final slider = find.byKey(const ValueKey('settings-crossfade'));
    await tester.ensureVisible(slider);
    expect(
      find.ancestor(of: slider, matching: find.byType(Card)),
      findsOneWidget,
    );
    final control = tester.widget<Slider>(slider);
    expect(control.min, 0);
    expect(control.max, 12);
    expect(control.divisions, 12);
    expect(control.value, 0);
    final track = tester.getRect(slider);
    final gesture = await tester.startGesture(
      Offset(track.left + 20, track.center.dy),
    );
    await gesture.moveTo(
      Offset(track.left + track.width * .43, track.center.dy),
    );
    await tester.pump();
    final preview = tester.widget<Slider>(slider).value.toInt();
    expect(preview, 5);
    expect(find.text('5s'), findsOneWidget);
    expect(store.crossfadeSeconds, 0);
    expect(app.player.crossfadeDuration, Duration.zero);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(store.crossfadeSeconds, 5);
    expect(app.player.crossfadeDuration, const Duration(seconds: 5));
    await Scrollable.ensureVisible(tester.element(slider), alignment: 0.5);
    await tester.pumpAndSettle();
    final settledTrack = tester.getRect(slider);
    await tester.tapAt(Offset(settledTrack.right - 2, settledTrack.center.dy));
    await tester.pumpAndSettle();
    expect(store.crossfadeSeconds, 12);
  });

  testWidgets('Settings centers its content and adapts at 700 px', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await _pumpApp(tester, []);
    await _nav(tester, 'Settings');

    final content = find.byKey(const ValueKey('settings-content'));
    final crossfadeCard = find.ancestor(
      of: find.byKey(const ValueKey('settings-crossfade')),
      matching: find.byType(Card),
    );
    final storage = find.byKey(const ValueKey('settings-storage'));
    for (final width in [390.0, 699.0, 700.0, 1100.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpAndSettle();
      final bounds = tester.getRect(content);
      final appearance = tester.getRect(_themeSelector);
      final crossfade = tester.getRect(crossfadeCard);
      final storageCard = tester.getRect(storage);
      expect(bounds.center.dx, closeTo(width / 2, .01));
      expect(bounds.width, width > 720 ? 720 : width);
      expect(storageCard.left, appearance.left);
      if (width < 700) {
        expect(crossfade.left, appearance.left);
        expect(crossfade.top, greaterThan(appearance.bottom));
        expect(crossfade.width, storageCard.width);
      } else {
        expect(crossfade.left - appearance.right, AppSpacing.l);
        expect(crossfade.right, storageCard.right);
      }
      expect(storageCard.top, greaterThan(crossfade.bottom));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('About keeps credits when the installed version is unavailable', (
    tester,
  ) async {
    await _pumpApp(tester, []);
    await _nav(tester, 'Settings');
    final credits = find.text('Developed by HelloKinaban');
    await tester.scrollUntilVisible(credits, 160);
    await tester.pumpAndSettle();

    expect(credits, findsOneWidget);
    expect(find.textContaining(RegExp(r'^Tunli [0-9]')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('About shows the installed version and opens service websites', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final messenger = tester.binding.defaultBinaryMessenger;
    const packageInfo = MethodChannel('dev.fluttercommunity.plus/package_info');
    const browser = MethodChannel('plugins.flutter.io/url_launcher');
    messenger.setMockMethodCallHandler(packageInfo, (call) async {
      expect(call.method, 'getAll');
      return {'version': '2.3.4'};
    });
    final opened = <String>[];
    messenger.setMockMethodCallHandler(browser, (call) async {
      expect(call.method, 'launch');
      expect(call.arguments['useWebView'], isFalse);
      expect(call.arguments['useSafariVC'], isFalse);
      opened.add(call.arguments['url'] as String);
      return opened.length == 1;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(packageInfo, null);
      messenger.setMockMethodCallHandler(browser, null);
    });

    await _pumpApp(tester, []);
    await _nav(tester, 'Settings');
    final lyrics = find.text('https://lrclib.net/');
    final audio = find.text('https://ytmp3.ge/');
    await tester.scrollUntilVisible(lyrics, 150);
    await tester.pumpAndSettle();

    expect(find.text('Tunli 2.3.4'), findsOneWidget);
    expect(find.text('Developed by HelloKinaban'), findsOneWidget);
    expect(find.text('Third-party services'), findsOneWidget);
    expect(find.textContaining('offline music player'), findsOneWidget);
    expect(find.text('Searches for plain and synced lyrics.'), findsOneWidget);
    expect(
      find.text('Converts YouTube links to audio for import.'),
      findsOneWidget,
    );
    for (final url in [lyrics, audio]) {
      expect(
        find.ancestor(
          of: url,
          matching: find.byWidgetPredicate(
            (widget) => widget is Semantics && widget.properties.link == true,
          ),
        ),
        findsOneWidget,
      );
    }
    await tester.tap(lyrics);
    await tester.pumpAndSettle();
    await tester.ensureVisible(audio);
    await tester.tap(audio);
    await tester.pumpAndSettle();

    expect(opened, ['https://lrclib.net/', 'https://ytmp3.ge/']);
    expect(find.text('Could not open the website.'), findsOneWidget);

    tester.view.physicalSize = const Size(1100, 800);
    await tester.pumpAndSettle();
    await tester.ensureVisible(lyrics);
    final aboutCard = find.ancestor(of: lyrics, matching: find.byType(Card));
    final storageCard = find.byKey(const ValueKey('settings-storage'));
    expect(tester.getRect(aboutCard).width, tester.getRect(storageCard).width);
    expect(
      tester.getTopLeft(aboutCard).dy,
      greaterThan(tester.getBottomLeft(storageCard).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('appearance follows the OS and remembers explicit choices', (
    tester,
  ) async {
    final dispatcher = tester.platformDispatcher;
    dispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(dispatcher.clearPlatformBrightnessTestValue);
    final store = _MemorySettingsStore();
    final app = await _pumpApp(tester, [a], settingsStore: store);
    await tester.tap(find.text(a.title));
    await tester.pumpAndSettle();
    await _nav(tester, 'Settings');
    final page = find.byType(SettingsPage);
    ThemeData theme() => Theme.of(tester.element(page));
    ThemeMode selected() => tester
        .widget<SegmentedButton<ThemeMode>>(_themeSelector)
        .selected
        .single;

    expect(selected(), ThemeMode.system);
    expect(theme().brightness, Brightness.dark);
    dispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(theme().brightness, Brightness.light);

    await _selectTheme(tester, 'Dark');
    await tester.pumpAndSettle();
    expect(selected(), ThemeMode.dark);
    expect(theme().scaffoldBackgroundColor, AppPalette.dark.background);
    expect(store.mode, ThemeMode.dark);
    dispatcher.platformBrightnessTestValue = Brightness.dark;
    await _selectTheme(tester, 'Light');
    await tester.pumpAndSettle();
    expect(selected(), ThemeMode.light);
    expect(theme().scaffoldBackgroundColor, AppPalette.light.background);
    expect(store.mode, ThemeMode.light);
    expect(app.player.current, a);
    expect(app.player.isPlaying, isTrue);
    expect(app.engine.sourceCalls, [a.filePath]);

    await _nav(tester, 'Tracks');
    await tester.tap(find.byTooltip('Filter tracks'));
    await tester.pumpAndSettle();
    for (final chip in ['Title', 'Rock']) {
      final textStyle = DefaultTextStyle.of(tester.element(find.text(chip)));
      expect(textStyle.style.color, AppPalette.light.text);
    }
    await tester.tap(find.byTooltip('Close filters'));
    await tester.pumpAndSettle();

    await _openPlayer(tester, a.title);
    final fullPlayer = find.byType(FullPlayerPage);
    expect(
      tester.element(fullPlayer).palette.background,
      AppPalette.light.background,
    );
    await tester.tap(find.byKey(const ValueKey('full-player-speed')));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Playback speed')))
          .bottomSheetTheme
          .backgroundColor,
      AppPalette.light.surface,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await _pumpApp(tester, [], settingsStore: store);
    await _nav(tester, 'Settings');
    expect(selected(), ThemeMode.light);
    expect(theme().brightness, Brightness.light);
    await _selectTheme(tester, 'System');
    await tester.pumpAndSettle();
    expect(selected(), ThemeMode.system);
    expect(theme().brightness, Brightness.dark);
    expect(store.mode, ThemeMode.system);
  });

  testWidgets('the theme selector is labeled and supports keyboard selection', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      final store = _MemorySettingsStore();
      await _pumpApp(tester, [], settingsStore: store);
      await _nav(tester, 'Settings');
      expect(find.text('Theme'), findsNothing);
      expect(find.bySemanticsLabel(RegExp(r'\bTheme\b')), findsWidgets);
      expect(find.bySemanticsLabel(RegExp(r'\bSystem\b')), findsWidgets);

      bool selectorHasFocus() =>
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<SegmentedButton<ThemeMode>>() !=
          null;
      for (var i = 0; i < 6 && !selectorHasFocus(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(selectorHasFocus(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(selectorHasFocus(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(store.mode, ThemeMode.light);
      expect(find.bySemanticsLabel(RegExp(r'\bLight\b')), findsWidgets);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('theme animates changes and keeps save retries local', (
    tester,
  ) async {
    final dispatcher = tester.platformDispatcher;
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    final store = _MemorySettingsStore()
      ..mode = ThemeMode.light
      ..rejectSave = true;
    await _pumpApp(tester, [], settingsStore: store);
    await _nav(tester, 'Settings');
    final page = find.byType(SettingsPage);
    final material = find.byType(MaterialApp);
    Color background() => tester.element(page).palette.background;

    expect(
      tester.widget<MaterialApp>(material).themeAnimationCurve,
      Curves.fastOutSlowIn,
    );
    expect(
      tester.widget<MaterialApp>(material).themeAnimationDuration,
      const Duration(milliseconds: 200),
    );
    await _selectTheme(tester, 'Dark');
    await tester.pump();
    expect(background(), AppPalette.light.background);
    await tester.pump(const Duration(milliseconds: 100));
    final palette = tester.element(page).palette;
    expect(
      palette.progressTrack,
      isNot(
        anyOf(AppPalette.light.progressTrack, AppPalette.dark.progressTrack),
      ),
    );
    expect(
      palette.selection,
      isNot(anyOf(AppPalette.light.selection, AppPalette.dark.selection)),
    );
    expect(
      background(),
      isNot(anyOf(AppPalette.light.background, AppPalette.dark.background)),
    );
    await tester.pumpAndSettle();
    expect(background(), AppPalette.dark.background);
    expect(find.text('Settings could not be saved.'), findsOneWidget);

    final darkApp = tester.widget<MaterialApp>(material);
    store.rejectSave = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(tester.widget<MaterialApp>(material), same(darkApp));
    expect(find.text('Try again'), findsNothing);
    expect(store.mode, ThemeMode.dark);

    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    await tester.pump();
    expect(
      tester.widget<MaterialApp>(material).themeAnimationDuration,
      Duration.zero,
    );
    await _selectTheme(tester, 'Light');
    await tester.pump();
    expect(background(), AppPalette.light.background);
  });

  testWidgets(
    'theme changes reuse large track queries and preserve page state',
    (tester) async {
      final track = _QueryCountingTrack();
      final app = await _pumpApp(tester, [
        track,
        for (var i = 1; i < 1000; i++)
          testTrack(
            'song-$i',
            title: 'Song ${i.toString().padLeft(3, '0')}',
            artist: track.artist,
            album: track.album,
            genre: track.genre,
          ),
      ], settingsStore: _MemorySettingsStore()..mode = ThemeMode.light);
      final settings = tester.widget<TunliApp>(find.byType(TunliApp)).settings;
      final tracksPage = find.byType(TracksPage);
      final tracksSearch = find.descendant(
        of: tracksPage,
        matching: find.byType(TextField),
      );
      final tracksList = find.descendant(
        of: tracksPage,
        matching: find.byType(ListView),
      );
      double scrollOffset() => tester
          .state<ScrollableState>(
            find.descendant(of: tracksList, matching: find.byType(Scrollable)),
          )
          .position
          .pixels;

      await tester.enterText(tracksSearch, 'Song');
      await tester.pumpAndSettle();
      await tester.tap(find.text(track.title));
      await tester.pumpAndSettle();
      await tester.drag(tracksList, const Offset(0, -400));
      await tester.pumpAndSettle();
      final offset = scrollOffset();
      expect(offset, greaterThan(0));

      await _nav(tester, 'Library');
      await tester.tap(find.byTooltip('Filter library by genre'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, track.genre));
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(track.artist).hitTestable().first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('group-detail-search-toggle')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Song 00');
      await tester.pumpAndSettle();
      final detail = find.byType(GroupDetailPage);
      final group = tester.widget<GroupDetailPage>(detail).group;
      final reads = track.searchReads;
      expect(reads, greaterThan(0));

      await _nav(tester, 'Settings');
      await _selectTheme(tester, 'Dark');
      await tester.pump();
      for (var i = 0; i < 13; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(
        tester.element(find.byType(SettingsPage)).palette.background,
        AppPalette.dark.background,
      );
      expect(track.searchReads, reads);

      await _nav(tester, 'Library');
      expect(tester.widget<GroupDetailPage>(detail).group, same(group));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'Song 00',
      );
      await _openPlayer(tester, track.title);
      await settings.setThemeMode(ThemeMode.light);
      await tester.pumpAndSettle();
      expect(
        tester.element(find.byType(FullPlayerPage)).palette.background,
        AppPalette.light.background,
      );
      expect(app.player.isPlaying, isTrue);
      expect(app.engine.sourceCalls, [track.filePath]);
      expect(track.searchReads, reads);

      await tester.tap(find.byTooltip('Close player'));
      await tester.pumpAndSettle();
      await _nav(tester, 'Tracks');
      expect(tester.widget<TextField>(tracksSearch).controller?.text, 'Song');
      expect(scrollOffset(), offset);

      await app.library.add(testTrack('new', title: 'Song 0000'));
      await tester.pumpAndSettle();
      expect(track.searchReads, greaterThan(reads));
    },
  );

  testWidgets('a short pull reveals Tracks behind the modal barrier', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final semantics = tester.ensureSemantics();
    try {
      const captureKey = ValueKey('backdrop-capture');
      final app = await _pumpApp(tester, [
        a,
        b,
      ], repaintBoundaryKey: captureKey);
      await tester.tap(find.text(a.title));
      await tester.pumpAndSettle();
      final title = find.text('Tracks');
      final backdropPoint = tester.getCenter(title);
      final backgroundColor = tester.element(title).palette.background;
      expect(title.hitTestable(), findsOneWidget);
      expect(find.semantics.byLabel('Tracks'), findsWidgets);
      await _openPlayer(tester, a.title);

      final surface = _inFullPlayer(find.byType(Scaffold));
      final header = find.byKey(const ValueKey('full-player-header'));
      final start = tester.getTopLeft(surface).dy;
      final pull = await tester.startGesture(tester.getCenter(header));
      await pull.moveBy(const Offset(0, 24));
      await tester.pump(const Duration(milliseconds: 100));
      await pull.moveBy(const Offset(0, 65));
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.getTopLeft(surface).dy, greaterThan(backdropPoint.dy));
      expect(title, findsOneWidget);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(captureKey),
      );
      final backdropPixel = await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final bytes = (await image.toByteData())!;
          final offset = (20 * image.width + 5) * 4;
          return Color.fromARGB(
            bytes.getUint8(offset + 3),
            bytes.getUint8(offset),
            bytes.getUint8(offset + 1),
            bytes.getUint8(offset + 2),
          );
        } finally {
          image.dispose();
        }
      });
      expect(backdropPixel, backgroundColor);
      expect(title.hitTestable(), findsNothing);
      expect(find.semantics.byLabel('Tracks'), findsNothing);
      await tester.tapAt(backdropPoint);
      expect(app.engine.sourceCalls, [a.filePath]);

      await pull.up();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(surface).dy, start);
      expect(header, findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('player scroll and pulls cooperate at the top edge', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final app = await _pumpApp(tester, [
      a,
      for (var i = 0; i < 6; i++) testTrack('queue-$i', title: 'Queue $i'),
    ]);
    await tester.tap(find.text(a.title));
    await tester.pumpAndSettle();
    await _openPlayer(tester, a.title);

    final page = find.byType(FullPlayerPage);
    final art = find.byKey(const ValueKey('full-player-artwork'));
    final scroll = find.descendant(
      of: page,
      matching: find.byType(SingleChildScrollView),
    );
    final position = tester
        .widget<SingleChildScrollView>(scroll)
        .controller!
        .position;
    await tester.dragFrom(tester.getCenter(art), const Offset(0, -80));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
    await tester.dragFrom(
      tester.getTopLeft(scroll) + const Offset(160, 60),
      Offset(0, position.pixels + 150),
    );
    await tester.pumpAndSettle();
    expect(page, findsOneWidget);
    expect(position.pixels, 0);

    final top = tester.getTopLeft(art).dy;
    final point = tester.getCenter(art);
    await tester.sendEventToBinding(
      PointerScrollEvent(position: point, scrollDelta: const Offset(0, 60)),
    );
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(60, 1));
    await tester.sendEventToBinding(
      PointerScrollEvent(position: point, scrollDelta: const Offset(0, -220)),
    );
    await tester.pumpAndSettle();
    expect(position.pixels, 0);
    expect(tester.getTopLeft(art).dy, top);

    final trackpad = await tester.startGesture(
      point,
      kind: PointerDeviceKind.trackpad,
    );
    await trackpad.panZoomUpdate(point, pan: const Offset(0, 30));
    await trackpad.panZoomUpdate(point, pan: const Offset(0, 200));
    await tester.pump();
    expect(tester.getTopLeft(art).dy, top);
    await trackpad.panZoomEnd();
    await tester.pumpAndSettle();
    expect(page, findsOneWidget);

    final smallPull = await tester.startGesture(tester.getCenter(art));
    await smallPull.moveBy(const Offset(0, 24));
    await tester.pump(const Duration(milliseconds: 100));
    final afterSlop = tester.getTopLeft(art).dy;
    await smallPull.moveBy(const Offset(0, 18));
    await tester.pump(const Duration(milliseconds: 100));
    final firstMove = tester.getTopLeft(art).dy;
    await smallPull.moveBy(const Offset(0, 18));
    await tester.pump(const Duration(milliseconds: 100));
    final release = tester.getTopLeft(art).dy;
    expect(release - firstMove, greaterThan(0));
    expect(release - firstMove, lessThan(firstMove - afterSlop));
    await smallPull.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.getTopLeft(art).dy, inExclusiveRange(top, release));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(art).dy, top);

    await tester.dragFrom(
      tester.getCenter(art),
      const Offset(0, 160),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    expect(find.byKey(const ValueKey('mini-player')), findsOneWidget);
    expect(app.player.isPlaying, isTrue);
    expect(app.engine.sourceCalls, [a.filePath]);
  });

  testWidgets('a short fast pull from the header dismisses the player', (
    tester,
  ) async {
    await _pumpApp(tester, [a]);
    await tester.tap(find.text(a.title));
    await tester.pumpAndSettle();
    await _openPlayer(tester, a.title);
    final handle = find.byKey(const ValueKey('full-player-drag-handle'));
    expect(tester.getSize(handle), const Size(32, 3));
    await tester.flingFrom(tester.getCenter(handle), const Offset(0, 55), 1200);
    await tester.pumpAndSettle();
    expect(find.byType(FullPlayerPage), findsNothing);
  });

  testWidgets('reduced motion snaps and dismisses immediately on a tall view', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 1100);
    final dispatcher = tester.platformDispatcher;
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      dispatcher.clearAccessibilityFeaturesTestValue();
    });
    await _pumpApp(tester, [a]);
    await tester.tap(find.text(a.title));
    await tester.pumpAndSettle();
    await _openPlayer(tester, a.title);

    final header = find.byKey(const ValueKey('full-player-header'));
    final start = tester.getCenter(header);
    final shortPull = await tester.startGesture(start);
    await shortPull.moveBy(const Offset(0, 25));
    await shortPull.moveBy(const Offset(0, 22));
    await tester.pump();
    expect(tester.getCenter(header).dy, greaterThan(start.dy));
    await shortPull.up();
    await tester.pump();
    expect(tester.getCenter(header), start);

    // The resisted pull clears the desktop cap on this tall display.
    await tester.dragFrom(start, const Offset(0, 250));
    await tester.pump();
    expect(find.byType(FullPlayerPage), findsNothing);
  });

  testWidgets('keyboard focus traverses search, filter and sort', (
    tester,
  ) async {
    await _pumpApp(tester, [a, b, c]);
    await _nav(tester, 'Library');
    final search = tester.widget<EditableText>(find.byType(EditableText));
    for (var i = 0; i < 5 && !search.focusNode.hasFocus; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    expect(search.focusNode.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close search').hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Filter by genre'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('A–Z'), findsOneWidget);
  });
}
