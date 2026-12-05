import 'package:path/path.dart' as p;

import '../models/track.dart';
import 'filename_labels.dart';

Track repairLegacyLabels(Track track) {
  if (track.labelsFromFilename != null) return track;

  final likelyFilenameFallback =
      track.genre == 'Uncategorized' &&
      track.artPath == null &&
      track.albumArtist == null &&
      track.trackNumber == null &&
      (track.year == null || track.year == 0);

  if (likelyFilenameFallback) {
    final managed = _managedFilename(track);
    final managedLabels = managed == null
        ? null
        : _matchingLabels(track, managed);
    if (managedLabels case (:final left, :final right)) {
      return track.copyWith(
        title: left,
        artist: right,
        labelsFromFilename: true,
      );
    }
    // The managed name can lose characters or be shortened during import.
    // Use the original name for comparison and retain the saved labels' casing.
    final fingerprint = track.sourceFingerprint;
    final colon = fingerprint.lastIndexOf(':');
    final name = colon < 0 ? fingerprint : fingerprint.substring(0, colon);
    if (_matchingLabels(track, p.basenameWithoutExtension(name)) != null) {
      return track.copyWith(
        title: track.artist,
        artist: track.title,
        labelsFromFilename: true,
      );
    }
  }

  return track.copyWith(labelsFromFilename: false);
}

String? _managedFilename(Track track) {
  final base = p.basenameWithoutExtension(track.filePath);
  final separator = base.indexOf('_');
  if (separator > 0) {
    final prefix = base.substring(0, separator);
    final numeric = prefix.codeUnits.every((code) => code >= 48 && code <= 57);
    if (numeric && separator < base.length - 1) {
      return base.substring(separator + 1);
    }
  }

  return null;
}

({String left, String right})? _matchingLabels(Track track, String name) {
  final split = splitFilenameLabels(cleanFilenameLabels(name));
  if (split == null) return null;
  return _same(track.title, split.right) && _same(track.artist, split.left)
      ? split
      : null;
}

bool _same(String a, String b) =>
    a.trim().toLowerCase() == b.trim().toLowerCase();
