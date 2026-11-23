# Tunli

Tunli is an offline music player for Android, iOS, Windows, macOS, and Linux. It starts with an empty library. Use **Import** to choose audio files or, on desktop, scan a folder. Tunli copies each track into its private storage and keeps the original file intact.

**Tracks** supports search, sorting, genre and artist filters, and favorites. **Library** groups tracks by artist, album, and genre. The mini player stays available while you browse. Open it for the scrubber, shuffle and repeat controls, and the playback queue. Tunli restores the last track and position in a paused state.

**Share** opens the platform share interface with the current audio file when supported, and falls back to the track title and artist. **Equalizer** adjusts and remembers band levels on supported Android devices. On Windows, macOS, and Linux it offers a shortcut to system sound settings. On iOS it shows platform availability.

## Development

```sh
flutter pub get
flutter run
flutter analyze
flutter test
```

Windows Flutter builds require permission to create plugin links. On Linux, audio playback requires GStreamer, and file selection requires a desktop portal or a supported dialog backend. The picker accepts MP3, M4A/AAC, WAV, FLAC, OGG, and Opus. Decoding depends on the platform's installed codecs.

Playback runs in the app. Lock-screen controls and OS media notifications are follow-up work.
