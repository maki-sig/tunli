import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'core/app_scope.dart';
import 'core/constants.dart';
import 'core/theme.dart';
import 'data/import_service.dart';
import 'playback/player_controller.dart';
import 'screens/home_shell.dart';
import 'state/library_controller.dart';
import 'state/settings_controller.dart';

class TunliApp extends StatefulWidget {
  const TunliApp({
    super.key,
    required this.library,
    required this.player,
    required this.settings,
    this.importer,
    this.debounce = searchDebounce,
  });

  final LibraryController library;
  final PlayerController player;
  final SettingsController settings;
  final ImportService? importer;
  final Duration debounce;

  @override
  State<TunliApp> createState() => _TunliAppState();
}

class _TunliAppState extends State<TunliApp> with WidgetsBindingObserver {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  late final _importer = widget.importer ?? ImportService(widget.library);
  late final _lightTheme = buildLightTheme();
  late final _darkTheme = buildDarkTheme();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.library.addListener(_showMessages);
    widget.player.addListener(_showMessages);
    _showMessages();
  }

  void _showMessages() {
    final messages = [
      ...widget.library.store.warnings,
      ?widget.library.takeWarning(),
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
    switch (state) {
      case AppLifecycleState.resumed:
        return;
      case AppLifecycleState.paused:
        if (Platform.isAndroid || Platform.isIOS) {
          unawaited(widget.player.pauseForBackground());
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        break;
    }
    unawaited(widget.library.flush());
    unawaited(widget.player.onInactive());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.player.removeListener(_showMessages);
    widget.library.removeListener(_showMessages);
    widget.player.dispose();
    widget.library.dispose();
    widget.settings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScope(
    library: widget.library,
    player: widget.player,
    importer: _importer,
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
