import 'package:flutter/services.dart';

class EqualizerSettings {
  const EqualizerSettings({
    required this.enabled,
    required this.preset,
    required this.presets,
    required this.minLevel,
    required this.maxLevel,
    required this.bands,
  });

  final bool enabled;
  final String? preset;
  final List<String> presets;
  final int minLevel, maxLevel;
  final List<({int frequency, int level})> bands;
}

abstract interface class EqualizerControl {
  Future<EqualizerSettings?> read();
  Future<EqualizerSettings?> setEnabled(bool enabled);
  Future<EqualizerSettings?> setPreset(String preset);
  Future<EqualizerSettings?> setBand(int index, int level);
}

class CachedEqualizer implements EqualizerControl {
  CachedEqualizer(this._control);

  final EqualizerControl _control;
  EqualizerSettings? lastKnown;

  Future<EqualizerSettings?> _remember(
    Future<EqualizerSettings?> change,
  ) async {
    final settings = await change;
    if (settings != null) lastKnown = settings;
    return settings;
  }

  @override
  Future<EqualizerSettings?> read() => _remember(_control.read());

  @override
  Future<EqualizerSettings?> setEnabled(bool enabled) =>
      _remember(_control.setEnabled(enabled));

  @override
  Future<EqualizerSettings?> setPreset(String preset) =>
      _remember(_control.setPreset(preset));

  @override
  Future<EqualizerSettings?> setBand(int index, int level) =>
      _remember(_control.setBand(index, level));
}

Future<EqualizerSettings?> applyEqualizerBands(
  EqualizerControl control,
  EqualizerSettings current,
  List<({int frequency, int level})> bands,
) async {
  final byFrequency = {for (final band in bands) band.frequency: band.level};
  EqualizerSettings? updated = current;
  for (final (index, band) in current.bands.indexed) {
    final level =
        byFrequency[band.frequency] ??
        (index < bands.length ? bands[index].level : null);
    if (level == null) continue;
    final target = level.clamp(current.minLevel, current.maxLevel);
    if (target != band.level) {
      updated = await control.setBand(index, target);
      if (updated == null) return null;
    }
  }
  return updated;
}

class AndroidEqualizer implements EqualizerControl {
  const AndroidEqualizer(String playerId)
    : _playerId = playerId,
      _activePlayerId = null;

  const AndroidEqualizer.follow(String Function() activePlayerId)
    : _playerId = null,
      _activePlayerId = activePlayerId;

  final String? _playerId;
  final String Function()? _activePlayerId;

  String get playerId => _activePlayerId?.call() ?? _playerId!;
  static const _channel = MethodChannel('xyz.luan/audioplayers');

  @override
  Future<EqualizerSettings?> read() => _call('getEqualizer');

  @override
  Future<EqualizerSettings?> setEnabled(bool enabled) =>
      _call('setEqualizerEnabled', {'enabled': enabled});

  @override
  Future<EqualizerSettings?> setPreset(String preset) =>
      _call('setEqualizerPreset', {'preset': preset});

  @override
  Future<EqualizerSettings?> setBand(int index, int level) =>
      _call('setEqualizerBand', {'index': index, 'level': level});

  Future<EqualizerSettings?> _call(
    String method, [
    Map<String, Object?> arguments = const {},
  ]) async {
    final value = await _channel.invokeMapMethod<String, Object?>(method, {
      'playerId': playerId,
      ...arguments,
    });
    if (value == null) return null;
    return EqualizerSettings(
      enabled: value['enabled'] as bool,
      preset: value['preset'] as String?,
      presets: (value['presets'] as List).cast<String>(),
      minLevel: value['minLevel'] as int,
      maxLevel: value['maxLevel'] as int,
      bands: [
        for (final band in (value['bands'] as List).cast<Map>())
          (frequency: band['frequency'] as int, level: band['level'] as int),
      ],
    );
  }
}
