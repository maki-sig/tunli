import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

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
      unawaited(_update(control.read));
    }
  }

  Future<void> _update(Future<EqualizerSettings?> Function() change) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final settings = await change();
      if (mounted) setState(() => _settings = settings);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Equalizer settings could not be updated.');
      }
    } finally {
      if (mounted) {
        setState(() {
          _draft.clear();
          _busy = false;
        });
      }
    }
  }

  Future<void> _openSettings() async {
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
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.edge,
          AppSpacing.s,
          AppSpacing.edge,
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
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.s),
            if (control == null)
              ..._fallback()
            else if (settings == null && _busy)
              const Align(
                alignment: Alignment.centerLeft,
                child: SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else if (settings == null) ...[
              Text(
                'The equalizer is unavailable for this playback session.',
                style: context.metaText,
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => _update(control.read),
                  child: const Text('Try again'),
                ),
              ),
            ] else
              ..._controls(control, settings),
            if (_error case final message?) ...[
              const SizedBox(height: AppSpacing.s),
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: context.metaText.copyWith(
                    color: context.palette.error,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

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
        const SizedBox(height: AppSpacing.m),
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
    return [
      Text('Applies to Tunli playback.', style: context.metaText),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Enable equalizer'),
        value: settings.enabled,
        onChanged: _busy
            ? null
            : (enabled) => _update(() => control.setEnabled(enabled)),
      ),
      Text('Preset', style: context.metaText),
      DropdownButton<String>(
        isExpanded: true,
        value: settings.presets.contains(settings.preset)
            ? settings.preset
            : null,
        hint: const Text('Custom'),
        items: [
          for (final preset in settings.presets)
            DropdownMenuItem(value: preset, child: Text(preset)),
        ],
        onChanged: _busy
            ? null
            : (preset) {
                if (preset != null) _update(() => control.setPreset(preset));
              },
      ),
      for (final (index, band) in settings.bands.indexed) ...[
        const SizedBox(height: AppSpacing.s),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(_frequency(band.frequency), style: context.metaText),
            Text(
              _level(_draft[index] ?? band.level.toDouble()),
              style: context.metaText,
            ),
          ],
        ),
        Semantics(
          label: _frequency(band.frequency),
          child: Slider(
            min: settings.minLevel.toDouble(),
            max: settings.maxLevel.toDouble(),
            divisions: math.max(
              1,
              (settings.maxLevel - settings.minLevel) ~/ 100,
            ),
            value: (_draft[index] ?? band.level.toDouble()).clamp(
              settings.minLevel.toDouble(),
              settings.maxLevel.toDouble(),
            ),
            semanticFormatterCallback: _level,
            onChanged: _busy
                ? null
                : (level) => setState(() => _draft[index] = level),
            onChangeEnd: (level) =>
                _update(() => control.setBand(index, level.round())),
          ),
        ),
      ],
    ];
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
