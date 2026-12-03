import 'package:material_ui/material_ui.dart';

import '../core/app_scope.dart';
import '../core/formatters.dart';
import '../core/theme.dart';
import '../state/library_controller.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.storageBusy});

  final ValueNotifier<bool> storageBusy;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  Object? _storageSnapshot;
  Future<int>? _storage;

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final palette = context.palette;
        return ListView(
          padding: const EdgeInsets.all(AppSpacing.edge),
          children: [
            Semantics(
              header: true,
              child: const Text('Settings', style: pageTitle),
            ),
            const SizedBox(height: AppSpacing.xl),
            Semantics(
              header: true,
              child: Text('Appearance', style: context.sectionText),
            ),
            const SizedBox(height: AppSpacing.s),
            Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: SizedBox(
                  width: double.infinity,
                  child: Semantics(
                    label: 'Theme',
                    child: SegmentedButton<ThemeMode>(
                      key: const ValueKey('settings-theme-mode'),
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.system,
                          label: Text('System'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          label: Text('Light'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          label: Text('Dark'),
                        ),
                      ],
                      selected: {settings.themeMode},
                      onSelectionChanged: (selection) =>
                          settings.setThemeMode(selection.single),
                    ),
                  ),
                ),
              ),
            ),
            if (settings.saveFailed) ...[
              const SizedBox(height: AppSpacing.s),
              Wrap(
                spacing: AppSpacing.s,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      'Theme preference could not be saved.',
                      style: context.metaText.copyWith(color: palette.error),
                    ),
                  ),
                  TextButton(
                    onPressed: () => settings.setThemeMode(settings.themeMode),
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.xl),
            _storageSection(context),
          ],
        );
      },
    );
  }

  Future<void> _removeAll(LibraryController library) async {
    if (widget.storageBusy.value || library.tracks.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      animationStyle: modalAnimation(context),
      builder: (context) => AlertDialog(
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
        contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        title: const Text('Remove all music?'),
        content: const Text(
          'All tracks and artwork stored by Tunli will be removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: context.palette.error),
            child: const Text('Remove all'),
          ),
        ],
      ),
    );
    if (!mounted ||
        confirmed != true ||
        widget.storageBusy.value ||
        library.tracks.isEmpty) {
      return;
    }
    widget.storageBusy.value = true;
    try {
      await library.removeAll();
    } catch (_) {
      library.reportWarning('The library could not be cleared.');
    } finally {
      if (mounted) widget.storageBusy.value = false;
    }
  }

  Widget _storageSection(BuildContext context) {
    final library = AppScope.of(context).library;
    return ListenableBuilder(
      listenable: Listenable.merge([library, widget.storageBusy]),
      builder: (context, _) {
        if (!identical(library.tracks, _storageSnapshot)) {
          _storageSnapshot = library.tracks;
          _storage = library.storageUsage();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text('Storage', style: context.sectionText),
            ),
            const SizedBox(height: AppSpacing.s),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: SizedBox(
                width: double.infinity,
                child: Card(
                  key: const ValueKey('settings-storage'),
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.l),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacing.m,
                      children: [
                        FutureBuilder<int>(
                          future: _storage,
                          builder: (context, snapshot) => Text(
                            '${countLabel(library.tracks.length, 'track')} · ${fileSizeLabel(snapshot.data ?? 0)}',
                            style: context.metaText.copyWith(
                              fontFeatures: tabularFigures,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed:
                              widget.storageBusy.value || library.tracks.isEmpty
                              ? null
                              : () => _removeAll(library),
                          style: TextButton.styleFrom(
                            foregroundColor: context.palette.muted,
                          ),
                          child: const Text('Remove all'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
