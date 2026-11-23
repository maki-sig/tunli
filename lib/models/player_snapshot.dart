enum RepeatMode { off, all, one }

class PlayerSnapshot {
  const PlayerSnapshot({
    required this.queue,
    required this.baseQueue,
    required this.currentIndex,
    required this.position,
    required this.shuffle,
    required this.repeat,
    required this.queueTitle,
    this.speed = 1.0,
  });

  final List<String> queue, baseQueue;
  final int currentIndex;
  final Duration position;
  final bool shuffle;
  final RepeatMode repeat;
  final String queueTitle;
  final double speed;

  static double clampSpeed(double value) =>
      value.isNaN ? 1.0 : value.clamp(0.5, 2.0);

  factory PlayerSnapshot.fromJson(Map<String, dynamic> json) => PlayerSnapshot(
    queue: List<String>.from(json['queue'] as List),
    baseQueue: List<String>.from(json['baseQueue'] as List),
    currentIndex: json['currentIndex'] as int,
    position: Duration(milliseconds: json['positionMs'] as int? ?? 0),
    shuffle: json['shuffle'] as bool? ?? false,
    repeat: RepeatMode.values.byName(json['repeat'] as String? ?? 'off'),
    queueTitle: json['queueTitle'] as String? ?? 'Tracks',
    speed: switch (json['speed']) {
      final num value => clampSpeed(value.toDouble()),
      _ => 1.0,
    },
  );

  Map<String, Object?> toJson() => {
    'version': 1,
    'queue': queue,
    'baseQueue': baseQueue,
    'currentIndex': currentIndex,
    'positionMs': position.inMilliseconds,
    'shuffle': shuffle,
    'repeat': repeat.name,
    'queueTitle': queueTitle,
    'speed': speed,
  };
}
