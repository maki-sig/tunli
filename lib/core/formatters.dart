import 'dart:ui';

const tabularFigures = [FontFeature.tabularFigures()];

String clockTime(Duration duration) {
  final total = duration.inSeconds < 0 ? 0 : duration.inSeconds;
  final hours = total ~/ 3600;
  final minutes = total ~/ 60 % 60;
  final seconds = (total % 60).toString().padLeft(2, '0');
  final paddedMinutes = minutes.toString().padLeft(2, '0');
  return hours == 0 ? '$minutes:$seconds' : '$hours:$paddedMinutes:$seconds';
}

String listeningTime(Duration duration) {
  final hours = duration.inHours;
  final minutes = duration.inMinutes % 60;
  if (hours > 0) return '$hours hr $minutes min';
  if (minutes > 0) return '$minutes min';
  return '${duration.inSeconds} sec';
}

String fileSizeLabel(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String countLabel(int count, String noun) =>
    '$count $noun${count == 1 ? '' : 's'}';
