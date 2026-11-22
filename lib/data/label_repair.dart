import 'package:path/path.dart' as p;

import '../models/track.dart';

Track repairLegacyLabels(Track track) {
  if (track.labelsFromFilename != null) return track;

  final source = _embeddedFilename(track);
  if (source == null) return track.copyWith(labelsFromFilename: false);

  final cleaned = _clean(source);
  final split = _split(cleaned);
  if (split == null) return track.copyWith(labelsFromFilename: false);

  final (:left, :right) = split;
  final matchesOldParser =
      _same(track.title, right) && _same(track.artist, left);
  final likelyFilenameFallback =
      matchesOldParser &&
      track.genre == 'Uncategorized' &&
      track.artPath == null &&
      track.albumArtist == null &&
      track.trackNumber == null &&
      (track.year == null || track.year == 0);

  if (!likelyFilenameFallback) {
    return track.copyWith(labelsFromFilename: false);
  }

  return track.copyWith(title: left, artist: right, labelsFromFilename: true);
}

String? _embeddedFilename(Track track) {
  final base = p.basenameWithoutExtension(track.filePath);
  final separator = base.indexOf('_');
  if (separator > 0) {
    final prefix = base.substring(0, separator);
    final numeric = prefix.codeUnits.every((code) => code >= 48 && code <= 57);
    if (numeric && separator < base.length - 1) {
      return base.substring(separator + 1);
    }
  }

  final fingerprint = track.sourceFingerprint;
  final colon = fingerprint.lastIndexOf(':');
  final name = colon < 0 ? fingerprint : fingerprint.substring(0, colon);
  return name.isEmpty ? null : p.basenameWithoutExtension(name);
}

String _clean(String name) => name
    .replaceFirst(RegExp(r'^\d{1,3}[ ._-]+'), '')
    .replaceAll('_', ' ')
    .trim();

({String left, String right})? _split(String cleaned) {
  final separator = cleaned.indexOf(' - ');
  if (separator < 0) return null;
  final left = cleaned.substring(0, separator).trim();
  final right = cleaned.substring(separator + 3).trim();
  if (left.isEmpty || right.isEmpty) return null;
  return (left: left, right: right);
}

bool _same(String a, String b) =>
    a.trim().toLowerCase() == b.trim().toLowerCase();
