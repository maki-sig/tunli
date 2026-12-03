import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../models/playlist.dart';
import 'artwork.dart';

class PlaylistCover extends StatelessWidget {
  const PlaylistCover({super.key, required this.playlist, required this.size});

  final Playlist playlist;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (!playlist.isSystem) {
      return Artwork(
        label: playlist.name,
        size: size,
        path: playlist.coverPath,
      );
    }
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.palette.raisedAlt,
            border: Border.all(color: context.palette.line),
            borderRadius: AppRadius.standard,
          ),
          child: Icon(
            Icons.favorite_rounded,
            key: const ValueKey('favorites-heart'),
            size: (size * 0.34).clamp(16.0, 44.0),
            color: context.palette.muted,
          ),
        ),
      ),
    );
  }
}
