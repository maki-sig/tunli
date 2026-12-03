import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/artwork_picker.dart';
import '../core/theme.dart';
import '../models/track.dart';
import '../widgets/artwork.dart';

typedef TrackDetailsEdit = ({
  String title,
  String artist,
  String album,
  String genre,
  int? year,
  int? trackNumber,
  Uint8List? newArtBytes,
  String? newArtExtension,
  bool removeArt,
  String? removeLyricsPath,
});

class TrackDetailsDraft {
  const TrackDetailsDraft({
    required this.title,
    required this.artist,
    required this.album,
    required this.genre,
    this.year,
    this.trackNumber,
    this.artPath,
    this.lyricsPath,
    this.artBytes,
  });

  final String title, artist, album, genre;
  final int? year, trackNumber;
  final String? artPath, lyricsPath;
  final Uint8List? artBytes;
}

Future<void> openEditTrackDetails(
  BuildContext context,
  Track track, {
  required Future<void> Function(TrackDetailsEdit) onSave,
}) => openTrackDetailsEditor(
  context,
  TrackDetailsDraft(
    title: track.title,
    artist: track.artist,
    album: track.album,
    genre: track.genre,
    year: track.year,
    trackNumber: track.trackNumber,
    artPath: track.artPath,
    lyricsPath: track.lyricsPath,
  ),
  onSave: onSave,
);

Future<void> openTrackDetailsEditor(
  BuildContext context,
  TrackDetailsDraft initial, {
  required Future<void> Function(TrackDetailsEdit) onSave,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => EditTrackDetailsPage(initial: initial, onSave: onSave),
  ),
);

class EditTrackDetailsPage extends StatefulWidget {
  const EditTrackDetailsPage({
    super.key,
    required this.initial,
    required this.onSave,
  });

  final TrackDetailsDraft initial;
  final Future<void> Function(TrackDetailsEdit) onSave;

  @override
  State<EditTrackDetailsPage> createState() => _EditTrackDetailsPageState();
}

