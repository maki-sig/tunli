import 'package:material_ui/material_ui.dart';

import '../widgets/app_bottom_nav.dart';
import '../widgets/mini_player.dart';
import 'import_page.dart';
import 'library_page.dart';
import 'playlists_page.dart';
import 'settings_page.dart';
import 'tracks_page.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.debounce});

  final Duration debounce;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  final _storageBusy = ValueNotifier(false);

  @override
  void dispose() {
    _storageBusy.dispose();
    super.dispose();
  }

  void _select(int index) {
    if (index == _index) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: true,
    body: SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: IndexedStack(
            index: _index,
            sizing: StackFit.expand,
            children: [
              TracksPage(
                active: _index == 0,
                debounce: widget.debounce,
                openImport: () => _select(3),
              ),
              LibraryPage(
                debounce: widget.debounce,
                active: _index == 1,
                openImport: () => _select(3),
              ),
              PlaylistsPage(debounce: widget.debounce, active: _index == 2),
              ImportPage(storageBusy: _storageBusy),
              SettingsPage(storageBusy: _storageBusy),
            ],
          ),
        ),
      ),
    ),
    bottomNavigationBar: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const MiniPlayer(),
        AppBottomNav(index: _index, onSelect: _select),
      ],
    ),
  );
}
