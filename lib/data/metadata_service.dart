import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/constants.dart';

class TrackMetadata {
  const TrackMetadata({
    required this.title,
    required this.artist,
    required this.album,
    required this.genre,
    this.albumArtist,
    this.duration = Duration.zero,
    this.trackNumber,
    this.year,
    this.labelsFromFilename = false,
  });

  final String title, artist, album, genre;
  final String? albumArtist;
  final Duration duration;
  final int? trackNumber, year;
  final bool labelsFromFilename;

  TrackMetadata withLabels(
    String title,
    String artist,
    String album,
    String genre,
  ) => TrackMetadata(
    title: _nonEmpty(title) ?? this.title,
    artist: _nonEmpty(artist) ?? this.artist,
    album: _nonEmpty(album) ?? this.album,
    genre: _nonEmpty(genre) ?? this.genre,
    albumArtist: albumArtist,
    duration: duration,
    trackNumber: trackNumber,
    year: year,
  );
}

class MetadataService {
  const MetadataService();

  Future<TrackMetadata> read(
    String path,
    String name, {
    required bool desktop,
  }) => compute(_readTags, (path, name, desktop));

  Future<({Uint8List bytes, String extension})?> cover(String path) =>
      compute(_readCover, path);
}

String? _nonEmpty(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

({String title, String artist}) _filenameLabels(
  String cleaned,
  String? parent,
) {
  final separator = cleaned.indexOf(' - ');
  if (separator < 0) {
    return (title: cleaned, artist: 'Unknown artist');
  }

  final left = cleaned.substring(0, separator).trim();
  final right = cleaned.substring(separator + 3).trim();
  if (left.isEmpty || right.isEmpty) {
    return (title: cleaned, artist: 'Unknown artist');
  }

  final folder = parent?.trim().toLowerCase();
  final leftIsArtist = folder != null && folder == left.toLowerCase();
  final rightIsArtist = folder != null && folder == right.toLowerCase();

  // Artist/.../07. Atlas - Last Song.mp3
  if (leftIsArtist && !rightIsArtist) {
    return (title: right, artist: left);
  }

  // Tatsuro Yamashita/.../Fragile - Tatsuro Yamashita.mp3
  if (rightIsArtist && !leftIsArtist) {
    return (title: left, artist: right);
  }

  // No folder signal: use the library's convention.
  return (title: left, artist: right);
}

TrackMetadata _readTags((String, String, bool) input) {
  final (path, name, desktop) = input;
  AudioMetadata? tags;
  try {
    tags = readMetadata(File(path), getImage: false);
  } catch (_) {
    // Unsupported or damaged tags can still leave a playable audio file.
  }
  final basename = p.basenameWithoutExtension(name);
  final cleaned = basename
      .replaceFirst(RegExp(r'^\d{1,3}[ ._-]+'), '')
      .replaceAll('_', ' ')
      .trim();
  final parent = desktop ? p.basename(p.dirname(path)) : null;
  final tagDuration = tags?.duration ?? Duration.zero;
  final labels = _filenameLabels(cleaned, parent);

  return TrackMetadata(
    title:
        _nonEmpty(tags?.title) ??
        _nonEmpty(labels.title) ??
        _nonEmpty(basename) ??
        'Unknown title',
    artist:
        _nonEmpty(tags?.artist) ?? _nonEmpty(labels.artist) ?? 'Unknown artist',
    album: _nonEmpty(tags?.album) ?? _nonEmpty(parent) ?? 'Imported',
    albumArtist: _nonEmpty(tags?.albumArtist),
    genre: _nonEmpty(tags?.genres.firstOrNull) ?? 'Uncategorized',
    duration: tagDuration > Duration.zero ? tagDuration : Duration.zero,
    trackNumber: tags?.trackNumber,
    year: tags?.year?.year,
    labelsFromFilename:
        _nonEmpty(tags?.title) == null || _nonEmpty(tags?.artist) == null,
  );
}

({Uint8List bytes, String extension})? _readCover(String path) {
  try {
    final pictures = readMetadata(File(path), getImage: true).pictures;
    final ordered = [
      ...pictures.where(
        (picture) => picture.pictureType == PictureType.coverFront,
      ),
      ...pictures.where(
        (picture) => picture.pictureType != PictureType.coverFront,
      ),
    ];
    for (final picture in ordered) {
      final bytes = picture.bytes;
      if (bytes.length > artworkLimit || bytes.length < 8) continue;
      if (bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff) {
        return (bytes: bytes, extension: 'jpg');
      }
      const png = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
      if (png.asMap().entries.every((byte) => bytes[byte.key] == byte.value)) {
        return (bytes: bytes, extension: 'png');
      }
    }
  } catch (_) {
    // The generated cover is used when embedded art cannot be read.
  }
  return null;
}
