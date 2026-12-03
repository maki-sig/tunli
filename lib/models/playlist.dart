enum PlaylistLayout { list, grid }

class PlaylistCollection {
  PlaylistCollection({
    this.layout = PlaylistLayout.list,
    List<Playlist> playlists = const [],
  }) : playlists = List.unmodifiable(playlists);

  final PlaylistLayout layout;
  final List<Playlist> playlists;

  PlaylistCollection copyWith({
    PlaylistLayout? layout,
    List<Playlist>? playlists,
  }) => PlaylistCollection(
    layout: layout ?? this.layout,
    playlists: playlists ?? this.playlists,
  );
}

class Playlist {
  Playlist({
    required this.id,
    required this.name,
    this.description = '',
    Iterable<String> trackIds = const [],
    this.coverPath,
    required this.createdAt,
    required this.updatedAt,
    this.isSystem = false,
  }) : trackIds = List.unmodifiable(trackIds.toSet());

  static const favoritesId = 'favorites';
  static const favoritesName = 'Favorites';

  final String id, name, description;
  final List<String> trackIds;
  final String? coverPath;
  final DateTime createdAt, updatedAt;
  final bool isSystem;

  int get trackCount => trackIds.length;

  factory Playlist.favorites(Iterable<String> favoriteTrackIds) {
    final epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    return Playlist(
      id: favoritesId,
      name: favoritesName,
      trackIds: favoriteTrackIds,
      createdAt: epoch,
      updatedAt: epoch,
      isSystem: true,
    );
  }

  Playlist copyWith({
    String? name,
    String? description,
    Iterable<String>? trackIds,
    String? coverPath,
    bool clearCover = false,
    DateTime? updatedAt,
  }) => Playlist(
    id: id,
    name: name ?? this.name,
    description: description ?? this.description,
    trackIds: trackIds ?? this.trackIds,
    coverPath: clearCover ? null : coverPath ?? this.coverPath,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    isSystem: isSystem,
  );

  factory Playlist.fromJson(Map<String, dynamic> json) {
    final id = _text(json['id']);
    final name = _text(json['name']);
    if (id == null || name == null) {
      throw const FormatException('Invalid playlist identity');
    }
    final ids = json['trackIds'];
    return Playlist(
      id: id,
      name: name,
      description: _text(json['description']) ?? '',
      trackIds: ids is List
          ? ids.whereType<String>().where((id) => id.trim().isNotEmpty)
          : const [],
      coverPath: _text(json['coverPath']),
      createdAt: _date(json['createdAt']),
      updatedAt: _date(json['updatedAt']),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'trackIds': trackIds,
    'coverPath': coverPath,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };
}

String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

DateTime _date(Object? value) =>
    (value is String ? DateTime.tryParse(value)?.toUtc() : null) ??
    DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
