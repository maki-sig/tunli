class EqPreset {
  const EqPreset({
    required this.id,
    required this.name,
    required this.enabled,
    required this.bands,
  });

  final String id, name;
  final bool enabled;
  // Frequencies use the native equalizer's millihertz unit.
  final List<({int frequency, int level})> bands;

  static EqPreset? fromJson(Object? value) {
    if (value
        case {
          'id': final String id,
          'name': final String name,
          'enabled': final bool enabled,
          'bands': final List<dynamic> bands,
        }
        when id.isNotEmpty && name.trim().isNotEmpty) {
      final valid = [
        for (final band in bands)
          if (band case [final int frequency, final int level]
              when frequency > 0)
            (frequency: frequency, level: level),
      ];
      if (valid.length == bands.length && valid.isNotEmpty) {
        return EqPreset(id: id, name: name, enabled: enabled, bands: valid);
      }
    }
    return null;
  }

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'enabled': enabled,
    'bands': [
      for (final band in bands) [band.frequency, band.level],
    ],
  };
}
