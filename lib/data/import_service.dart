import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;

import '../core/constants.dart';
import '../models/track.dart';
import '../state/library_controller.dart';
import 'metadata_service.dart';

enum ImportStatus {
  reading('Reading…'),
  ready('Ready'),
  duplicate('Duplicate'),
  importing('Importing'),
  done('Done'),
  failed('Failed');

  const ImportStatus(this.label);
  final String label;
}

class ImportFile {
  ImportFile(this.name, this.path, {this.picked});

  final String name;
  String? path;
  final PlatformFile? picked;
  Directory? _staging;
  int size = 0;
  ImportStatus status = ImportStatus.reading;
  TrackMetadata? tags;
  String? error;

  String get extension => p.extension(name).toLowerCase().replaceFirst('.', '');
  String get fingerprint => '${name.toLowerCase()}:$size';

  Future<void> release() async {
    final staging = _staging;
    _staging = null;
    if (staging == null) return;
    try {
      // This directory was created exclusively for this picker result.
      final file = path;
      if (file != null && await File(file).exists()) await File(file).delete();
      await staging.delete();
    } on FileSystemException {
      // The OS can reclaim abandoned temporary files.
    }
  }
}

class ImportService {
  ImportService(this.library, {this.metadata = const MetadataService()});

  final LibraryController library;
  final MetadataService metadata;
  bool get supportsFolders =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  Future<List<ImportFile>> pickFiles() async {
    final selection = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: audioExtensions,
    );
    return [
      for (final file in selection)
        ImportFile(file.name, file.path, picked: file),
    ];
  }

  Future<({List<ImportFile> files, bool capped})> pickFolder() async {
    final directory = await FilePicker.pickDirectory();
    if (directory == null) return (files: <ImportFile>[], capped: false);
    final files = <ImportFile>[];
    await for (final entry in Directory.fromUri(
      directory,
    ).list(recursive: true, followLinks: false)) {
      if (entry is! File) continue;
      final file = ImportFile(p.basename(entry.path), entry.path);
      if (!audioExtensions.contains(file.extension)) continue;
      if (files.length == folderImportLimit) {
        return (files: files, capped: true);
      }
      files.add(file);
    }
    return (files: files, capped: false);
  }

  Future<void> inspect(ImportFile item) async {
    try {
      if (!audioExtensions.contains(item.extension)) {
        throw const FormatException('Unsupported audio extension');
      }
      if (item.path == null) {
        final picked = item.picked;
        if (picked == null || picked.uri.scheme != 'content') {
          throw const FileSystemException('File unavailable');
        }
        final stage = await Directory.systemTemp.createTemp('tunli-import-');
        item._staging = stage;
        item.path = p.join(stage.path, 'source.${item.extension}');
        await picked.readAsByteStream().cast<List<int>>().pipe(
          File(item.path!).openWrite(),
        );
      }
      final file = File(item.path!);
      final reader = await file.open();
      try {
        item.size = await reader.length();
        if (item.size <= 0) throw const FormatException('The file is empty');
      } finally {
        await reader.close();
      }
      item.tags = await metadata.read(
        file.path,
        item.name,
        desktop: supportsFolders,
      );
      item.status = ImportStatus.ready;
    } catch (error) {
      item.status = ImportStatus.failed;
      item.error = error is FormatException
          ? error.message
          : 'This file could not be read';
      await item.release();
    }
  }

  void markDuplicates(List<ImportFile> items) {
    final known = library.tracks
        .map((track) => track.sourceFingerprint)
        .toSet();
    for (final item in items) {
      if (item.status == ImportStatus.ready ||
          item.status == ImportStatus.duplicate) {
        item.status = known.add(item.fingerprint)
            ? ImportStatus.ready
            : ImportStatus.duplicate;
      }
    }
  }

  Future<void> importOne(ImportFile item) async {
    if (library.tracks.any(
      (track) => track.sourceFingerprint == item.fingerprint,
    )) {
      item.status = ImportStatus.duplicate;
      return;
    }
    final tags = item.tags!;
    final now = DateTime.now().toUtc();
    final name = p
        .basenameWithoutExtension(item.name)
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final shortName = name.length > 60 ? name.substring(0, 60) : name;
    final id = '${now.microsecondsSinceEpoch}_$shortName';
    final store = library.store;
    String? audio, art;
    var committed = false;
    try {
      audio = await store.copyAudio(item.path!, id, item.extension);
      final cover = await metadata.cover(audio);
      if (cover != null) {
        try {
          art = await store.writeArt(cover.bytes, id, cover.extension);
        } catch (_) {
          // Cover art is optional even if its managed write fails.
        }
      }
      committed = await library.add(
        Track(
          id: id,
          title: tags.title,
          artist: tags.artist,
          album: tags.album,
          albumArtist: tags.albumArtist,
          genre: tags.genre,
          duration: tags.duration,
          trackNumber: tags.trackNumber,
          year: tags.year,
          labelsFromFilename: tags.labelsFromFilename,
          filePath: audio,
          artPath: art,
          fileSize: item.size,
          sourceFingerprint: item.fingerprint,
          addedAt: now,
        ),
      );
      item.status = committed ? ImportStatus.done : ImportStatus.duplicate;
      if (committed) await item.release();
    } catch (_) {
      item.status = ImportStatus.failed;
      item.error = 'This file could not be imported';
    } finally {
      if (!committed) {
        try {
          await store.deleteManagedFiles(audio: audio, art: art);
        } catch (_) {
          library.reportWarning(
            'A partial import could not be removed from storage.',
          );
        }
      }
    }
  }
}
