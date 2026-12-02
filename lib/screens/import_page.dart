import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/app_scope.dart';
import '../core/constants.dart';
import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/import_service.dart';
import '../data/youtube_downloader.dart';
import '../state/library_controller.dart';
import '../widgets/artwork.dart';
import '../widgets/section_header.dart';
import 'edit_track_details_page.dart';

class ImportPage extends StatefulWidget {
  const ImportPage({super.key});

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  static const _contentWidth = 720.0;

  final _files = <ImportFile>[];
  final _ytUrl = TextEditingController();
  ImportService? _importer;
  Object? _storageSnapshot;
  Future<int>? _storage;
  bool _reading = false, _importing = false, _removing = false, _cancel = false;
  int _processed = 0, _total = 0;
  bool _downloading = false;
  bool _editing = false;
  String? _ytError;
  YouTubeDownloadProgress? _ytProgress;

  bool get _busy =>
      _reading || _importing || _removing || _downloading || _editing;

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
  }

  void _libraryChanged() {
    if (!mounted) return;
    setState(() => _importer?.markDuplicates(_files));
  }

  Future<void> _pick({required bool folder}) async {
    final importer = _importer!;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _reading = true);
    try {
      final selection = folder
          ? await importer.pickFolder()
          : (files: await importer.pickFiles(), capped: false);
      if (!mounted) return;
      setState(() => _files.addAll(selection.files));
      if (selection.capped) {
        importer.library.reportWarning(
          'Only the first $folderImportLimit audio files in the folder were added.',
        );
      }
      for (final item in selection.files) {
        if (!mounted) break;
        await importer.inspect(item);
        if (!mounted) {
          await item.release();
          break;
        }
        setState(() => importer.markDuplicates(_files));
      }
    } catch (_) {
      importer.library.reportWarning(
        folder
            ? 'The folder could not be opened.'
            : 'The file picker could not be opened.',
      );
    } finally {
      if (mounted) setState(() => _reading = false);
    }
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
    if (selected.isEmpty) return;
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
      if (art == null && !file.artCleared && path != null) {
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

  Future<void> _removeAll() async {
    final library = _importer!.library;
    final confirmed = await showDialog<bool>(
      context: context,
      animationStyle: modalAnimation(context),
      builder: (context) => AlertDialog(
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
        contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        title: const Text('Remove all music?'),
        content: const Text(
          'All tracks and artwork stored by Tunli will be removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: context.palette.error),
            child: const Text('Remove all'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _removing = true);
    try {
      await library.removeAll();
    } catch (_) {
      library.reportWarning('The library could not be cleared.');
    } finally {
      if (mounted) setState(() => _removing = false);
    }
  }

  @override
  void dispose() {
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: const Text('Import', style: pageTitle),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            'Files stay on this device.',
                            style: context.metaText,
                          ),
                        ],
                      ),
                    ),
                  ),
                  _sectionHeader('From this device'),
                  SliverToBoxAdapter(
                    child: _localCard(importer.supportsFolders),
                  ),
                  _sectionHeader('Download from YT URL'),
                  SliverToBoxAdapter(child: _urlCard()),
                  if (_files.isNotEmpty) ...[
                    _sectionHeader(
                      'Pending files',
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
                  _sectionHeader('Storage'),
                  SliverToBoxAdapter(child: _storageCard(importer.library)),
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
            FilledButton(
              onPressed: _busy ? null : () => _pick(folder: false),
              child: const Text('Choose files'),
            ),
            if (supportsFolders)
              OutlinedButton(
                onPressed: _busy ? null : () => _pick(folder: true),
                child: const Text('Choose folder'),
              ),
          ],
        ),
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

  Widget _storageCard(LibraryController library) {
    if (!identical(library.tracks, _storageSnapshot)) {
      _storageSnapshot = library.tracks;
      _storage = library.storageUsage();
    }
    return _card(
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.m,
        children: [
          FutureBuilder<int>(
            future: _storage,
            builder: (context, snapshot) => Text(
              '${countLabel(library.tracks.length, 'track')} · ${fileSizeLabel(snapshot.data ?? 0)}',
              style: context.metaText.copyWith(fontFeatures: tabularFigures),
            ),
          ),
          TextButton(
            onPressed: _busy || library.tracks.isEmpty ? null : _removeAll,
            style: TextButton.styleFrom(foregroundColor: context.palette.muted),
            child: const Text('Remove all'),
          ),
        ],
      ),
    );
  }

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
                                OutlinedButton(
                                  onPressed: _cancel
                                      ? null
                                      : () => setState(() => _cancel = true),
                                  child: const Text('Cancel'),
                                )
                              else
                                FilledButton(
                                  onPressed: _busy || ready == 0
                                      ? null
                                      : _import,
                                  child: Text(
                                    'Import ${countLabel(ready, 'track')}',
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
