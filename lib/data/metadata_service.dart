import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/artwork_format.dart';
import 'filename_labels.dart';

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

  TrackMetadata withAlbum(String value) => TrackMetadata(
    title: title,
    artist: artist,
    album: value,
    genre: genre,
    albumArtist: albumArtist,
    duration: duration,
    trackNumber: trackNumber,
    year: year,
    labelsFromFilename: labelsFromFilename,
  );

  TrackMetadata withDetails({
    required String title,
    required String artist,
    required String album,
    required String genre,
    required int? year,
    required int? trackNumber,
  }) => TrackMetadata(
    title: _nonEmpty(title) ?? 'Unknown title',
    artist: _nonEmpty(artist) ?? 'Unknown artist',
    album: _nonEmpty(album) ?? 'Unknown album',
    genre: _nonEmpty(genre) ?? 'Uncategorized',
    albumArtist: albumArtist,
    duration: duration,
    trackNumber: trackNumber,
    year: year,
  );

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
  final split = splitFilenameLabels(cleaned);
  if (split == null) {
    return (title: cleaned, artist: 'Unknown artist');
  }

  final (:left, :right) = split;
  final folder = parent?.trim().toLowerCase();
  if (folder == left.toLowerCase() && folder != right.toLowerCase()) {
    return (title: right, artist: left);
  }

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
  final parent = desktop ? p.basename(p.dirname(path)) : null;
  final tagDuration = tags?.duration ?? Duration.zero;
  final taggedTitle = _nonEmpty(tags?.title);
  final taggedArtist = _nonEmpty(tags?.artist);
  final labels = _filenameLabels(cleanFilenameLabels(basename), parent);

  return TrackMetadata(
    title:
        taggedTitle ??
        _nonEmpty(labels.title) ??
        _nonEmpty(basename) ??
        'Unknown title',
    artist: taggedArtist ?? labels.artist,
    album: _nonEmpty(tags?.album) ?? _nonEmpty(parent) ?? 'Imported',
    albumArtist: _nonEmpty(tags?.albumArtist),
    genre: _nonEmpty(tags?.genres.firstOrNull) ?? 'Uncategorized',
    duration: tagDuration > Duration.zero ? tagDuration : Duration.zero,
    trackNumber: tags?.trackNumber,
    year: tags?.year?.year,
    labelsFromFilename: taggedTitle == null || taggedArtist == null,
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
      final extension = artworkExtension(bytes);
      if (extension != null) return (bytes: bytes, extension: extension);
    }
  } catch (_) {
    // The generated cover is used when embedded art cannot be read.
  }
  return null;
}
