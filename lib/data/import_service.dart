import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:path/path.dart' as p;

import '../core/constants.dart';
import '../core/youtube_gradient_cover.dart';
import '../models/track.dart';
import '../state/library_controller.dart';
import 'metadata_service.dart';
import 'youtube_downloader.dart';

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
  ImportFile(
    this.name,
    this.path, {
    this.picked,
    this._staging,
    this.fingerprintOverride,
    this.art,
  });

  final String name;
  String? path;
  final PlatformFile? picked;
  final String? fingerprintOverride;
  ({Uint8List bytes, String extension})? art;
  bool artCleared = false;
  Directory? _staging;
  int size = 0;
  ImportStatus status = ImportStatus.reading;
  TrackMetadata? tags;
  String? error;

  String get extension => p.extension(name).toLowerCase().replaceFirst('.', '');
  String get fingerprint =>
      fingerprintOverride ?? '${name.toLowerCase()}:$size';

  bool get canReadEmbeddedArt =>
      !artCleared && !(fingerprintOverride?.startsWith('yt:') ?? false);

  Future<void> release() async {
    final staging = _staging;
    _staging = null;
    if (staging == null) return;
    try {
      // Each staged file owns its temporary directory.
      final file = path;
      if (file != null && await File(file).exists()) await File(file).delete();
      await staging.delete();
    } on FileSystemException {
      // The OS can reclaim abandoned temporary files.
    }
  }
}

class ImportService {
  ImportService(
    this.library, {
    this.metadata = const MetadataService(),
    this._downloader,
  });

  final LibraryController library;
  final MetadataService metadata;
  final YouTubeDownloader? _downloader;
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

  Future<ImportFile> downloadYouTube(
    String url, {
    void Function(YouTubeDownloadProgress)? onProgress,
  }) async {
    const converting = YouTubeDownloadPhase.converting;
    const preparing = YouTubeDownloadPhase.preparing;
    const downloading = YouTubeDownloadPhase.downloading;
    final downloader = _downloader ?? YouTubeDownloader();
    try {
      onProgress?.call(const YouTubeDownloadProgress(converting));
      final info = await downloader.convert(url);
      final fingerprint = 'yt:${info.videoId}';
      if (library.tracks.any(
        (track) => track.sourceFingerprint == fingerprint,
      )) {
        throw const YouTubeDownloadException(
          'This video is already in your library.',
        );
      }

      onProgress?.call(const YouTubeDownloadProgress(preparing));
      final link = await downloader.resolveLink(info);
      if (link.wait > Duration.zero) {
        await _waitForLink(link.wait, onProgress: onProgress);
      }

      final name = _downloadName(info);
      final staging = await Directory.systemTemp.createTemp('tunli-yt-');
      final target = File(p.join(staging.path, 'source.mp3'));
      final item = ImportFile(
        name,
        target.path,
        staging: staging,
        fingerprintOverride: fingerprint,
      );
      try {
        onProgress?.call(const YouTubeDownloadProgress(downloading));
        await downloader.download(
          link,
          target,
          onProgress: (fraction) =>
              onProgress?.call(YouTubeDownloadProgress(downloading, fraction)),
        );
        await inspect(item);
        if (item.status != ImportStatus.ready) {
          throw const YouTubeDownloadException(
            'The downloaded audio could not be read.',
          );
        }
        item.tags = item.tags!.withAlbum('YouTube');
        Uint8List? thumbnail;
        try {
          thumbnail = (await downloader.thumbnail(info))?.bytes;
        } catch (error) {
          if (kDebugMode) {
            debugPrint('Could not load YouTube thumbnail: $error');
          }
        }
        final cover = await generateYouTubeGradientCover(
          info.videoId,
          thumbnail: thumbnail,
        );
        if (cover != null) item.art = (bytes: cover, extension: 'png');
        return item;
      } catch (_) {
        await item.release();
        rethrow;
      }
    } finally {
      if (_downloader == null) downloader.close();
    }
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
      final cover =
          item.art ??
          (item.canReadEmbeddedArt ? await metadata.cover(audio) : null);
      if (cover != null) {
        try {
          art = await store.writeArt(cover.bytes, id, cover.extension);
        } catch (error) {
          if (kDebugMode) debugPrint('Could not save imported cover: $error');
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

Future<void> _waitForLink(
  Duration wait, {
  void Function(YouTubeDownloadProgress)? onProgress,
}) async {
  const tick = 250;
  final total = wait.inMilliseconds + 400;
  var elapsed = 0;
  while (elapsed < total) {
    final step = (total - elapsed).clamp(0, tick);
    await Future<void>.delayed(Duration(milliseconds: step));
    elapsed += step;
    onProgress?.call(
      YouTubeDownloadProgress(YouTubeDownloadPhase.preparing, elapsed / total),
    );
  }
}

String _downloadName(YouTubeTrackInfo info) {
  final cleaned = info.title
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return '${String.fromCharCodes(cleaned.runes.take(120))}.mp3';
}
