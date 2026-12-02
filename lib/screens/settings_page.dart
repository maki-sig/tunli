import 'package:material_ui/material_ui.dart';

import '../core/app_scope.dart';
import '../core/theme.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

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
          ],
        );
      },
    );
  }
}
