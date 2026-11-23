import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher_windows/url_launcher_windows.dart';

import '../models/track.dart';

Future<void> shareTrack(
  BuildContext context,
  Track track, {
  Future<ShareResult> Function(ShareParams)? share,
}) async {
  final send = share ?? _shareWithPlatform;
  final box = context.findRenderObject();
  final origin = box is RenderBox && box.hasSize
      ? box.localToGlobal(Offset.zero) & box.size
      : null;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final text = '${track.title} - ${track.artist}';
  try {
    if (await File(track.filePath).exists() && context.mounted) {
      await send(
        ShareParams(
          subject: track.title,
          text: text,
          files: [XFile(track.filePath, name: p.basename(track.filePath))],
          sharePositionOrigin: origin,
        ),
      );
      return;
    }
  } catch (_) {
    // Some share targets only accept text.
  }

  if (!context.mounted) return;
  try {
    await send(
      ShareParams(
        subject: track.title,
        text: text,
        sharePositionOrigin: origin,
      ),
    );
  } catch (_) {
    if (messenger?.mounted ?? false) {
      messenger!.showSnackBar(
        const SnackBar(content: Text('This track could not be shared.')),
      );
    }
  }
}

Future<ShareResult> _shareWithPlatform(ShareParams params) {
  if (Platform.isWindows && params.files == null) {
    // The native Windows share plugin retains paths from its previous request.
    return SharePlusWindowsPlugin(UrlLauncherWindows()).share(params);
  }
  return SharePlus.instance.share(params);
}
