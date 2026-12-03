import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/artwork_picker.dart';
import '../core/theme.dart';
import '../models/playlist.dart';
import '../widgets/artwork.dart';

typedef PlaylistEdit = ({
  String name,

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
  static const _buttonHeight = 40.0;
  static const _buttonStyle = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(controlHeight, _buttonHeight)),
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: AppSpacing.s),
    ),
    tapTargetSize: MaterialTapTargetSize.padded,
  );
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.playlist?.name);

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

    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(),
                if (_saveFailed)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.edge,
                    ),
                    child: _error('Playlist could not be saved. Try again.'),
                  ),
                Expanded(child: _scrollingForm()),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.s,
      AppSpacing.s,
      AppSpacing.s,
      0,
    ),
    child: Row(
      children: [
        IconButton(
          tooltip: 'Close editor',
          icon: const Icon(Icons.arrow_back_rounded, size: 20),
          onPressed: _saving ? null : () => Navigator.pop(context),
        ),
        const SizedBox(width: AppSpacing.s),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              widget.playlist == null ? 'New playlist' : 'Edit playlist',
              style: pageTitle,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.s),
        FilledButton(
          key: const ValueKey('playlist-save'),
          style: _buttonStyle,
          onPressed: _busy ? null : _save,
          child: _saving
              ? const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: AppSpacing.s),
                    Text('Saving…'),
                  ],
                )
              : const Text('Save'),
        ),
      ],
    ),
  );

  Widget _scrollingForm() => LayoutBuilder(
    builder: (context, viewport) => SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: viewport.maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.edge,
            AppSpacing.s,
            AppSpacing.edge,
            AppSpacing.l,
          ),
          child: Center(
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _coverSection(),
                  const SizedBox(height: AppSpacing.l),
                  LayoutBuilder(builder: _nameField),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _nameField(BuildContext context, BoxConstraints constraints) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: constraints.maxWidth < 420 ? 88 : 104,
        child: Padding(
          padding: const EdgeInsets.only(top: AppSpacing.m),
          child: ExcludeSemantics(
            child: Text(
              'Name',
              style: labelText.copyWith(color: context.palette.muted),
            ),
          ),
        ),
      ),
      const SizedBox(width: AppSpacing.m),
      Expanded(
        child: Semantics(
          label: 'Playlist name',
          child: ValueListenableBuilder(
            valueListenable: _name,
            builder: (context, value, _) => TextFormField(
              key: const ValueKey('playlist-name'),
              controller: _name,
              enabled: !_saving,
              style: bodyText,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.all(10),
                errorMaxLines: 2,
                suffixIconConstraints: const BoxConstraints(
                  minWidth: 36,
                  minHeight: 36,
                ),
                suffixIcon: value.text.isEmpty
                    ? null
                    : TextFieldTapRegion(
                        child: ExcludeFocus(
                          child: IconButton(
                            tooltip: 'Clear playlist name',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 32,
                              height: 32,
                            ),
                            onPressed: _saving ? null : _name.clear,
                          ),
                        ),
                      ),
              ),
              inputFormatters: [LengthLimitingTextInputFormatter(80)],
              textInputAction: TextInputAction.done,
              validator: (value) => (value ?? '').trim().isEmpty
                  ? 'Enter a playlist name.'
                  : null,
              onTapOutside: (_) =>
                  FocusManager.instance.primaryFocus?.unfocus(),
              onFieldSubmitted: (_) => _save(),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _coverSection() => LayoutBuilder(
    builder: (context, constraints) {
      final existing = _removeCover ? null : widget.playlist?.coverPath;
      final hasCover = _cover != null || existing != null;
      final previewSize = (constraints.maxWidth * .36)
          .clamp(136.0, 184.0)
          .toDouble();
      return Column(
        children: [
          ValueListenableBuilder(
            valueListenable: _name,
            builder: (context, value, _) => Artwork(
              key: const ValueKey('playlist-cover-preview'),
              label: value.text,
              size: previewSize,
              path: existing,
              bytes: _cover?.bytes,
            ),
          ),
          const SizedBox(height: AppSpacing.m),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: hasCover ? 232 : 176),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: _buttonStyle,
                    onPressed: _busy ? null : _changeCover,
                    child: Text(
                      _picking ? 'Reading…' : 'Change cover',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                if (hasCover) ...[
                  const SizedBox(width: AppSpacing.s),
                  IconButton(
                    key: const ValueKey('playlist-remove-cover'),
                    tooltip: 'Remove cover',
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _cover = null;
                            _removeCover = true;
                            _coverError = null;
                          }),
                    icon: const Icon(Icons.close_rounded),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(controlHeight, _buttonHeight),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.padded,
                      side: BorderSide(color: context.palette.lineStrong),
                      foregroundColor: context.palette.text,
                    ).copyWith(overlayColor: context.palette.inkOverlay),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.s),
          Text(
            'JPG or PNG, up to 5 MB',
            style: context.metaText,
            textAlign: TextAlign.center,
          ),
          if (_coverError case final error?) ...[
            const SizedBox(height: AppSpacing.xs),
            _error(error, textAlign: TextAlign.center),
          ],
        ],
      );
    },
  );

  Widget _error(String message, {TextAlign? textAlign}) => Semantics(
    liveRegion: true,
    child: Text(
      message,
      textAlign: textAlign,
      style: context.metaText.copyWith(color: context.palette.error),
    ),
  );
}
