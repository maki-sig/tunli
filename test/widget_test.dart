import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerScrollEvent;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;
import 'package:tunli/app.dart';
import 'package:tunli/core/constants.dart';
import 'package:tunli/core/theme.dart';
import 'package:tunli/data/import_service.dart';
import 'package:tunli/data/library_store.dart';
import 'package:tunli/data/metadata_service.dart';
import 'package:tunli/data/settings_store.dart';
import 'package:tunli/models/player_snapshot.dart';
import 'package:tunli/models/track.dart';
import 'package:tunli/playback/player_controller.dart';
import 'package:tunli/screens/full_player_page.dart';
import 'package:tunli/screens/library_page.dart';
import 'package:tunli/screens/settings_page.dart';
import 'package:tunli/state/library_controller.dart';
import 'package:tunli/state/settings_controller.dart';
import 'package:tunli/widgets/app_bottom_nav.dart';
import 'package:tunli/widgets/artwork.dart';
import 'package:tunli/widgets/edit_track_details_dialog.dart';
import 'package:tunli/widgets/queue_sheet.dart';
import 'package:tunli/widgets/ring_progress.dart';
import 'package:tunli/widgets/seek_bar.dart';

import 'support/fixtures.dart';
import 'support/wave_fixture.dart';

class _FakeCoverPicker extends FilePickerPlatform {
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
    expect(type, FileType.custom);
    expect(allowedExtensions, ['jpg', 'jpeg', 'png']);
    return cover;
  }
}

final class _PickedCover extends PlatformFile {
  _PickedCover(this.bytes, {this.reportedLength});

  final Uint8List bytes;
  final int? reportedLength;

  @override
  String get name => 'cover.jpg';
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

class _FakeImport extends ImportService {
  _FakeImport(super.library);

  final read = Completer<void>();
  final picks = [
    ImportFile('Fresh.wav', '/source/Fresh.wav'),
    ImportFile('Fresh.wav', '/elsewhere/Fresh.wav'),
  ];

  @override
  bool get supportsFolders => false;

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

  @override
  Future<void> importOne(ImportFile item) async {
    await library.add(testTrack('fresh', title: item.tags!.title));
    item.status = ImportStatus.done;
  }
}

class _MemorySettingsStore implements SettingsStore {
  ThemeMode mode = ThemeMode.system;
  bool rejectSave = false;

  @override
  Future<ThemeMode> load() async => mode;

