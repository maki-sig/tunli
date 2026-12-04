import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'core/app_scope.dart';
import 'core/constants.dart';
import 'core/theme.dart';
import 'data/import_service.dart';
import 'data/lrclib_client.dart';
import 'playback/player_controller.dart';
import 'screens/home_shell.dart';
import 'state/library_controller.dart';
import 'state/player_lyrics_session.dart';
import 'state/playlist_controller.dart';
import 'state/settings_controller.dart';

class TunliApp extends StatefulWidget {
  const TunliApp({
    super.key,
    required this.library,
    required this.playlists,
    required this.player,
    required this.settings,
    this.importer,
    this.lrclibClient,
    this.debounce = searchDebounce,
  });

  final LibraryController library;
  final PlaylistController playlists;
  final PlayerController player;
  final SettingsController settings;
  final ImportService? importer;
  final LrclibClient? lrclibClient;
  final Duration debounce;

  @override
  State<TunliApp> createState() => _TunliAppState();
}

class _TunliAppState extends State<TunliApp> with WidgetsBindingObserver {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  final _playerLyrics = PlayerLyricsSession();
  late final _importer = widget.importer ?? ImportService(widget.library);
  LrclibClient? _ownedLrclibClient;
  late final _lightTheme = buildLightTheme();
  late final _darkTheme = buildDarkTheme();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.library.addListener(_showMessages);
    widget.playlists.addListener(_showMessages);
    widget.player.addListener(_showMessages);
    widget.settings.addListener(_applyPlaybackSettings);
    _applyPlaybackSettings();
    _showMessages();
  }

  void _applyPlaybackSettings() {
    widget.player.crossfadeDuration = Duration(
      seconds: widget.settings.crossfadeSeconds,
    );
  }

  void _showMessages() {
    _playerLyrics.updateTrack(widget.player.current);
    final messages = [
      ...widget.library.store.warnings,
      ?widget.library.takeWarning(),
      ?widget.playlists.takeWarning(),
      ?widget.player.takeError(),
    ];
    widget.library.store.warnings.clear();
    if (messages.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final message in messages) {
        _messenger.currentState?.showSnackBar(SnackBar(content: Text(message)));
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    unawaited(widget.library.flush());
    unawaited(widget.player.onInactive());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.player.removeListener(_showMessages);
    widget.settings.removeListener(_applyPlaybackSettings);
    widget.library.removeListener(_showMessages);
    widget.playlists.removeListener(_showMessages);
    widget.player.dispose();
    widget.playlists.dispose();
    widget.library.dispose();
    widget.settings.dispose();
    _ownedLrclibClient?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScope(
    library: widget.library,
    playlists: widget.playlists,
    player: widget.player,
    importer: _importer,
    lrclibClient:
        widget.lrclibClient ?? (_ownedLrclibClient ??= LrclibClient()),
    playerLyrics: _playerLyrics,
    settings: widget.settings,
    child: ValueListenableBuilder<ThemeMode>(
      valueListenable: widget.settings.themeModeChanges,
      child: HomeShell(debounce: widget.debounce),
      builder: (context, mode, home) {
        final reduceMotion =
            MediaQuery.maybeDisableAnimationsOf(context) ??
            WidgetsBinding
                .instance
                .platformDispatcher
                .accessibilityFeatures
                .disableAnimations;
        return MaterialApp(
          title: 'Tunli',
          debugShowCheckedModeBanner: false,
          scaffoldMessengerKey: _messenger,
          theme: _lightTheme,
          darkTheme: _darkTheme,
          themeMode: mode,
          themeAnimationDuration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 200),
          themeAnimationCurve: Curves.fastOutSlowIn,
          home: home,
        );
      },
    ),
  );
}
