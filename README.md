# Tunli

<p align="center">
  <img src="assets/tunli_logo.png" alt="Tunli logo" width="160" />
</p>

Tunli is an offline-first music player built with Flutter for Android, iOS, Windows, macOS, and Linux. It starts with an empty library. Import your own audio, organize it into playlists, and listen offline.

## Integrated YouTube-to-MP3 converter

Tunli can download MP3 audio from a YouTube link and stage it for import into your local library.

1. Open **Import**, paste a link from `youtube.com`, `youtu.be`, or `music.youtube.com`, and select **Download audio**.
2. Tunli shows progress while the link is converted, the file is prepared, and the MP3 downloads. This step requires an internet connection and depends on the third-party conversion service.
3. The MP3 appears under **Pending Files**. Review or edit its metadata, then select **Import 1 track** to add it to your library. Imported audio is stored in Tunli’s private storage, just like local imports.

> Only download content you own or have permission to download, and follow [YouTube’s Terms of Service](https://www.youtube.com/t/terms) and applicable law.

## Features

- **Import and storage.** Choose local audio files or scan a folder on desktop. Tunli copies imported tracks into its private library and leaves the original files intact.
- **Tracks and playlists.** Search and sort tracks, filter by genre or artist, mark favorites, and create playlists. Browse the Library by artist, album, or genre.
- **Playback.** Use the mini player while browsing or open the full player for seeking, shuffle, repeat, and the queue. Tunli restores your last track and position in a paused state.
- **Lyrics.** Attach LRC or TXT files, follow synchronized lyrics, or look up lyrics online through LRCLIB.
- **Sharing.** Share the audio file where supported. Tunli can share the track title and artist on other platforms.

## Screenshots

| Tracks | YouTube import | Full player |
| --- | --- | --- |
| ![Tracks showing the sample library and mini player](docs/screenshots/tracks.png) | ![YouTube import showing an MP3 ready under Pending Files](docs/screenshots/import-youtube.png) | ![Full player showing cover art, playback controls, and queue](docs/screenshots/player.png) |

[View the Import screen before downloading](docs/screenshots/import.png).

## Supported formats and platform notes

- **Audio formats.** MP3, M4A, AAC, WAV, FLAC, OGG, and Opus. Decoding depends on the platform’s available codecs.
- **Background playback.** Android and iOS keep playing when Tunli is in the background or the screen is locked. Use Android’s media notification or iOS Control Center for playback controls. On Android, pausing keeps the controls available. Stopping playback or swiping Tunli out of Recents closes the media session and saves your position. Android controls the notification layout, so the controls can vary by device and version.
- **Equalizer.** Tunli adjusts and remembers band levels on supported Android devices. Windows, macOS, and Linux offer a shortcut to system sound settings. On iOS, the equalizer panel shows platform availability.

## Development

```sh
flutter pub get
flutter run
flutter analyze
flutter test
```

Windows Flutter builds require permission to create plugin links. On Linux, audio playback requires GStreamer, and file selection requires a desktop portal or a supported dialog backend.