class _EditTrackDetailsPageState extends State<EditTrackDetailsPage> {
  static final _digits = RegExp(r'^[0-9]*$');
  static const _fieldGap = AppSpacing.m;
  static const _buttonHeight = 40.0;
  static const _buttonStyle = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(controlHeight, _buttonHeight)),
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: AppSpacing.s),
    ),
    tapTargetSize: MaterialTapTargetSize.padded,
  );
  final _form = GlobalKey<FormState>();
  final _rejectedNumberFields = <String>{};
  late final _fields = {
    'Title': TextEditingController(text: widget.initial.title),
    'Artist': TextEditingController(text: widget.initial.artist),
    'Album': TextEditingController(text: widget.initial.album),
    'Genre': TextEditingController(text: widget.initial.genre),
    'Year': TextEditingController(text: widget.initial.year?.toString()),
    'Track number': TextEditingController(
      text: widget.initial.trackNumber?.toString(),
    ),
  };
  late final _fieldKeys = {
    for (final label in _fields.keys)
      label: GlobalKey<FormFieldState<String>>(),
  };
  bool _saving = false;
  bool _saveFailed = false;
  bool _picking = false;
  bool _removeArt = false;
  bool _removeLyrics = false;
  String? _coverError;
  ({Uint8List bytes, String extension})? _cover;

  bool get _busy => _saving || _picking;
  bool get _hasCover =>
      _cover != null ||
      (!_removeArt &&
          (widget.initial.artPath != null || widget.initial.artBytes != null));

  String _value(String label) => _fields[label]!.text.trim();

  int? _parseNumber(String text) =>
      _digits.hasMatch(text) ? int.tryParse(text, radix: 10) : null;

  String? _validateYear(String? input) {
    final text = input?.trim() ?? '';
    if (text.isEmpty) return null;
    final year = _parseNumber(text);
    return year != null && year <= 9999 ? null : 'Enter a year from 0 to 9999.';
  }

  String? _validateTrackNumber(String? input) {
    final text = input?.trim() ?? '';
    if (text.isEmpty) return null;
    final number = _parseNumber(text);
    return number != null && number > 0
        ? null
        : 'Enter a positive track number.';
  }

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

    final edit = (
      title: _value('Title'),
      artist: _value('Artist'),
      album: _value('Album'),
      genre: _value('Genre'),
      year: _parseNumber(_value('Year')),
      trackNumber: _parseNumber(_value('Track number')),
      newArtBytes: _cover?.bytes,
      newArtExtension: _cover?.extension,
      removeArt: _removeArt,
      removeLyricsPath: _removeLyrics ? widget.initial.lyricsPath : null,
    );
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      await widget.onSave(edit);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveFailed = true;
      });
    }
  }

  Future<void> _pickCover() async {
    setState(() {
      _picking = true;
      _coverError = null;
    });
    try {
      final cover = await pickArtwork();
      if (!mounted || cover == null) return;
      setState(() {
        _cover = cover;
        _removeArt = false;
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

  void _removeCover() => setState(() {
    _cover = null;
    _removeArt = true;
    _coverError = null;
  });

  void _clearField(String label) {
    if (_rejectedNumberFields.contains(label)) {
      setState(() => _rejectedNumberFields.remove(label));
    }
    _fields[label]!.clear();
    _fieldKeys[label]!.currentState?.validate();
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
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
                _header(context),
                if (_saveFailed)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.edge,
                    ),
                    child: _error(
                      'Track details could not be saved. Try again.',
                    ),
                  ),
                Expanded(child: _scrollingForm()),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _header(BuildContext context) => Padding(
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
            child: const Text('Edit', style: pageTitle),
          ),
        ),
        const SizedBox(width: AppSpacing.s),
        _saveButton(),
      ],
    ),
  );

  Widget _saveButton() => FilledButton(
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
                  LayoutBuilder(builder: _formFields),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _formFields(BuildContext _, BoxConstraints constraints) {
    final labelWidth = constraints.maxWidth < 420 ? 88.0 : 104.0;
    final year = _fieldRow('Year', labelWidth);
    final trackNumber = _fieldRow('Track number', labelWidth);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final label in _fields.keys.take(4)) ...[
          _fieldRow(label, labelWidth),
          const SizedBox(height: _fieldGap),
        ],
        if (constraints.maxWidth >= 520)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: year),
              const SizedBox(width: _fieldGap),
              Expanded(child: trackNumber),
            ],
          )
        else ...[
          year,
          const SizedBox(height: _fieldGap),
          trackNumber,
        ],
        if (widget.initial.lyricsPath != null) ...[
          const SizedBox(height: _fieldGap),
          _labeledRow(
            'Lyrics',
            labelWidth,
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: _removeLyrics
                  ? Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.m),
                      child: Semantics(
                        liveRegion: true,
                        child: const Text(
                          'Lyrics will be removed when you save.',
                          style: bodyText,
                        ),
                      ),
                    )
                  : OutlinedButton(
                      key: const ValueKey('edit-remove-lyrics'),
                      style: _buttonStyle,
                      onPressed: _busy
                          ? null
                          : () => setState(() => _removeLyrics = true),
                      child: const Text('Remove lyrics'),
                    ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _fieldRow(String label, double labelWidth) =>
      _labeledRow(label, labelWidth, _field(label));

  Widget _labeledRow(String label, double labelWidth, Widget child) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: labelWidth,
        child: Padding(
          padding: const EdgeInsets.only(top: AppSpacing.m),
          child: ExcludeSemantics(
            child: Text(
              label,
              key: ValueKey('edit-label-$label'),
              style: labelText.copyWith(color: context.palette.muted),
              maxLines: 2,
            ),
          ),
        ),
      ),
      const SizedBox(width: AppSpacing.m),
      Expanded(child: child),
    ],
  );

  Widget _coverSection() => LayoutBuilder(
    builder: (context, constraints) {
      final previewSize = (constraints.maxWidth * .36)
          .clamp(136.0, 184.0)
          .toDouble();
      final hasCover = _hasCover;
      return Column(
        children: [
          Artwork(
            key: const ValueKey('cover-preview'),
            label: _value('Album'),
            size: previewSize,
            path: _removeArt ? null : widget.initial.artPath,
            bytes:
                _cover?.bytes ?? (_removeArt ? null : widget.initial.artBytes),
          ),
          const SizedBox(height: AppSpacing.m),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: hasCover ? 232 : 176),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: _buttonStyle,
                    onPressed: _busy ? null : _pickCover,
                    child: Text(
                      _picking ? 'Reading…' : 'Change cover',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                if (hasCover) ...[
                  const SizedBox(width: AppSpacing.s),
                  IconButton(
                    key: const ValueKey('remove-cover-button'),
                    tooltip: 'Remove cover',
                    onPressed: _busy ? null : _removeCover,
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

  Widget _field(String label) {
    final controller = _fields[label]!;
    final validator = switch (label) {
      'Year' => _validateYear,
      'Track number' => _validateTrackNumber,
      _ => null,
    };
    final last = label == 'Track number';
    final formatters = validator == null
        ? null
        : [
            TextInputFormatter.withFunction((previous, next) {
              if (_digits.hasMatch(next.text)) {
                if (_rejectedNumberFields.contains(label)) {
                  setState(() => _rejectedNumberFields.remove(label));
                }
                return next;
              }
              setState(() => _rejectedNumberFields.add(label));
              return previous;
            }),
          ];
    return Semantics(
      label: label,
      child: ValueListenableBuilder<TextEditingValue>(
        key: ValueKey('edit-field-$label'),
        valueListenable: controller,
        builder: (context, value, _) => TextFormField(
          key: _fieldKeys[label],
          controller: controller,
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
                        tooltip: 'Clear $label',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 32,
                          height: 32,
                        ),
                        onPressed: _saving ? null : () => _clearField(label),
                      ),
                    ),
                  ),
          ),
          onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          keyboardType: validator == null
              ? TextInputType.text
              : TextInputType.number,
          textCapitalization: validator == null
              ? TextCapitalization.words
              : TextCapitalization.none,
          inputFormatters: formatters,
          forceErrorText: _rejectedNumberFields.contains(label)
              ? validator!('invalid')
              : null,
          validator: validator,
          textInputAction: last ? TextInputAction.done : TextInputAction.next,
          onFieldSubmitted: last ? (_) => _save() : null,
        ),
      ),
    );
  }
}
