import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/library_store.dart';
import 'data/settings_store.dart';
import 'playback/audio_engine.dart';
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
  final player = PlayerController(AudioPlayersEngine(), library);
  await player.restore();
  runApp(TunliApp(library: library, player: player, settings: settings));
}
