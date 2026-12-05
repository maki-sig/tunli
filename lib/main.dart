import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/library_store.dart';
import 'data/settings_store.dart';
import 'playback/audio_engine.dart';
import 'playback/media_audio_handler.dart';
import 'playback/player_controller.dart';
import 'screens/startup_screen.dart';
import 'state/library_controller.dart';
import 'state/playlist_controller.dart';
import 'state/settings_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const StartupScreen(initialize: _initializeApp));
}

Future<TunliApp> _initializeApp() async {
  final store = await FileLibraryStore.create();
  final settings = SettingsController(FileSettingsStore(store.directory));
  await settings.load();
  final library = LibraryController(store);
  await library.load();
  final playlists = PlaylistController(store, library);
  await playlists.load();
  final session = Platform.isAndroid || Platform.isIOS
      ? await AudioSession.instance
      : null;
  await session?.configure(
    const AudioSessionConfiguration.music().copyWith(
      androidWillPauseWhenDucked: true,
    ),
  );
  final player = PlayerController(
    AudioPlayersEngine(
      androidAudioSession: Platform.isAndroid ? session : null,
    ),
    library,
    audioSession: session,
  );
  player.crossfadeDuration = Duration(seconds: settings.crossfadeSeconds);
  await player.restore();
  if (session != null) {
    // Publish the restored queue and position before accepting remote commands.
    await AudioService.init(
      builder: () => MediaAudioHandler(
        player,
        onPlaybackReleased: Platform.isAndroid ? _exitPlaybackForeground : null,
      ),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.tunli.playback',
        androidNotificationChannelName: 'Playback',
        androidNotificationIcon: 'drawable/ic_stat_playback',
        // Use native media controls with Stop in the expanded notification.
        // Keep the paused notification pinned for lock-screen resume.
        androidStopForegroundOnPause: false,
        artDownscaleWidth: 512,
        artDownscaleHeight: 512,
      ),
    );
  }
  return TunliApp(
    library: library,
    playlists: playlists,
    player: player,
    settings: settings,
  );
}

Future<void> _exitPlaybackForeground() async {
  const channel = MethodChannel('com.tunli.playback/service');
  try {
    await channel.invokeMethod<void>('exitForeground');
  } on PlatformException catch (error) {
    debugPrint(
      'Could not clear the Android playback notification: ${error.message}',
    );
  }
}
