import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;
import 'package:tunli/app.dart';
import 'package:tunli/data/import_service.dart';
import 'package:tunli/data/library_store.dart';
import 'package:tunli/data/metadata_service.dart';
import 'package:tunli/models/player_snapshot.dart';
import 'package:tunli/models/track.dart';
import 'package:tunli/playback/player_controller.dart';
import 'package:tunli/screens/full_player_page.dart';
import 'package:tunli/state/library_controller.dart';
import 'package:tunli/widgets/app_bottom_nav.dart';
import 'package:tunli/widgets/queue_sheet.dart';
import 'package:tunli/widgets/ring_progress.dart';
import 'package:tunli/widgets/seek_bar.dart';

import 'support/fixtures.dart';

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

Future<
  ({PlayerController player, FakeAudioEngine engine, LibraryController library})
>
_pumpApp(
  WidgetTester tester,
  List<Track> tracks, {
  bool fakeImport = false,
  void Function(_FakeImport)? onImporter,
}) async {
  final library = LibraryController(InMemoryLibraryStore(tracks: tracks));
  await library.load();
  final engine = FakeAudioEngine();
  final player = PlayerController(engine, library);
  final importer = fakeImport ? _FakeImport(library) : null;
  if (importer != null) onImporter?.call(importer);
  await tester.pumpWidget(
    TunliApp(
      library: library,
      player: player,
      importer: importer,
      debounce: Duration.zero,
    ),
  );
  await tester.pumpAndSettle();
  return (player: player, engine: engine, library: library);
}

Future<void> _nav(WidgetTester tester, String name) async {
  await tester.tap(
    find.descendant(of: find.byType(AppBottomNav), matching: find.text(name)),
  );
  await tester.pumpAndSettle();
}

Future<void> _openPlayer(WidgetTester tester, String title) async {
  await tester.tap(
    find.descendant(
      of: find.byKey(const ValueKey('mini-player')),
      matching: find.text(title),
    ),
  );
  await tester.pumpAndSettle();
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

  testWidgets('empty launch has three destinations and import action', (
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
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(find.text(a.title), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).focusNode?.hasFocus,
        isTrue,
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
      await _nav(tester, 'Library');
      await tester.tap(find.text('Albums'));
      await tester.pumpAndSettle();
      await _nav(tester, 'Import');
      await _openPlayer(tester, track.title);
      expect(
        find.byKey(const ValueKey('full-player-progress')),
        findsOneWidget,
      );
      final bar = find.byKey(const ValueKey('full-player-progress'));
      final art = find.byKey(const ValueKey('full-player-artwork'));
      expect(
        tester.getRect(bar).top,
        greaterThanOrEqualTo(tester.getRect(art).bottom),
      );
      expect(
        find.descendant(
          of: find.byType(FullPlayerPage),
          matching: find.byType(RingProgress),
        ),
        findsNothing,
      );
      expect(find.text('View all').hitTestable(), findsOneWidget);
      await tester.tap(find.text('View all'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close queue').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('search actions match the search field height', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pumpApp(tester, [a, b, c]);

    final tracksSearch = tester
        .getSize(find.byKey(const ValueKey('tracks-search')))
        .height;
    final tracksFilter = tester
        .getSize(find.byKey(const ValueKey('tracks-filter')))
        .height;
    expect(tracksFilter, moreOrLessEquals(tracksSearch));

    await _nav(tester, 'Library');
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
  });

  testWidgets('keyboard focus traverses search, filter and sort', (
    tester,
  ) async {
    await _pumpApp(tester, [a, b, c]);
    await _nav(tester, 'Library');
    final search = tester.widget<TextField>(find.byType(TextField));
    for (var i = 0; i < 5 && !search.focusNode!.hasFocus; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    expect(search.focusNode!.hasFocus, isTrue);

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
