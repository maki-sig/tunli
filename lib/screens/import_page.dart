import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/app_scope.dart';
import '../core/constants.dart';
import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/import_service.dart';
import '../data/metadata_service.dart';
import '../state/library_controller.dart';
import '../widgets/section_header.dart';

class ImportPage extends StatefulWidget {
  const ImportPage({super.key});

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  final _files = <ImportFile>[];
  ImportService? _importer;
  Object? _storageSnapshot;
  Future<int>? _storage;
  bool _reading = false, _importing = false, _removing = false, _cancel = false;
  int _processed = 0, _total = 0;
  bool get _busy => _reading || _importing || _removing;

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
    setState(() {
      _importing = false;
      importer.markDuplicates(_files);
    });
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
    final updated = await showDialog<TrackMetadata>(
      context: context,
      animationStyle: modalAnimation(context),
      builder: (context) => _EditMetadataDialog(tags: file.tags!),
    );
    if (mounted && updated != null) setState(() => file.tags = updated);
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
    final library = importer.library;
    final ready = _files
        .where((file) => file.status == ImportStatus.ready)
        .length;
    final bytes = _files.fold(0, (sum, file) => sum + file.size);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.edge,
                  AppSpacing.edge,
                  AppSpacing.edge,
                  0,
                ),
                sliver: SliverToBoxAdapter(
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
                      const SizedBox(height: AppSpacing.l),
                      Wrap(
                        spacing: AppSpacing.s,
                        runSpacing: AppSpacing.s,
                        children: [
                          FilledButton(
                            onPressed: _busy
                                ? null
                                : () => _pick(folder: false),
                            child: const Text('Choose files'),
                          ),
                          if (importer.supportsFolders)
                            OutlinedButton(
                              onPressed: _busy
                                  ? null
                                  : () => _pick(folder: true),
                              child: const Text('Choose folder'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (_reading)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: AppSpacing.edge,
                      vertical: AppSpacing.s,
                    ),
                    child: LinearProgressIndicator(
                      semanticsLabel: 'Reading files',
                    ),
                  ),
                ),
              if (_files.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.edge,
                      AppSpacing.s,
                      AppSpacing.edge,
                      AppSpacing.xxl,
                    ),
                    child: Text(
                      'MP3, M4A/AAC, WAV, FLAC, OGG/Opus',
                      style: context.metaText,
                    ),
                  ),
                )
              else ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.m),
                    child: SectionHeader(
                      'Pending files',
                      trailing: TextButton(
                        onPressed: _busy ? null : _clear,
                        child: const Text('Clear list'),
                      ),
                    ),
                  ),
                ),
                SliverList.builder(
                  itemCount: _files.length,
                  itemBuilder: (context, index) {
                    final file = _files[index];
                    return _PendingFile(
                      key: ObjectKey(file),
                      file: file,
                      onRemove: _busy ? null : () => _remove(file),
                      onEdit: !_busy && file.status == ImportStatus.ready
                          ? () => _edit(file)
                          : null,
                    );
                  },
                ),
                const SliverToBoxAdapter(
                  child: SizedBox(height: AppSpacing.xl),
                ),
              ],
              SliverToBoxAdapter(child: _storageSection(library)),
            ],
          ),
        ),
        if (_files.isNotEmpty)
          Material(
            color: context.palette.surface,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Divider(),
                if (_importing)
                  LinearProgressIndicator(
                    value: _total == 0 ? 0 : _processed / _total,
                    semanticsLabel: 'Import progress',
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.edge,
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
                          onPressed: _busy || ready == 0 ? null : _import,
                          child: Text('Import ${countLabel(ready, 'track')}'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _storageSection(LibraryController library) {
    if (!identical(library.tracks, _storageSnapshot)) {
      _storageSnapshot = library.tracks;
      _storage = library.storageUsage();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Storage'),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.edge,
            AppSpacing.s,
            AppSpacing.edge,
            AppSpacing.xl,
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.m,
            children: [
              FutureBuilder<int>(
                future: _storage,
                builder: (context, snapshot) => Text(
                  '${countLabel(library.tracks.length, 'track')} · ${fileSizeLabel(snapshot.data ?? 0)}',
                  style: context.metaText.copyWith(
                    fontFeatures: tabularFigures,
                  ),
                ),
              ),
              TextButton(
                onPressed: _busy || library.tracks.isEmpty ? null : _removeAll,
                style: TextButton.styleFrom(
                  foregroundColor: context.palette.muted,
                ),
                child: const Text('Remove all'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PendingFile extends StatelessWidget {
  const _PendingFile({
    super.key,
    required this.file,
    this.onRemove,
    this.onEdit,
  });

  final ImportFile file;
  final VoidCallback? onRemove, onEdit;

  @override
  Widget build(BuildContext context) {
    final tags = file.tags;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.edge,
        AppSpacing.s,
        AppSpacing.m,
        AppSpacing.s,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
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
              'Title: ${tags.title} · Artist: ${tags.artist} · '
              'Album: ${tags.album} · Genre: ${tags.genre}${tags.duration == Duration.zero ? '' : ' · ${clockTime(tags.duration)}'}',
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

class _EditMetadataDialog extends StatefulWidget {
  const _EditMetadataDialog({required this.tags});

  final TrackMetadata tags;

  @override
  State<_EditMetadataDialog> createState() => _EditMetadataDialogState();
}

class _EditMetadataDialogState extends State<_EditMetadataDialog> {
  late final _fields = {
    'Title': TextEditingController(text: widget.tags.title),
    'Artist': TextEditingController(text: widget.tags.artist),
    'Album': TextEditingController(text: widget.tags.album),
    'Genre': TextEditingController(text: widget.tags.genre),
  };

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit metadata'),
    titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
    contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
    actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final field in _fields.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.m),
            child: TextField(
              controller: field.value,
              decoration: InputDecoration(labelText: field.key),
            ),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final values = _fields.values.map((field) => field.text).toList();
          Navigator.pop(
            context,
            widget.tags.withLabels(values[0], values[1], values[2], values[3]),
          );
        },
        child: const Text('Save'),
      ),
    ],
  );
}
