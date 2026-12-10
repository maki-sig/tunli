import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/app_scope.dart';
import '../core/constants.dart';
import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/folder_scan_service.dart';
import '../data/import_service.dart';
import '../data/youtube_downloader.dart';

import '../widgets/artwork.dart';
import '../widgets/section_header.dart';
import 'edit_track_details_page.dart';

class ImportPage extends StatefulWidget {
  const ImportPage({super.key, required this.storageBusy});

  final ValueNotifier<bool> storageBusy;

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  static const _contentWidth = 720.0;

  final _files = <ImportFile>[];
  final _ytUrl = TextEditingController();
  ImportService? _importer;
  bool _reading = false, _importing = false, _cancel = false;
  int _processed = 0, _total = 0;
  bool _downloading = false;
  bool _editing = false;
  bool _scanning = false, _cancelScan = false;
  String? _scanSummary;
  final _folderStatus = <String, String>{};
  final _scanChanges = ValueNotifier(0);
  String? _ytError;
  YouTubeDownloadProgress? _ytProgress;

  bool get _busy => _reading || _importing || _downloading || _editing;

  String get _ytLabel {
    final fraction = _ytProgress?.fraction;
    return switch (_ytProgress?.phase) {
      null => '',
      YouTubeDownloadPhase.converting => 'Converting link...',
      YouTubeDownloadPhase.preparing =>
        fraction == null
            ? 'Preparing download...'
            : 'Preparing download ${(fraction * 100).round()}%',
      YouTubeDownloadPhase.downloading =>
        fraction == null
            ? 'Downloading audio...'
            : 'Downloading ${(fraction * 100).round()}%',
    };
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final importer = AppScope.of(context).importer;
    if (identical(importer, _importer)) return;
    _importer?.library.removeListener(_libraryChanged);
    _importer = importer;
    importer.library.addListener(_libraryChanged);
    if (importer.supportsFolders) {
      final config = AppScope.of(context).settings.current;
      if (config.autoScanOnLaunch) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            unawaited(
              _scanFolders(
                config.importFolders,
                autoImport: config.autoImportScanned,
                reportOnCompletion: true,
              ),
            );
          }
        });
      }
    }
  }

  void _libraryChanged() {
    if (!mounted) return;
    setState(() => _importer?.markDuplicates(_files));
  }

  Future<void> _pick({required bool folder}) async {
    final importer = _importer!;
    FocusManager.instance.primaryFocus?.unfocus();
    if (folder) {
      try {
        final directory = await importer.folders.pick();
        if (mounted && directory != null) await _scanFolders([directory]);
      } catch (_) {
        if (mounted) {
          importer.library.reportWarning('The folder could not be opened.');
        }
      }
      return;
    }
    setState(() => _reading = true);
    try {
      final files = await importer.pickFiles();
      if (!mounted) return;
      setState(() => _files.addAll(files));
      for (final item in files) {
        if (!mounted) break;
        await importer.inspect(item);
        if (!mounted) {
          await item.release();
          break;
        }
        setState(() => importer.markDuplicates(_files));
      }
    } catch (_) {
      importer.library.reportWarning('The file picker could not be opened.');
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _scanFolders(
    List<String> folders, {
    bool autoImport = false,
    bool reportOnCompletion = false,
    bool device = false,
  }) async {
    if (_scanning || (!device && folders.isEmpty)) return;
    final importer = _importer!;
    final exclusions = AppScope.of(context).settings.current.excludedFolders;
    _cancelScan = false;
    setState(() => _scanning = true);
    var queued = 0, imported = 0, skipped = 0, scanned = 0;
    var capped = false;
    var failedFolders = 0;
    String? deviceError;
    void update(String message) {
      if (mounted) setState(() => _scanSummary = message);
    }

    try {
      for (final folder in device ? <String?>[null] : folders) {
        if (!mounted || _cancelScan || capped) break;
        final label = folder == null
            ? 'device audio'
            : FolderScanService.displayName(folder);
        final before = (queued, imported, skipped, scanned);
        update('Scanning $label…');
        try {
          final files = folder == null
              ? importer.folders.scanDevice(
                  exclusions,
                  isCancelled: () => !mounted || _cancelScan,
                )
              : importer.folders.scan(folder, exclusions);
          await for (final file in files) {
            if (!mounted || _cancelScan) break;
            scanned++;
            final item = ImportFile(
              file.name,
              file.path,
              documentUri: file.uri,
            );
            if (file.size case final size? when size > 0) {
              item.size = size;
              if (_known(item.fingerprint)) {
                skipped++;
                continue;
              }
            }
            if (queued + imported >= folderImportLimit) {
              capped = true;
              break;
            }
            await importer.inspect(item);
            if (!mounted || _cancelScan) {
              await item.release();
              break;
            }
            if (item.status != ImportStatus.ready || _known(item.fingerprint)) {
              skipped++;
              await item.release();
              continue;
            }
            if (!device && autoImport && !_busy && !widget.storageBusy.value) {
              widget.storageBusy.value = true;
              try {
                await importer.importOne(item);
              } finally {
                if (mounted) widget.storageBusy.value = false;
              }
            }
            if (!mounted || _cancelScan) {
              await item.release();
              break;
            }
            if (item.status == ImportStatus.done) {
              imported++;
            } else if (item.status == ImportStatus.ready ||
                item.status == ImportStatus.failed) {
              queued++;
              setState(() => _files.add(item));
            } else {
              skipped++;
              await item.release();
            }
            update(
              'Scanning $label… $scanned found, $queued queued, $imported imported, $skipped skipped.',
            );
          }
          if (folder == null) continue;
          _folderStatus[folder] = capped
              ? 'Scan limit reached'
              : _cancelScan
              ? 'Cancelled'
              : scanned == before.$4
              ? 'No audio found'
              : '${queued - before.$1} queued, ${imported - before.$2} imported, ${skipped - before.$3} skipped';
        } on AudioScanPermissionDenied {
          deviceError = 'Allow audio access in Android Settings to scan device audio, or use Choose folder.';
        } catch (_) {
          if (folder == null) {
            deviceError = 'Device audio could not be scanned. Try again or use Choose folder.';
          } else {
            failedFolders++;
            _folderStatus[folder] =
                'Folder could not be read. Check folder access.';
          }
        }
      }
    } finally {
      final prefix = _cancelScan
          ? 'Scan cancelled'
          : capped
          ? 'Scan limit reached'
          : 'Scan complete';
      if (mounted) {
        setState(() {
          _scanning = false;
          _scanSummary =
              deviceError ??
              '$prefix. $scanned found, $queued queued, $imported imported, $skipped skipped.'
                  '${failedFolders == 0 ? '' : ' Could not read $failedFolders folder(s). Check folder access.'}';
        });
      }
      if (mounted) {
        _scanChanges.value++;
        if (reportOnCompletion) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Folder scan: $queued ready for review, $imported added.'
                '${failedFolders == 0 ? '' : ' Some folders could not be read.'}',
              ),
            ),
          );
        }
      }
    }
  }

  bool _known(String fingerprint) =>
      _importer!.library.tracks.any(
        (track) => track.sourceFingerprint == fingerprint,
      ) ||
      _files.any(
        (item) =>
            item.fingerprint == fingerprint &&
            item.status != ImportStatus.failed,
      );

  Future<void> _manageFolders() async {
    final settings = AppScope.of(context).settings;
    Future<void> add(bool excluded) async {
      try {
        final folder = await _importer!.folders.pick();
        if (!mounted || folder == null) return;
        final current = excluded
            ? settings.current.excludedFolders
            : settings.current.importFolders;
        if (!current.contains(folder)) {
          await settings.setFolders([...current, folder], excluded: excluded);
        }
      } catch (_) {
        if (mounted) {
          _importer!.library.reportWarning(
            'Folder access could not be granted.',
          );
        }
      }
    }

    await showDialog<void>(
      context: context,
      animationStyle: modalAnimation(context),
      builder: (dialogContext) => ListenableBuilder(
        listenable: Listenable.merge([settings, _scanChanges]),
        builder: (_, _) {
          final config = settings.current;
          return AlertDialog(
            scrollable: true,
            title: const Text('Scan folders'),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Scan on launch'),
                    value: config.autoScanOnLaunch,
                    onChanged: settings.setAutoScanOnLaunch,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Import scanned tracks automatically'),
                    subtitle: const Text(
                      'When off, tracks go to Pending Files.',
                    ),
                    value: config.autoImportScanned,
                    onChanged: settings.setAutoImportScanned,
                  ),
                  for (final (label, folders, excluded) in [
                    ('Scan locations', config.importFolders, false),
                    ('Excluded folders', config.excludedFolders, true),
                  ]) ...[
                    Text(label, style: context.sectionText),
                    for (final folder in folders)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(FolderScanService.displayName(folder)),
                        subtitle: excluded || _folderStatus[folder] == null
                            ? null
                            : Text(_folderStatus[folder]!),
                        trailing: IconButton(
                          tooltip: 'Remove folder',
                          icon: const Icon(Icons.close),
                          onPressed: _scanning
                              ? null
                              : () => settings.setFolders(
                                  folders
                                      .where((entry) => entry != folder)
                                      .toList(),
                                  excluded: excluded,
                                ),
                        ),
                      ),
                    TextButton.icon(
                      onPressed: _scanning ? null : () => add(excluded),
                      icon: const Icon(Icons.add),
                      label: Text(excluded ? 'Add exclusion' : 'Add folder'),
                    ),
                  ],
                  if (settings.saveFailed)
                    TextButton(
                      onPressed: settings.retrySave,
                      child: const Text('Retry saving settings'),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
              FilledButton(
                onPressed: _scanning || config.importFolders.isEmpty
                    ? null
                    : () {
                        Navigator.pop(dialogContext);
                        unawaited(
                          _scanFolders(
                            config.importFolders,
                            autoImport: config.autoImportScanned,
                            reportOnCompletion: true,
                          ),
                        );
                      },
                child: const Text('Scan now'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _download() async {
    if (_busy) return;
    final importer = _importer!;
    final url = _ytUrl.text.trim();
    if (!YouTubeDownloader.isYouTubeUrl(url)) {
      setState(
        () => _ytError =
            'Enter a YouTube link, for example https://youtube.com/watch?v=...',
      );
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _downloading = true;
      _ytError = null;
      _ytProgress = const YouTubeDownloadProgress(
        YouTubeDownloadPhase.converting,
      );
    });
    try {
      final item = await importer.downloadYouTube(
        url,
        onProgress: (progress) {
          if (!mounted ||
              (progress.phase == _ytProgress?.phase &&
                  progress.fraction == _ytProgress?.fraction)) {
            return;
          }
          setState(() => _ytProgress = progress);
        },
      );
      if (!mounted) {
        await item.release();
        return;
      }
      if (_files.any((file) => file.fingerprint == item.fingerprint)) {
        await item.release();
        if (mounted) {
          setState(
            () => _ytError = 'This video is already in the pending list.',
          );
        }
        return;
      }
      setState(() {
        _files.add(item);
        importer.markDuplicates(_files);
        _ytUrl.clear();
      });
    } on YouTubeDownloadException catch (error) {
      if (mounted) setState(() => _ytError = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _ytError =
              'The download failed. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _downloading = false;
          _ytProgress = null;
        });
      }
    }
  }

  Future<void> _import() async {
    final importer = _importer!;
    final selected = _files
        .where((file) => file.status == ImportStatus.ready)
        .toList();
    if (selected.isEmpty || _busy || widget.storageBusy.value) return;
    widget.storageBusy.value = true;
    try {
      await _commitImport(importer, selected);
    } finally {
      if (mounted) {
        widget.storageBusy.value = false;
        if (_importing) setState(() => _importing = false);
      }
    }
  }

  Future<void> _commitImport(
    ImportService importer,
    List<ImportFile> selected,
  ) async {
    setState(() {
      _importing = true;
      _cancel = false;
      _total = selected.length;
      _processed = 0;
    });
    for (final item in selected) {
      if (!mounted || _cancel) break;
      setState(() => item.status = ImportStatus.importing);
      await importer.importOne(item);
      if (!mounted) {
        await item.release();
        return;
      }
      setState(() => _processed++);
    }
    if (!mounted) return;
    final imported = importer.library.tracks
        .map((track) => track.sourceFingerprint)
        .toSet();
    final cleared = <ImportFile>{};
    setState(() {
      _importing = false;
      importer.markDuplicates(_files);
      for (final file in _files) {
        if (file.status == ImportStatus.done ||
            (file.status == ImportStatus.duplicate &&
                imported.contains(file.fingerprint))) {
          cleared.add(file);
        }
      }
      _files.removeWhere(cleared.contains);
    });
    for (final file in cleared) {
      unawaited(file.release());
    }
  }

  void _remove(ImportFile file) {
    setState(() {
      _files.remove(file);
      _importer!.markDuplicates(_files);
    });
    unawaited(file.release());
  }

  void _clear() {
    for (final file in _files) {
      unawaited(file.release());
    }
    setState(_files.clear);
  }

  Future<void> _edit(ImportFile file) async {
    if (_busy || file.status != ImportStatus.ready) return;
    final importer = _importer!;
    setState(() => _editing = true);
    try {
      var art = file.art;
      final path = file.path;
      if (art == null && file.canReadEmbeddedArt && path != null) {
        try {
          art = await importer.metadata.cover(path);
        } catch (_) {
          // Cover art is optional when opening the editor.
        }
        if (art != null) file.art = art;
      }
      if (!mounted || file.status != ImportStatus.ready) return;
      final tags = file.tags!;
      await openTrackDetailsEditor(
        context,
        TrackDetailsDraft(
          title: tags.title,
          artist: tags.artist,
          album: tags.album,
          genre: tags.genre,
          year: tags.year,
          trackNumber: tags.trackNumber,
          artBytes: art?.bytes,
        ),
        onSave: (edit) async {
          file.tags = tags.withDetails(
            title: edit.title,
            artist: edit.artist,
            album: edit.album,
            genre: edit.genre,
            year: edit.year,
            trackNumber: edit.trackNumber,
          );
          if (edit.newArtBytes case final bytes?) {
            file.art = (bytes: bytes, extension: edit.newArtExtension!);
            file.artCleared = false;
          } else if (edit.removeArt) {
            file.art = null;
            file.artCleared = true;
          }
        },
      );
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  @override
  void dispose() {
    _scanChanges.dispose();
    _ytUrl.dispose();
    _importer?.library.removeListener(_libraryChanged);
    for (final file in _files) {
      if (file.status != ImportStatus.reading &&
          file.status != ImportStatus.importing) {
        unawaited(file.release());
      }
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final importer = AppScope.of(context).importer;
    final ready = _files
        .where((file) => file.status == ImportStatus.ready)
        .length;
    final bytes = _files.fold(0, (sum, file) => sum + file.size);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Center(
            child: ConstrainedBox(
              key: const ValueKey('import-content'),
              constraints: const BoxConstraints(maxWidth: _contentWidth),
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.edge,
                        AppSpacing.edge,
                        AppSpacing.edge,
                        0,
                      ),
                      child: Semantics(
                        header: true,
                        child: const Text('Import', style: pageTitle),
                      ),
                    ),
                  ),
                  _sectionHeader('From This Device'),
                  SliverToBoxAdapter(
                    child: _localCard(importer.supportsFolders),
                  ),
                  _sectionHeader('Download From YT URL'),
                  SliverToBoxAdapter(child: _urlCard()),
                  if (_files.isNotEmpty) ...[
                    _sectionHeader(
                      'Pending Files',
                      trailing: TextButton(
                        onPressed: _busy ? null : _clear,
                        child: const Text('Clear list'),
                      ),
                    ),
                    SliverList.builder(
                      itemCount: _files.length,
                      itemBuilder: (context, index) {
                        final file = _files[index];
                        return Padding(
                          key: ObjectKey(file),
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.edge,
                            0,
                            AppSpacing.edge,
                            AppSpacing.s,
                          ),
                          child: Card(
                            margin: EdgeInsets.zero,
                            child: _PendingFile(
                              file: file,
                              onRemove: _busy ? null : () => _remove(file),
                              onEdit: file.status == ImportStatus.ready
                                  ? () => _edit(file)
                                  : null,
                            ),
                          ),
                        );
                      },
                    ),
                  ],

                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.xl),
                  ),
                ],
              ),
            ),
          ),
        ),
        _actionBar(ready, bytes),
      ],
    );
  }

  Widget _sectionHeader(String label, {Widget? trailing}) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xl, bottom: AppSpacing.xs),
      child: SectionHeader(label, trailing: trailing),
    ),
  );

  Widget _card(Widget child, {Key? key}) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.edge),
    child: Card(
      key: key,
      margin: EdgeInsets.zero,
      child: Padding(padding: const EdgeInsets.all(AppSpacing.l), child: child),
    ),
  );

  Widget _localCard(bool supportsFolders) => _card(
    key: const ValueKey('import-local-card'),
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('MP3, M4A/AAC, WAV, FLAC, OGG/Opus', style: context.metaText),
        const SizedBox(height: AppSpacing.m),
        Wrap(
          spacing: AppSpacing.s,
          runSpacing: AppSpacing.s,
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : () => _pick(folder: false),
              icon: const Icon(Icons.audio_file_outlined),
              label: const Text('Choose files'),
            ),
            if (supportsFolders)
              OutlinedButton.icon(
                onPressed: _busy || _scanning
                    ? null
                    : () => _pick(folder: true),
                icon: const Icon(Icons.folder_open_rounded),
                label: const Text('Choose folder'),
              ),
            if (supportsFolders)
              OutlinedButton.icon(
                onPressed: _manageFolders,
                icon: const Icon(Icons.manage_search_rounded),
                label: const Text('Scan folders'),
              ),
            if (supportsFolders &&
                _importer?.folders.supportsDeviceScan == true)
              OutlinedButton.icon(
                onPressed: _busy || _scanning
                    ? null
                    : () => _scanFolders(const [], device: true),
                icon: const Icon(Icons.library_music_outlined),
                label: const Text('Auto import'),
              ),
          ],
        ),
        if (_scanSummary case final summary?) ...[
          const SizedBox(height: AppSpacing.s),
          Semantics(
            liveRegion: true,
            child: Text(summary, style: context.metaText),
          ),
          if (_scanning)
            TextButton(
              onPressed: () => _cancelScan = true,
              child: const Text('Cancel scan'),
            ),
        ],
        if (_reading) ...[
          const SizedBox(height: AppSpacing.m),
          const LinearProgressIndicator(semanticsLabel: 'Reading files'),
        ],
      ],
    ),
  );

  Widget _urlCard() => _card(
    key: const ValueKey('import-url-card'),
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                container: true,
                label: 'YouTube URL',
                child: TextField(
                  key: const ValueKey('yt-url-field'),
                  controller: _ytUrl,
                  readOnly: _downloading,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.done,
                  autocorrect: false,
                  enableSuggestions: false,
                  onTapOutside: (_) =>
                      FocusManager.instance.primaryFocus?.unfocus(),
                  onChanged: (_) {
                    if (_ytError != null) setState(() => _ytError = null);
                  },
                  onSubmitted: (_) => _download(),
                  decoration: searchFieldDecoration.copyWith(
                    hintText: 'Paste a YouTube URL',
                    prefixIcon: const Icon(Icons.link, size: 18),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.s),
            IconButton(
              key: const ValueKey('yt-download-button'),
              tooltip: 'Download audio',
              style: context.palette.searchActionStyle,
              onPressed: _busy ? null : _download,
              icon: const Icon(Icons.download_rounded, size: 21),
            ),
          ],
        ),
        if (_downloading) ...[
          const SizedBox(height: AppSpacing.m),
          LinearProgressIndicator(
            key: const ValueKey('yt-download-progress'),
            value: _ytProgress?.fraction,
            semanticsLabel: _ytLabel,
          ),
          const SizedBox(height: AppSpacing.xs),
          ExcludeSemantics(child: Text(_ytLabel, style: context.metaText)),
        ],
        if (_ytError case final error?) ...[
          const SizedBox(height: AppSpacing.s),
          Semantics(
            liveRegion: true,
            child: Text(
              error,
              key: const ValueKey('yt-download-error'),
              style: context.metaText.copyWith(color: context.palette.error),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _actionBar(int ready, int bytes) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) => SizeTransition(
        sizeFactor: animation,
        alignment: Alignment.bottomCenter,
        child: child,
      ),
      child: _files.isEmpty
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.m,
                AppSpacing.xs,
                AppSpacing.m,
                AppSpacing.s,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _contentWidth),
                  child: Material(
                    key: const ValueKey('import-action-bar'),
                    color: context.palette.raised,
                    shape: RoundedRectangleBorder(
                      borderRadius: AppRadius.standard,
                      side: BorderSide(color: context.palette.lineStrong),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_importing)
                          LinearProgressIndicator(
                            value: _total == 0 ? 0 : _processed / _total,
                            semanticsLabel: 'Import progress',
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.m,
                            vertical: AppSpacing.s,
                          ),
                          child: OverflowBar(
                            alignment: MainAxisAlignment.spaceBetween,
                            overflowAlignment: OverflowBarAlignment.start,
                            spacing: AppSpacing.s,
                            overflowSpacing: AppSpacing.xs,
                            children: [
                              Text(
                                _importing
                                    ? (_cancel
                                          ? 'Finishing current file…'
                                          : 'Importing ${(_processed + 1).clamp(1, _total)} of $_total…')
                                    : '${countLabel(_files.length, 'file')} · ${fileSizeLabel(bytes)}',
                                style: context.metaText.copyWith(
                                  fontFeatures: tabularFigures,
                                ),
                              ),
                              if (_importing)
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.close_rounded),
                                  onPressed: _cancel
                                      ? null
                                      : () => setState(() => _cancel = true),
                                  label: const Text('Cancel'),
                                )
                              else
                                ValueListenableBuilder(
                                  valueListenable: widget.storageBusy,
                                  builder: (context, storageBusy, _) =>
                                      FilledButton.icon(
                                        icon: const Icon(
                                          Icons.download_done_rounded,
                                        ),
                                        onPressed:
                                            _busy || ready == 0 || storageBusy
                                            ? null
                                            : _import,
                                        label: Text(
                                          'Import ${countLabel(ready, 'track')}',
                                        ),
                                      ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

class _PendingFile extends StatelessWidget {
  const _PendingFile({required this.file, this.onRemove, this.onEdit});

  final ImportFile file;
  final VoidCallback? onRemove, onEdit;

  @override
  Widget build(BuildContext context) {
    final tags = file.tags;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (file.art case final cover?) ...[
                Artwork(label: file.name, size: 40, bytes: cover.bytes),
                const SizedBox(width: AppSpacing.s),
              ],
              Expanded(
                child: Text(
                  file.name,
                  style: titleText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (onEdit != null) ...[
                IconButton(
                  tooltip: 'Edit metadata for ${file.name}',
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 20),
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
              IconButton(
                tooltip: 'Remove ${file.name} from pending files',
                onPressed: onRemove,
                icon: const Icon(Icons.close, size: 20),
              ),
            ],
          ),
          if (tags != null) ...[
            Text(
              [
                'Title: ${tags.title}',
                'Artist: ${tags.artist}',
                'Album: ${tags.album}',
                'Genre: ${tags.genre}',
                if (tags.year != null) 'Year: ${tags.year}',
                if (tags.trackNumber != null) 'Track: ${tags.trackNumber}',
                if (tags.duration != Duration.zero) clockTime(tags.duration),
              ].join(' \u00b7 '),
              style: context.metaText,
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          Text(
            [
              if (file.size > 0) fileSizeLabel(file.size),
              file.status.label,
              ?file.error,
            ].join(' · '),
            style: context.metaText.copyWith(
              color: file.status == ImportStatus.failed
                  ? context.palette.error
                  : context.palette.muted,
            ),
          ),
        ],
      ),
    );
  }
}
