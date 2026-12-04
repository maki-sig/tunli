import 'package:material_ui/material_ui.dart';

import '../data/import_service.dart';
import '../data/lrclib_client.dart';
import '../playback/player_controller.dart';
import '../state/library_controller.dart';
import '../state/player_lyrics_session.dart';
import '../state/playlist_controller.dart';
import '../state/settings_controller.dart';

class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.library,
    required this.playlists,
    required this.player,
    required this.playerLyrics,
    required this.importer,
    this.lrclibClient,
    required this.settings,
    required super.child,
  });

  final LibraryController library;
  final PlaylistController playlists;
  final PlayerController player;
  final PlayerLyricsSession playerLyrics;
  final ImportService importer;
  final LrclibClient? lrclibClient;
  final SettingsController settings;

  static AppScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!;

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      library != oldWidget.library ||
      playlists != oldWidget.playlists ||
      player != oldWidget.player ||
      playerLyrics != oldWidget.playerLyrics ||
      importer != oldWidget.importer ||
      lrclibClient != oldWidget.lrclibClient ||
      settings != oldWidget.settings;
}