  @override
  Future<void> save(ThemeMode value) async {
    if (rejectSave) throw StateError('Simulated save failure');
    mode = value;
  }
}

Future<
  ({PlayerController player, FakeAudioEngine engine, LibraryController library})
>
_pumpApp(
  WidgetTester tester,
  List<Track> tracks, {
  bool fakeImport = false,
  void Function(_FakeImport)? onImporter,
  SettingsStore? settingsStore,
  Key? repaintBoundaryKey,
}) async {
  final library = LibraryController(InMemoryLibraryStore(tracks: tracks));
  await library.load();
  final engine = FakeAudioEngine();
  final player = PlayerController(engine, library);
  final settings = SettingsController(settingsStore ?? _MemorySettingsStore());
  await settings.load();
  final importer = fakeImport ? _FakeImport(library) : null;
  if (importer != null) onImporter?.call(importer);
  final app = TunliApp(
    library: library,
    player: player,
    settings: settings,
    importer: importer,
    debounce: Duration.zero,
  );
  await tester.pumpWidget(
    repaintBoundaryKey == null
        ? app
        : RepaintBoundary(key: repaintBoundaryKey, child: app),
  );
  await tester.pumpAndSettle();
  return (player: player, engine: engine, library: library);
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

Finder _inFullPlayer(Finder matching) =>
    find.descendant(of: find.byType(FullPlayerPage), matching: matching);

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

Finder _metadataField(String label) => find.widgetWithText(TextField, label);

final _themeDropdown = find.byKey(const ValueKey('settings-theme-mode'));

Future<void> _selectTheme(WidgetTester tester, String name) async {
  await tester.tap(_themeDropdown);
  await tester.pumpAndSettle();
  await tester.tap(find.text(name).hitTestable().last);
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
  for (final rect in bounds) {
    expect(rect.width, greaterThanOrEqualTo(44));
    expect(rect.height, greaterThanOrEqualTo(44));
  }
  for (var i = 1; i < bounds.length; i++) {
    expect(
      bounds[i].left - bounds[i - 1].right,
      greaterThanOrEqualTo(gap - 0.001),
    );
  }
}

void main() {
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
      final share = find.byKey(const ValueKey('full-player-share'));
      final equalizer = find.byKey(const ValueKey('full-player-equalizer'));
      expect(
        tester.getTopLeft(share).dy,
        greaterThan(tester.getBottomLeft(find.byTooltip('Pause')).dy),
      );
      await tester.tap(share);
      expect(shared, same(a));
      await app.player.next();
      await tester.pumpAndSettle();
      await tester.tap(share);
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
      Finder label(String value) =>
          find.descendant(of: speed, matching: find.text(value));
      expect(label('1x'), findsOneWidget);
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
      expect(label('1.75x'), findsOneWidget);
      expect(app.engine.rate, 1.75);
      expect(app.engine.sourceCalls, [a.filePath]);
      expect(app.player.isPlaying, isTrue);
      expect((await app.library.store.loadPlayer())?.speed, 1.75);

      await tester.tap(find.byTooltip('Close playback speed'));
      await tester.pumpAndSettle();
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
      await _selectTrackAction(tester, a.title, 'Edit details');
      expect(find.text('Edit Details'), findsOneWidget);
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
    'invalid metadata shows inline errors and cancel discards the draft',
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
      await _selectTrackAction(tester, a.title, 'Edit details');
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
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text(a.title), findsOneWidget);
      expect(app.library.tracks.single.year, 2024);
      expect(app.library.tracks.single.trackNumber, 7);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the editor keeps the draft when saving fails', (tester) async {
    var attempts = 0;
    TrackDetailsEdit? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showEditTrackDetailsDialog(
                context,
                a,
                onSave: (edit) async {
                  if (++attempts == 1) throw StateError('Test save failure');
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
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Details'), findsNothing);
    expect(saved?.title, 'Retained draft');
  });

  for (final width in [320.0, 680.0]) {
    testWidgets(
      'edit details keeps cover actions beside the preview at $width px',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 568);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
        final track = a.copyWith(artPath: 'art/original.png');
        await _pumpApp(tester, [track]);
        await _selectTrackAction(tester, track.title, 'Edit details');

        final panel = find.descendant(
          of: find.byType(Dialog),
          matching: find.byWidgetPredicate(
            (widget) => widget is Material && widget.type == MaterialType.card,
          ),
        );
        expect(tester.getSize(panel).width, width == 320 ? 296 : 480);
        final preview = tester.getRect(
          find.byKey(const ValueKey('cover-preview')),
        );
        expect(preview.width, width == 320 ? 64 : 80);
        for (final action in [
          find.widgetWithText(OutlinedButton, 'Change cover'),
          find.widgetWithText(TextButton, 'Remove cover'),
        ]) {
          final button = tester.getRect(action);
          expect(action.hitTestable(), findsOneWidget);
          expect(button.left, greaterThan(preview.right));
          expect(button.top, lessThan(preview.bottom));
          expect(button.bottom, greaterThan(preview.top));
          expect(button.height, greaterThanOrEqualTo(44));
        }

        final yearField = _metadataField('Year');
        final numberField = _metadataField('Track number');
        await tester.ensureVisible(numberField);
        await tester.pumpAndSettle();
        final year = tester.getRect(yearField);
        final number = tester.getRect(numberField);
        if (width == 320) {
          expect(number.left, year.left);
          expect(number.top, greaterThan(year.bottom));
        } else {
          expect(number.left, greaterThan(year.right));
          expect(number.top, year.top);
        }
        if (width == 320) {
          final semantics = tester.ensureSemantics();
          try {
            final title = _metadataField('Title');
            await tester.ensureVisible(title);
            await tester.showKeyboard(title);
            await tester.pumpAndSettle();
            expect(find.bySemanticsLabel(RegExp(r'\bTitle\b')), findsWidgets);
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
      },
    );
  }

  testWidgets('cover removal previews fallback and only persists on Save', (
    tester,
  ) async {
    final track = a.copyWith(artPath: 'art/original.png');
    final app = await _pumpApp(tester, [track]);
    await tester.tap(find.text(track.title));
    await tester.pumpAndSettle();
    final preview = find.byKey(const ValueKey('cover-preview'));
    Future<void> markForRemoval() async {
      await _selectTrackAction(tester, track.title, 'Edit details');
      expect(tester.widget<Artwork>(preview).path, track.artPath);
      await tester.tap(find.text('Remove cover'));
      await tester.pumpAndSettle();
      expect(tester.widget<Artwork>(preview).path, isNull);
      expect(find.text('Remove cover'), findsNothing);
    }

    await markForRemoval();
    await tester.tap(find.text('Cancel'));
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
    await _selectTrackAction(tester, a.title, 'Edit details');
    final change = find.widgetWithText(OutlinedButton, 'Change cover');
    final preview = find.byKey(const ValueKey('cover-preview'));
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

  testWidgets('track menu still plays, changes favorites and removes tracks', (
    tester,
  ) async {
    final app = await _pumpApp(tester, [a]);
    await _selectTrackAction(tester, a.title, 'Play');
    expect(app.player.current?.id, a.id);
    expect(app.player.isPlaying, isTrue);

    await _selectTrackAction(tester, a.title, 'Unfavorite');
    expect(app.library.byId(a.id)?.favorite, isFalse);

    await _selectTrackAction(tester, a.title, 'Remove from library');
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(app.library.tracks, isEmpty);
    expect(app.player.current, isNull);
  });

  testWidgets('empty launch has four destinations and import action', (
    tester,
  ) async {
    await _pumpApp(tester, []);
    expect(find.text('No tracks yet'), findsOneWidget);
    expect(find.byKey(const ValueKey('mini-player')), findsNothing);
    await tester.tap(find.text('Import music'));
    await tester.pumpAndSettle();
    expect(find.text('Files stay on this device.'), findsOneWidget);
    await _nav(tester, 'Library');
    expect(find.text('Your library is empty'), findsOneWidget);
    await _nav(tester, 'Settings');
    expect(find.text('Appearance'), findsOneWidget);
    await _nav(tester, 'Tracks');
    expect(find.text('No tracks yet'), findsOneWidget);
  });

  testWidgets(
    'track search, filters, current indicator and filtered playback queue',
    (tester) async {
      final app = await _pumpApp(tester, [a, b, c]);
      await tester.enterText(find.byType(TextField), '  mira NORTH ');
      await tester.pumpAndSettle();
      expect(find.text(a.title), findsNothing);
      expect(find.text(b.title), findsOneWidget);
      await tester.tap(find.byTooltip('Filter and sort tracks'));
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
      expect(find.text('Now playing'), findsOneWidget);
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

      await tester.tap(find.byTooltip('Repeat off'));
      await tester.pumpAndSettle();
      expect(app.player.repeat, RepeatMode.all);
      await tester.tap(find.byTooltip('Repeat all'));
      await tester.pumpAndSettle();
      expect(app.player.repeat, RepeatMode.one);
      await tester.tap(find.byTooltip('Shuffle off'));
      await tester.pumpAndSettle();
      expect(app.player.shuffle, isTrue);
      await tester.tap(find.byTooltip('Shuffle on'));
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
    await tester.tap(find.text('Choose files'));
    await tester.pump();
    expect(find.text('Fresh.wav'), findsNWidgets(2));
    final disabled = find.widgetWithText(FilledButton, 'Import 0 tracks');
    expect(tester.widget<FilledButton>(disabled).onPressed, isNull);
    importer.read.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('Duplicate'), findsOneWidget);
    expect(find.textContaining('Title: Fresh'), findsNWidgets(2));
    expect(find.textContaining('Artist: Rina'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Edit metadata for Fresh.wav'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Title'),
      'Fresh Edit',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import 1 track'));
    await tester.pumpAndSettle();
    expect(app.library.tracks.single.title, 'Fresh Edit');
    await _nav(tester, 'Tracks');
    expect(find.text('Fresh Edit'), findsOneWidget);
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
      await _pumpApp(tester, [track, b, c]);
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
        for (final label in ['Tracks', 'Library', 'Import', 'Settings'])
          _navDestination(label),
      ], gap: 8);
      await _nav(tester, 'Library');
      await tester.tap(find.text('Albums'));
      await tester.pumpAndSettle();
      await _nav(tester, 'Import');
      await _nav(tester, 'Settings');
      expect(_themeDropdown.hitTestable(), findsOneWidget);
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
      final barBounds = tester.getRect(bar);
      final timerTop = tester.getTopLeft(find.text('0:00')).dy;
      expect(barBounds.height, 32);
      expect(
        timerTop - (barBounds.center.dy + seekBar.trackHeight / 2),
        moreOrLessEquals(compact ? 14.5 : 16.5),
      );
      final actions = [
        for (final action in ['share', 'equalizer', 'speed'])
          find.byKey(ValueKey('full-player-$action')),
      ];
      for (final action in actions) {
        expect(action.hitTestable(), findsOneWidget);
      }
      _expectSeparatedControls(tester, actions, gap: AppSpacing.s);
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
          'Shuffle off',
          'Previous track',
          'Pause',
          'Next track',
          'Repeat off',
        ])
          _inFullPlayer(find.byTooltip(tooltip)),
      ]);
      expect(find.text('View all').hitTestable(), findsOneWidget);
      await tester.tap(find.text('View all'));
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
      await _pumpApp(tester, [a, b, c]);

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
      expect(
        tester.getSize(find.byKey(const ValueKey('library-sort'))).height,
        moreOrLessEquals(librarySearch),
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
    await _pumpApp(tester, []);
    final nav = find.byType(AppBottomNav);
    expect(find.descendant(of: nav, matching: find.byType(Text)), findsNothing);

    void expectDestination(String name, {required bool selected}) {
      final destination = _navDestination(name);
      final icon = tester.widget<Icon>(
        find.descendant(of: destination, matching: find.byType(Icon)),
      );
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
    await _nav(tester, 'Library');
    expectDestination('Tracks', selected: false);
    expectDestination('Library', selected: true);
    expectDestination('Settings', selected: false);
    await _nav(tester, 'Settings');
    expectDestination('Settings', selected: true);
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
    ThemeMode? selected() =>
        tester.state<FormFieldState<ThemeMode>>(_themeDropdown).value;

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
    await tester.tap(find.byTooltip('Filter and sort tracks'));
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

  testWidgets('the theme dropdown is labeled and supports keyboard selection', (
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

      bool dropdownHasFocus() =>
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<DropdownButton<ThemeMode>>() !=
          null;
      for (var i = 0; i < 6 && !dropdownHasFocus(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(dropdownHasFocus(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Dark').hitTestable(), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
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
      Curves.easeOut,
    );
    expect(
      tester.widget<MaterialApp>(material).themeAnimationDuration,
      const Duration(milliseconds: 220),
    );
    await _selectTheme(tester, 'Dark');
    await tester.pump();
    expect(background(), AppPalette.light.background);
    await tester.pump(const Duration(milliseconds: 110));
    expect(
      background(),
      isNot(anyOf(AppPalette.light.background, AppPalette.dark.background)),
    );
    await tester.pumpAndSettle();
    expect(background(), AppPalette.dark.background);
    expect(find.text('Theme preference could not be saved.'), findsOneWidget);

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
      final playAll = find.text('Play all');
      final backdropPoint = tester.getCenter(playAll);
      final backgroundColor = tester.element(playAll).palette.background;
      expect(playAll.hitTestable(), findsOneWidget);
      expect(find.semantics.byLabel('Play all'), findsOne);
      await _openPlayer(tester, a.title);

      final surface = _inFullPlayer(find.byType(Scaffold));
      final start = tester.getTopLeft(surface).dy;
      final pull = await tester.startGesture(
        tester.getCenter(find.text('Now playing')),
      );
      await pull.moveBy(const Offset(0, 24));
      await tester.pump(const Duration(milliseconds: 100));
      await pull.moveBy(const Offset(0, 65));
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.getTopLeft(surface).dy, greaterThan(backdropPoint.dy));
      expect(playAll, findsOneWidget);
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
      expect(playAll.hitTestable(), findsNothing);
      expect(find.semantics.byLabel('Play all'), findsNothing);
      await tester.tapAt(backdropPoint);
      expect(app.engine.sourceCalls, [a.filePath]);

      await pull.up();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(surface).dy, start);
      expect(find.text('Now playing'), findsOneWidget);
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
    await tester.flingFrom(
      tester.getCenter(find.text('Now playing')),
      const Offset(0, 55),
      1200,
    );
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

    final header = find.text('Now playing');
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
