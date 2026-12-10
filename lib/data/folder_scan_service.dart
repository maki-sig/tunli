import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../core/constants.dart';

typedef FolderAudio = ({String name, String? path, String? uri, int? size});

class AudioScanPermissionDenied implements Exception {
  const AudioScanPermissionDenied();
}

class FolderScanService {
  const FolderScanService();

  static const _channel = MethodChannel('com.tunli.import/folders');

  static bool get supported =>
      Platform.isAndroid ||
      Platform.isWindows ||
      Platform.isLinux ||
      Platform.isMacOS;

  bool get supportsDeviceScan => Platform.isAndroid || Platform.isWindows;

  Stream<FolderAudio> scanDevice(
    List<String> excluded, {
    required bool Function() isCancelled,
  }) async* {
    if (Platform.isAndroid) {
      yield* _mediaStore(excluded, isCancelled);
    } else if (Platform.isWindows) {
      final drives = await _channel.invokeListMethod<String>('localDrives');
      for (final drive in drives ?? <String>[]) {
        if (isCancelled()) return;
        yield* _directory(drive, excluded, isCancelled: isCancelled);
      }
    }
  }

  Stream<FolderAudio> _mediaStore(
    List<String> excluded,
    bool Function() isCancelled,
  ) async* {
    if (await _channel.invokeMethod<bool>('audioPermission') != true) {
      throw const AudioScanPermissionDenied();
    }
    final exclusions = [
      for (final value in excluded)
        if (Uri.tryParse(value) case final uri?
            when uri.authority == 'com.android.externalstorage.documents' &&
                uri.pathSegments.isNotEmpty)
          uri.pathSegments.last.toLowerCase(),
    ];
    final volumes = await _channel.invokeListMethod<String>('audioVolumes');
    for (final volume in volumes ?? <String>[]) {
      var after = 0;
      while (!isCancelled()) {
        final page = await _channel.invokeListMethod<Map>('audioPage', {
          'volume': volume,
          'after': after,
        });
        if (page == null || page.isEmpty) break;
        for (final row in page) {
          if (isCancelled()) return;
          final name = row['name'] as String;
          final directory = (row['directory'] as String).toLowerCase();
          if (_isAudio(name) &&
              !exclusions.any((entry) => _includesDocument(entry, directory))) {
            yield (
              name: name,
              path: null,
              uri: row['uri'] as String,
              size: row['size'] as int?,
            );
          }
        }
        after = page.last['id'] as int;
      }
    }
  }

  Future<String?> pick() async {
    if (Platform.isAndroid) return _channel.invokeMethod<String>('pick');
    final folder = await FilePicker.pickDirectory();
    return folder?.toFilePath();
  }

  Stream<FolderAudio> scan(String folder, List<String> excluded) =>
      folder.startsWith('content:')
      ? _documents(Uri.parse(folder), excluded)
      : _directory(folder, excluded);

  Stream<FolderAudio> _directory(
    String folder,
    List<String> excluded, {
    bool Function()? isCancelled,
  }) async* {
    String normalize(String path) {
      final normalized = p.normalize(p.absolute(path));
      return Platform.isWindows ? normalized.toLowerCase() : normalized;
    }

    final exclusions = excluded
        .where((path) => !path.startsWith('content:'))
        .map(normalize)
        .toList();
    final folders = [folder];
    while (folders.isNotEmpty) {
      if (isCancelled?.call() == true) return;
      final current = folders.removeLast();
      final path = normalize(current);
      if (exclusions.any((entry) => entry == path || p.isWithin(entry, path))) {
        continue;
      }
      if (isCancelled != null &&
          await _channel.invokeMethod<bool>('isScanDirectory', current) !=
              true) {
        continue;
      }
      try {
        await for (final entry in Directory(current).list(followLinks: false)) {
          if (isCancelled?.call() == true) return;
          if (entry is Directory) {
            folders.add(entry.path);
          } else if (entry is File && _isAudio(entry.path)) {
            int? size;
            try {
              size = await entry.length();
            } on FileSystemException {
              if (isCancelled == null) rethrow;
            }
            yield (
              name: p.basename(entry.path),
              path: entry.path,
              uri: null,
              size: size,
            );
          }
        }
      } on FileSystemException {
        if (isCancelled == null) rethrow;
      }
    }
  }

  Stream<FolderAudio> _documents(Uri tree, List<String> excluded) async* {
    final root = tree.pathSegments.last;
    final exclusions = [
      for (final value in excluded)
        if (Uri.tryParse(value) case final uri?
            when uri.scheme == 'content' &&
                uri.authority == tree.authority &&
                uri.pathSegments.isNotEmpty)
          uri.pathSegments.last,
    ];
    final folders = <String>[root];
    final visited = <String>{};
    while (folders.isNotEmpty) {
      final id = folders.removeLast();
      if (!visited.add(id) ||
          exclusions.any((entry) => _includesDocument(entry, id))) {
        continue;
      }
      final children = await _channel.invokeListMethod<Map>('children', {
        'tree': tree.toString(),
        'directory': id,
      });
      for (final child in children ?? []) {
        final name = child['name'] as String;
        if (child['directory'] == true) {
          folders.add(child['id'] as String);
        } else if (_isAudio(name)) {
          yield (
            name: name,
            path: null,
            uri: child['uri'] as String,
            size: child['size'] as int?,
          );
        }
      }
    }
  }

  static Future<void> copyDocument(String uri, String destination) => _channel
      .invokeMethod<void>('copy', {'uri': uri, 'destination': destination});

  static bool _includesDocument(String root, String id) =>
      root == id || id.startsWith(root.endsWith(':') ? root : '$root/');

  bool _isAudio(String name) => audioExtensions.any(
    (extension) => p.extension(name).toLowerCase() == '.$extension',
  );

  static String displayName(String folder) => folder.startsWith('content:')
      ? Uri.parse(folder).pathSegments.last
      : folder;
}
