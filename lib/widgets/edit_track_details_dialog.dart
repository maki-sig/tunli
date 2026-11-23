import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/artwork_format.dart';
import '../core/constants.dart';
import '../core/theme.dart';
import '../models/track.dart';
import 'artwork.dart';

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
});

Future<void> showEditTrackDetailsDialog(
  BuildContext context,
  Track track, {
  required Future<void> Function(TrackDetailsEdit) onSave,
}) => showDialog<void>(
  context: context,
  animationStyle: modalAnimation(context),
  builder: (_) => _EditTrackDetailsDialog(track: track, onSave: onSave),
);

class _EditTrackDetailsDialog extends StatefulWidget {
  const _EditTrackDetailsDialog({required this.track, required this.onSave});

  final Track track;
  final Future<void> Function(TrackDetailsEdit) onSave;

  @override
  State<_EditTrackDetailsDialog> createState() =>
      _EditTrackDetailsDialogState();
}

class _EditTrackDetailsDialogState extends State<_EditTrackDetailsDialog> {
  static final _digits = RegExp(r'^[0-9]*$');
  static const _fieldGap = 10.0;
  static const _buttonStyle = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(controlHeight, 40)),
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: AppSpacing.s),
    ),
    tapTargetSize: MaterialTapTargetSize.padded,
  );
  final _form = GlobalKey<FormState>();
  final _rejectedNumberFields = <String>{};
  late final _fields = {
    'Title': TextEditingController(text: widget.track.title),
    'Artist': TextEditingController(text: widget.track.artist),
    'Album': TextEditingController(text: widget.track.album),
    'Genre': TextEditingController(text: widget.track.genre),
    'Year': TextEditingController(text: widget.track.year?.toString()),
    'Track number': TextEditingController(
      text: widget.track.trackNumber?.toString(),
    ),
  };
  bool _saving = false;
  bool _saveFailed = false;
  bool _picking = false;
  bool _removeArt = false;
  String? _coverError;
  ({Uint8List bytes, String extension})? _cover;

  bool get _busy => _saving || _picking;
  bool get _hasCover =>
      _cover != null || (!_removeArt && widget.track.artPath != null);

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
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['jpg', 'jpeg', 'png'],
      );
      if (file == null || !mounted) return;
      final bytes = BytesBuilder(copy: false);
      if ((file.lengthSync() ?? 0) > artworkLimit) {
        throw const FormatException('Choose a cover up to 5 MB.');
      }
      await for (final chunk in file.readAsByteStream()) {
        if (!mounted) return;
        if (bytes.length + chunk.length > artworkLimit) {
          throw const FormatException('Choose a cover up to 5 MB.');
        }
        bytes.add(chunk);
      }
      final data = bytes.takeBytes();
      final extension = artworkExtension(data);
      if (extension == null) {
        throw const FormatException('Choose a valid JPG or PNG.');
      }
      final codec = await ui.instantiateImageCodec(
        data,
        targetWidth: 96,
        targetHeight: 96,
        allowUpscaling: false,
      );
      try {
        (await codec.getNextFrame()).image.dispose();
      } finally {
        codec.dispose();
      }
      if (!mounted) return;
      setState(() {
        _cover = (bytes: data, extension: extension);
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
    child: Dialog(
      constraints: const BoxConstraints(maxWidth: 480),
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.m,
        vertical: AppSpacing.m,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.l,
              AppSpacing.s,
              AppSpacing.s,
              0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: const Text('Edit Details', style: dialogTitle),
                  ),
                ),
                IconButton(
                  tooltip: 'Close editor',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: _saving ? null : () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          if (_saveFailed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.l),
              child: _error('Track details could not be saved. Try again.'),
            ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.l,
                AppSpacing.s,
                AppSpacing.l,
                AppSpacing.xs,
              ),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _coverSection(),
                    const SizedBox(height: AppSpacing.l),
                    for (final label in _fields.keys.take(4)) ...[
                      _field(label),
                      const SizedBox(height: _fieldGap),
                    ],
                    LayoutBuilder(
                      builder: (context, constraints) =>
                          constraints.maxWidth >= 360
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: _field('Year')),
                                const SizedBox(width: _fieldGap),
                                Expanded(child: _field('Track number')),
                              ],
                            )
                          : Column(
                              children: [
                                _field('Year'),
                                const SizedBox(height: _fieldGap),
                                _field('Track number'),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.l,
              AppSpacing.s,
              AppSpacing.l,
              AppSpacing.l,
            ),
            child: OverflowBar(
              alignment: MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: AppSpacing.s,
              children: [
                TextButton(
                  style: _buttonStyle,
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  style: _buttonStyle,
                  onPressed: _busy ? null : _save,
                  child: Text(_saving ? 'Saving…' : 'Save'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _coverSection() {
    final actions = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.s,
          runSpacing: AppSpacing.xs,
          children: [
            OutlinedButton(
              style: _buttonStyle,
              onPressed: _busy ? null : _pickCover,
              child: Text(_picking ? 'Reading…' : 'Change cover'),
            ),
            if (_hasCover)
              TextButton(
                style: _buttonStyle,
                onPressed: _busy ? null : _removeCover,
                child: const Text('Remove cover'),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text('JPG or PNG, up to 5 MB', style: context.metaText),
        if (_coverError case final error?) ...[
          const SizedBox(height: AppSpacing.xs),
          _error(error),
        ],
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Artwork(
            key: const ValueKey('cover-preview'),
            label: _value('Album'),
            size: constraints.maxWidth < 320 ? 64 : 80,
            path: _removeArt ? null : widget.track.artPath,
            bytes: _cover?.bytes,
          ),
          const SizedBox(width: AppSpacing.m),
          Expanded(child: actions),
        ],
      ),
    );
  }

  Widget _error(String message) => Semantics(
    liveRegion: true,
    child: Text(
      message,
      style: context.metaText.copyWith(color: context.palette.error),
    ),
  );

  Widget _field(String label) {
    final validator = switch (label) {
      'Year' => _validateYear,
      'Track number' => _validateTrackNumber,
      _ => null,
    };
    final last = label == 'Track number';
    return TextFormField(
      controller: _fields[label],
      enabled: !_saving,
      style: bodyText,
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.all(AppSpacing.s),
        labelText: label,
        labelStyle: const TextStyle(fontSize: 13),
        floatingLabelStyle: const TextStyle(fontSize: 16),
        errorMaxLines: 2,
        hintText: switch (label) {
          'Title' => 'Unknown title',
          'Artist' => 'Unknown artist',
          'Album' => 'Unknown album',
          'Genre' => 'Uncategorized',
          _ => null,
        },
      ),
      keyboardType: validator == null
          ? TextInputType.text
          : TextInputType.number,
      inputFormatters: validator == null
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
            ],
      forceErrorText: _rejectedNumberFields.contains(label)
          ? validator!('invalid')
          : null,
      validator: validator,
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onFieldSubmitted: last ? (_) => _save() : null,
    );
  }
}
