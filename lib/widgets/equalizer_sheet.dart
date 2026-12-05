import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../playback/equalizer.dart';

Future<void> openEqualizerSheet(
  BuildContext context,
  EqualizerControl? control,
) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  sheetAnimationStyle: modalAnimation(context),
  builder: (_) => _EqualizerSheet(control: control),
);

class _EqualizerSheet extends StatefulWidget {
  const _EqualizerSheet({required this.control});

  final EqualizerControl? control;

  @override
  State<_EqualizerSheet> createState() => _EqualizerSheetState();
}

class _EqualizerSheetState extends State<_EqualizerSheet> {
  EqualizerSettings? _settings;
  final _draft = <int, double>{};
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.control case final control?) {
      unawaited(_read(control));
    }
  }

  Future<void> _read(EqualizerControl control) =>
      _update(control.read, 'Equalizer settings could not be loaded.');

  Future<void> _update(
    Future<EqualizerSettings?> Function() change,
    String failureMessage,
  ) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    var settings = _settings;
    String? error;
    try {
      settings = await change();
    } catch (_) {
      error = failureMessage;
    }
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _error = error;
      _draft.clear();
      _busy = false;
    });
  }

  Future<void> _openSettings() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final opened = await _launchSoundSettings(defaultTargetPlatform);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!opened) _error = 'Sound settings could not be opened.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final control = widget.control;
    final settings = _settings;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .72,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.l,
            AppSpacing.s,
            AppSpacing.l,
            AppSpacing.l,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: const Text('Equalizer', style: dialogTitle),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close equalizer',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              if (_error case final message?) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: context.metaText.copyWith(
                      color: context.palette.error,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
              ],
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (control == null)
                        ..._fallback()
                      else if (settings == null)
                        _availability(control)
                      else
                        ..._controls(control, settings),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _availability(EqualizerControl control) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: controlHeight * 2),
    child: _busy
        ? Semantics(
            liveRegion: true,
            child: Wrap(
              alignment: WrapAlignment.center,
              runAlignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.s,
              children: [
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                Text('Loading equalizer…', style: context.metaText),
              ],
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'The equalizer is unavailable for this playback session.',
                style: context.metaText,
              ),
              TextButton(
                onPressed: () => _read(control),
                child: const Text('Try again'),
              ),
            ],
          ),
  );

  List<Widget> _fallback() {
    final hasSoundSettings = switch (defaultTargetPlatform) {
      TargetPlatform.windows ||
      TargetPlatform.macOS ||
      TargetPlatform.linux => true,
      _ => false,
    };
    return [
      Text(
        'In-app equalizer bands are available on supported Android devices.',
        style: context.metaText,
      ),
      if (hasSoundSettings) ...[
        const SizedBox(height: AppSpacing.s),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: _busy ? null : _openSettings,
            child: const Text('Open sound settings'),
          ),
        ),
      ],
    ];
  }

  List<Widget> _controls(EqualizerControl control, EqualizerSettings settings) {
    void setEnabled(bool enabled) => _update(
      () => control.setEnabled(enabled),
      enabled
          ? 'The equalizer could not be enabled.'
          : 'The equalizer could not be disabled.',
    );

    return [
      Text('Applies to Tunli playback.', style: context.metaText),
      MergeSemantics(
        child: InkWell(
          canRequestFocus: false,
          excludeFromSemantics: true,
          overlayColor: context.palette.inkOverlay,
          onTap: _busy ? null : () => setEnabled(!settings.enabled),
          child: Row(
            children: [
              const Expanded(child: Text('Enable equalizer', style: bodyText)),
              Switch.adaptive(
                value: settings.enabled,
                onChanged: _busy ? null : setEnabled,
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.xs),
      _preset(control, settings),
      if (settings.bands.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.m),
        _bands(control, settings),
      ],
    ];
  }

  Widget _preset(EqualizerControl control, EqualizerSettings settings) {
    final palette = context.palette;
    return Row(
      children: [
        ExcludeSemantics(child: Text('Preset', style: context.metaText)),
        const SizedBox(width: AppSpacing.m),
        Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: palette.background,
              border: Border.all(color: palette.lineStrong),
              borderRadius: AppRadius.standard,
            ),
            child: SizedBox(
              height: controlHeight,
              child: MergeSemantics(
                child: Semantics(
                  label: 'Preset',
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      isDense: true,
                      isExpanded: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.m,
                      ),
                      dropdownColor: palette.raised,
                      borderRadius: AppRadius.standard,
                      style: bodyText.copyWith(color: palette.text),
                      value: settings.presets.contains(settings.preset)
                          ? settings.preset
                          : null,
                      hint: const Text('Custom'),
                      items: [
                        for (final preset in settings.presets)
                          DropdownMenuItem(
                            value: preset,
                            child: Text(
                              preset,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: _busy
                          ? null
                          : (preset) {
                              if (preset != null) {
                                _update(
                                  () => control.setPreset(preset),
                                  'The equalizer preset could not be applied.',
                                );
                              }
                            },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _bands(EqualizerControl control, EqualizerSettings settings) {
    final palette = context.palette;
    final accent = settings.enabled ? palette.primary : palette.muted;

    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        activeTrackColor: accent,
        inactiveTrackColor: palette.lineStrong,
        thumbColor: accent,
        overlayColor: accent.withValues(alpha: .08),
      ),
      child: Column(
        spacing: AppSpacing.s,
        children: [
          for (var index = 0; index < settings.bands.length; index++)
            _band(control, settings, index),
        ],
      ),
    );
  }

  Widget _band(
    EqualizerControl control,
    EqualizerSettings settings,
    int index,
  ) {
    final band = settings.bands[index];
    final min = settings.minLevel.toDouble();
    final max = settings.maxLevel.toDouble();
    final level = (_draft[index] ?? band.level.toDouble()).clamp(min, max);
    final frequency = _frequency(band.frequency);

    return Column(
      children: [
        ExcludeSemantics(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(frequency, style: context.metaText),
              Text(
                _level(level),
                style: context.metaText.copyWith(fontFeatures: tabularFigures),
                textAlign: TextAlign.end,
              ),
            ],
          ),
        ),
        SizedBox(
          height: controlHeight,
          child: Slider(
            min: min,
            max: max,
            divisions: math.max(
              1,
              (settings.maxLevel - settings.minLevel) ~/ 100,
            ),
            value: level,
            label: frequency,
            showValueIndicator: ShowValueIndicator.never,
            semanticFormatterCallback: _level,
            onChanged: _busy
                ? null
                : (value) => setState(() => _draft[index] = value),
            onChangeEnd: (value) => _update(
              () => control.setBand(index, value.round()),
              'The $frequency band could not be updated.',
            ),
          ),
        ),
      ],
    );
  }

  String _level(double level) =>
      '${level > 0 ? '+' : ''}${(level / 100).toStringAsFixed(1)} dB';

  String _frequency(int millihertz) {
    final hz = millihertz / 1000;
    return hz < 1000
        ? '${hz.round()} Hz'
        : '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)} kHz';
  }
}

Future<bool> _launchSoundSettings(TargetPlatform platform) async {
  if (platform == TargetPlatform.windows) {
    try {
      await Process.start('explorer.exe', [
        'ms-settings:sound',
      ], mode: ProcessStartMode.detached);
      return true;
    } on ProcessException {
      return false;
    }
  }

  final commands = switch (platform) {
    TargetPlatform.macOS => [
      ['open', 'x-apple.systempreferences:com.apple.Sound-Settings.extension'],
      ['open', 'x-apple.systempreferences:com.apple.preference.sound'],
      ['open', '-a', 'System Settings'],
    ],
    TargetPlatform.linux => [
      ['gnome-control-center', 'sound'],
      ['systemsettings', 'kcm_pulseaudio'],
      ['pavucontrol'],
      ['xfce4-mixer'],
    ],
    _ => <List<String>>[],
  };
  for (final command in commands) {
    try {
      final process = await Process.start(command.first, command.sublist(1));
      unawaited(process.stdout.drain<void>());
      unawaited(process.stderr.drain<void>());
      final exitCode = await process.exitCode.timeout(
        const Duration(milliseconds: 500),
        onTimeout: () => 0,
      );
      if (exitCode == 0) return true;
    } on ProcessException {
      // Try another installed sound control panel.
    }
  }
  return false;
}
