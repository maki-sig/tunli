import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_scope.dart';
import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/settings_store.dart';
import '../state/settings_controller.dart';
import '../state/library_controller.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.storageBusy});

  final ValueNotifier<bool> storageBusy;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static const _contentWidth = 720.0;

  Object? _storageSnapshot;
  Future<int>? _storage;
  int? _crossfadePreview;
  late final _packageInfo = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final appearance = _appearanceSection(context, settings);
        final crossfade = _crossfadeSection(context, settings);
        return Center(
          child: ConstrainedBox(
            key: const ValueKey('settings-content'),
            constraints: const BoxConstraints(maxWidth: _contentWidth),
            child: LayoutBuilder(
              builder: (context, constraints) => ListView(
                padding: const EdgeInsets.all(AppSpacing.edge),
                children: [
                  Semantics(
                    header: true,
                    child: const Text('Settings', style: pageTitle),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  if (constraints.maxWidth >= 700)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: appearance),
                        const SizedBox(width: AppSpacing.l),
                        Expanded(child: crossfade),
                      ],
                    )
                  else ...[
                    appearance,
                    const SizedBox(height: AppSpacing.xl),
                    crossfade,
                  ],
                  if (settings.saveFailed) ...[
                    const SizedBox(height: AppSpacing.s),
                    Wrap(
                      spacing: AppSpacing.s,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            'Settings could not be saved.',
                            style: context.metaText.copyWith(
                              color: context.palette.error,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: settings.retrySave,
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: AppSpacing.xl),
                  _storageSection(context),
                  const SizedBox(height: AppSpacing.xl),
                  _aboutSection(context),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _appearanceSection(
    BuildContext context,
    SettingsController settings,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        header: true,
        child: Text('Appearance', style: context.sectionText),
      ),
      const SizedBox(height: AppSpacing.s),
      Semantics(
        label: 'Theme',
        child: SegmentedButton<ThemeMode>(
          key: const ValueKey('settings-theme-mode'),
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: ThemeMode.system, label: Text('System')),
            ButtonSegment(value: ThemeMode.light, label: Text('Light')),
            ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
          ],
          selected: {settings.themeMode},
          onSelectionChanged: (selection) =>
              settings.setThemeMode(selection.single),
        ),
      ),
    ],
  );

  Widget _crossfadeSection(BuildContext context, SettingsController settings) {
    final seconds = _crossfadePreview ?? settings.crossfadeSeconds;
    final max = AppSettings.maxCrossfadeSeconds;
    String label(int value) => value == 0 ? 'Off' : '${value}s';

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text('Crossfade duration', style: context.sectionText),
              ),
            ),
            const SizedBox(width: AppSpacing.s),
            Text(
              label(seconds),
              style: context.metaText.copyWith(fontFeatures: tabularFigures),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s),
        SizedBox(
          width: double.infinity,
          child: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.l,
                vertical: AppSpacing.s,
              ),
              child: Semantics(
                label: 'Crossfade duration',
                child: Slider(
                  key: const ValueKey('settings-crossfade'),
                  value: seconds.toDouble(),
                  max: max.toDouble(),
                  divisions: max,
                  semanticFormatterCallback: (value) => label(value.round()),
                  onChanged: (value) =>
                      setState(() => _crossfadePreview = value.round()),
                  onChangeEnd: (value) {
                    setState(() => _crossfadePreview = null);
                    settings.setCrossfadeSeconds(value.round());
                  },
                ),
              ),
            ),
          ),
        ),
      ],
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
            style: context.palette.destructiveTextButtonStyle,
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

  Future<void> _openServiceWebsite(Uri website) async {
    try {
      if (await launchUrl(website, mode: LaunchMode.externalApplication)) {
        return;
      }
    } on PlatformException catch (_) {
      // The platform could not open the browser.
    } on MissingPluginException catch (_) {
      // URL launching is unavailable on this platform.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not open the website.')),
    );
  }

  Widget _aboutSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text('About', style: context.sectionText),
        ),
        const SizedBox(height: AppSpacing.s),
        SizedBox(
          width: double.infinity,
          child: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.l),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FutureBuilder<PackageInfo>(
                    future: _packageInfo,
                    builder: (context, snapshot) {
                      final version = snapshot.data?.version.trim();
                      if (version == null || version.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.s),
                        child: Text('Tunli $version', style: context.metaText),
                      );
                    },
                  ),
                  Text(
                    'Tunli is an offline music player for your personal collection. '
                    'Import audio files, organize tracks into playlists, and follow '
                    'along with synced lyrics.',
                    style: context.metaText,
                  ),
                  const SizedBox(height: AppSpacing.s),

                  Text('Developed by HelloKinaban', style: context.metaText),
                  const SizedBox(height: AppSpacing.l),
                  Semantics(
                    header: true,
                    child: Text(
                      'Third-party services',
                      style: context.metaText,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s),
                  _serviceCredit(
                    context,
                    name: 'LRCLIB',
                    description: 'Searches for plain and synced lyrics.',
                    url: 'https://lrclib.net/',
                  ),
                  const SizedBox(height: AppSpacing.s),
                  _serviceCredit(
                    context,
                    name: 'YTMP3',
                    description: 'Converts YouTube links to audio for import.',
                    url: 'https://ytmp3.ge/',
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _serviceCredit(
    BuildContext context, {
    required String name,
    required String description,
    required String url,
  }) {
    void open() => _openServiceWebsite(Uri.parse(url));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          style: context.metaText.copyWith(fontWeight: FontWeight.w600),
        ),
        Text(description, style: context.metaText),
        Semantics(
          link: true,
          onTap: open,
          child: InkWell(
            onTap: open,
            excludeFromSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.s),
              child: Text(
                url,
                style: context.metaText.copyWith(
                  color: context.palette.primary,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ),
        ),
      ],
    );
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
            SizedBox(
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
          ],
        );
      },
    );
  }
}
