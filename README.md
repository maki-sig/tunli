# Tunli

Tunli is an offline music player for Android, iOS, Windows, macOS, and Linux. It starts with an empty library. Use **Import** to choose audio files or, on desktop, scan a folder. Tunli copies each track into its private storage and keeps the original file intact.

**Tracks** supports search, sorting, genre and artist filters, and favorites. **Library** groups tracks by artist, album, and genre. The mini player stays available while you browse. Open it for the scrubber, shuffle and repeat controls, and the playback queue. Tunli restores the last track and position in a paused state.

On Android and iOS, playback continues when Tunli is in the background or the screen is locked. Use Android’s media notification or iOS Control Center to pause, resume, seek, or skip. Pausing leaves the controls available. On Android, stopping playback or swiping Tunli out of Recents closes the media session and saves your position. Android lays out the notification controls, so their position and spacing can vary with the Android version and device.

**Share** opens the platform share interface with the current audio file when supported, and falls back to the track title and artist. **Equalizer** adjusts and remembers band levels on supported Android devices. On Windows, macOS, and Linux it offers a shortcut to system sound settings. On iOS it shows platform availability.

## Development

```sh
flutter pub get
flutter run
flutter analyze
flutter test
```

Windows Flutter builds require permission to create plugin links. On Linux, audio playback requires GStreamer, and file selection requires a desktop portal or a supported dialog backend. The picker accepts MP3, M4A/AAC, WAV, FLAC, OGG, and Opus. Decoding depends on the platform's installed codecs.
