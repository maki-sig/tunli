import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/artwork_picker.dart';
import '../core/theme.dart';
import '../models/playlist.dart';
import '../widgets/artwork.dart';

typedef PlaylistEdit = ({
  String name,
  String description,
  Uint8List? newCoverBytes,
  String? newCoverExtension,
  bool removeCover,
});

Future<void> openPlaylistEditor(
  BuildContext context, {
  Playlist? playlist,
  required Future<void> Function(PlaylistEdit edit) onSave,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => _PlaylistEditor(playlist: playlist, onSave: onSave),
  ),
);

class _PlaylistEditor extends StatefulWidget {
  const _PlaylistEditor({required this.playlist, required this.onSave});

  final Playlist? playlist;
  final Future<void> Function(PlaylistEdit) onSave;

  @override
  State<_PlaylistEditor> createState() => _PlaylistEditorState();
}

class _PlaylistEditorState extends State<_PlaylistEditor> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.playlist?.name);
  late final _description = TextEditingController(
    text: widget.playlist?.description,
  );
  bool _saving = false,
      _picking = false,
      _removeCover = false,
      _saveFailed = false;
  String? _coverError;
  ({Uint8List bytes, String extension})? _cover;

  bool get _busy => _saving || _picking;

  Future<void> _save() async {
    if (_busy) return;
    final invalid = _form.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      final field = invalid.first;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (field.mounted) Scrollable.ensureVisible(field.context);
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      await widget.onSave((
        name: _name.text.trim(),
        description: _description.text.trim(),
        newCoverBytes: _cover?.bytes,
        newCoverExtension: _cover?.extension,
        removeCover: _removeCover,
      ));
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveFailed = true;
      });
    }
  }

  Future<void> _changeCover() async {
    setState(() {
      _picking = true;
      _coverError = null;
    });
    try {
      final cover = await pickArtwork();
      if (!mounted || cover == null) return;
      setState(() {
        _cover = cover;
        _removeCover = false;
      });
    } on FormatException catch (error) {
      if (mounted) setState(() => _coverError = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _coverError = 'This cover could not be opened.');
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.s,
                    AppSpacing.s,
                    AppSpacing.edge,
                    AppSpacing.s,
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Close editor',
                        icon: const Icon(Icons.arrow_back_rounded, size: 20),
                        onPressed: _saving
                            ? null
                            : () => Navigator.pop(context),
                      ),
                      const SizedBox(width: AppSpacing.s),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            widget.playlist == null
                                ? 'New playlist'
                                : 'Edit playlist',
                            style: pageTitle,
                          ),
                        ),
                      ),
                      FilledButton(
                        key: const ValueKey('playlist-save'),
                        onPressed: _busy ? null : _save,
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                if (_saveFailed)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.edge,
                      AppSpacing.s,
                      AppSpacing.edge,
                      0,
                    ),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        'Playlist could not be saved. Try again.',
                        style: context.metaText.copyWith(
                          color: context.palette.error,
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: Form(
                    key: _form,
                    child: ListView(
                      padding: const EdgeInsets.all(AppSpacing.edge),
                      children: [
                        _coverSection(),
                        const SizedBox(height: AppSpacing.xl),
                        Text('Name', style: context.metaText),
                        const SizedBox(height: AppSpacing.xs),
                        Semantics(
                          label: 'Playlist name',
                          child: TextFormField(
                            key: const ValueKey('playlist-name'),
                            controller: _name,
                            enabled: !_saving,
                            maxLength: 80,
                            textInputAction: TextInputAction.next,
                            validator: (value) => (value ?? '').trim().isEmpty
                                ? 'Enter a playlist name.'
                                : null,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.m),
                        Text('Description', style: context.metaText),
                        const SizedBox(height: AppSpacing.xs),
                        Semantics(
                          label: 'Description',
                          child: TextFormField(
                            key: const ValueKey('playlist-description'),
                            controller: _description,
                            enabled: !_saving,
                            minLines: 2,
                            maxLines: 4,
                            maxLength: 500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _coverSection() {
    final existing = _removeCover ? null : widget.playlist?.coverPath;
    final size = MediaQuery.sizeOf(context).width < 400 ? 136.0 : 168.0;
    return Column(
      children: [
        ValueListenableBuilder(
          valueListenable: _name,
          builder: (context, value, _) => Artwork(
            key: const ValueKey('playlist-cover-preview'),
            label: value.text,
            size: size,
            path: existing,
            bytes: _cover?.bytes,
          ),
        ),
        const SizedBox(height: AppSpacing.m),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: AppSpacing.s,
          runSpacing: AppSpacing.s,
          children: [
            OutlinedButton(
              onPressed: _busy ? null : _changeCover,
              child: const Text('Change cover'),
            ),
            if (_cover != null || existing != null)
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _cover = null;
                        _removeCover = true;
                        _coverError = null;
                      }),
                child: const Text('Remove cover'),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text('JPG or PNG, up to 5 MB', style: context.metaText),
        if (_coverError case final error?)
          Semantics(
            liveRegion: true,
            child: Text(
              error,
              style: context.metaText.copyWith(color: context.palette.error),
            ),
          ),
      ],
    );
  }
}
