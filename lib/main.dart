import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/library_store.dart';
import 'data/settings_store.dart';
import 'playback/audio_engine.dart';
import 'playback/media_audio_handler.dart';
import 'playback/player_controller.dart';
import 'state/library_controller.dart';
import 'state/settings_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await FileLibraryStore.create();
  final settings = SettingsController(FileSettingsStore(store.directory));
  await settings.load();
  final library = LibraryController(store);
  await library.load();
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
  await player.restore();
  if (session != null) {
    // Publish the restored queue and position before accepting remote commands.
    await AudioService.init(
      builder: () => MediaAudioHandler(player),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.tunli.playback',
        androidNotificationChannelName: 'Playback',
        androidNotificationIcon: 'drawable/ic_stat_playback',
        // Keep lock-screen resume eligible to request focus on Android 15+.
        // Explicit stop or removing the app task tears down the service.
        androidStopForegroundOnPause: false,
        artDownscaleWidth: 512,
        artDownscaleHeight: 512,
      ),
    );
  }
  runApp(TunliApp(library: library, player: player, settings: settings));
}
