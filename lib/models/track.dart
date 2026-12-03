class Track {
  Track({
    required this.id,
    required String title,
    required String artist,
    required String album,
    this.albumArtist,
    required String genre,
    required this.duration,
    this.trackNumber,
    this.year,
    this.labelsFromFilename,
    required this.filePath,
    this.artPath,
    this.lyricsPath,
    required this.fileSize,
    required this.sourceFingerprint,
    required this.addedAt,
    this.favorite = false,
  }) : title = _withFallback(title, 'Unknown title'),
       artist = _withFallback(artist, 'Unknown artist'),
       album = _withFallback(album, 'Unknown album'),
       genre = _withFallback(genre, 'Uncategorized');

  final String id, title, artist, album, genre, filePath, sourceFingerprint;
  final String? albumArtist, artPath, lyricsPath;
  final Duration duration;
  final int? trackNumber, year;
  final bool? labelsFromFilename;
  final int fileSize;
  final DateTime addedAt;
  final bool favorite;

  late final String searchHaystack = '$title $artist $album $genre'
      .toLowerCase();

  static String _withFallback(String? value, String fallback) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? fallback : trimmed;
  }

  Track copyWith({
    String? title,
    String? artist,
    String? album,
    String? albumArtist,
    bool clearAlbumArtist = false,
    String? genre,
    Duration? duration,
    int? trackNumber,
    bool clearTrackNumber = false,
    int? year,
    bool clearYear = false,
    bool? favorite,
    String? filePath,
    String? artPath,
    bool clearArtPath = false,
    String? lyricsPath,
    bool clearLyricsPath = false,
    bool? labelsFromFilename,
  }) => Track(
    id: id,
    title: title ?? this.title,
    artist: artist ?? this.artist,
    album: album ?? this.album,
    albumArtist: clearAlbumArtist ? null : albumArtist ?? this.albumArtist,
    genre: genre ?? this.genre,
    duration: duration ?? this.duration,
    trackNumber: clearTrackNumber ? null : trackNumber ?? this.trackNumber,
    year: clearYear ? null : year ?? this.year,
    labelsFromFilename: labelsFromFilename ?? this.labelsFromFilename,
    filePath: filePath ?? this.filePath,
    artPath: clearArtPath ? null : artPath ?? this.artPath,
    lyricsPath: clearLyricsPath ? null : lyricsPath ?? this.lyricsPath,
    fileSize: fileSize,
    sourceFingerprint: sourceFingerprint,
    addedAt: addedAt,
    favorite: favorite ?? this.favorite,
  );

  factory Track.fromJson(Map<String, dynamic> json) => Track(
    id: json['id'] as String,
    title: json['title'] as String? ?? '',
    artist: json['artist'] as String? ?? '',
    album: json['album'] as String? ?? '',
    albumArtist: json['albumArtist'] as String?,
    genre: json['genre'] as String? ?? '',
    duration: Duration(
      milliseconds: (json['durationMs'] as int? ?? 0).clamp(0, 1 << 53),
    ),
    trackNumber: json['trackNumber'] as int?,
    year: json['year'] as int?,
    labelsFromFilename: json['labelsFromFilename'] as bool?,
    filePath: json['filePath'] as String,
    artPath: json['artPath'] as String?,
    lyricsPath: json['lyricsPath'] as String?,
    fileSize: json['fileSize'] as int? ?? 0,
    sourceFingerprint: json['sourceFingerprint'] as String? ?? '',
    addedAt:
        DateTime.tryParse(json['addedAt'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    favorite: json['favorite'] as bool? ?? false,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    'album': album,
    'albumArtist': albumArtist,
    'genre': genre,
    'durationMs': duration.inMilliseconds,
    'trackNumber': trackNumber,
    'year': year,
    if (labelsFromFilename != null) 'labelsFromFilename': labelsFromFilename,
    'filePath': filePath,
    'artPath': artPath,
    'lyricsPath': lyricsPath,
    'fileSize': fileSize,
    'sourceFingerprint': sourceFingerprint,
    'addedAt': addedAt.toUtc().toIso8601String(),
    'favorite': favorite,
  };
}
