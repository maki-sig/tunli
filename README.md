# Tunli

<p align="center">
  <img src="assets/tunli_logo.png" alt="Tunli logo" width="160" />
</p>

Tunli is an offline-first basic music player built with Flutter and currently targets Android and Windows. It starts with an empty library. Import your own audio, organize it into playlists, and listen offline.

## Download

### Android

Tunli 1.0.0 was built in Android release mode and signed with the Android debug key.

1. Open the [Tunli v1.0.0 release](https://github.com/maki-sig/tunli/releases/tag/v1.0.0) and look for the `.apk` under **Assets**. Sign in with a GitHub account that has repository access if prompted.
2. Download the APK and open it on your Android device. If prompted, allow the app opening the APK to install it.

If the release asset is unavailable, run `flutter build apk --release` from the project root. The APK will be at `build/app/outputs/flutter-apk/app-release.apk`.

### Windows

To build the Windows desktop app from source, run `flutter build windows --release`.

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
- **Background playback on Android.** Tunli keeps playing when it is in the background or the screen is locked. Use the media notification to control playback. Pausing keeps the controls available. Stopping playback or swiping Tunli out of Recents closes the media session and saves your position. The notification layout can vary by device and Android version.
- **Equalizer.** Tunli adjusts and remembers band levels on supported Android devices. On Windows, it offers a shortcut to system sound settings.

## Development

```sh
flutter pub get
flutter run
flutter analyze
flutter test
```

Windows Flutter builds require permission to create plugin links.
