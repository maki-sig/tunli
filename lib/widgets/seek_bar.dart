import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

class SeekBar extends StatefulWidget {
  const SeekBar({
    super.key,
    required this.progress,
    this.onSeekStart,
    this.onSeekUpdate,
    this.onSeekEnd,
    this.onSeekCancel,
    this.semanticsLabel = 'Playback position',
    this.keyboardStep = .05,
    this.trackHeight = 3,
    this.hitHeight = controlHeight,
    this.color,
    this.trackColor,
  });

  final double progress, keyboardStep, trackHeight, hitHeight;
  final Color? color, trackColor;
  final ValueChanged<double>? onSeekStart, onSeekUpdate, onSeekEnd;
  final VoidCallback? onSeekCancel;
  final String semanticsLabel;

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  final _focus = FocusNode();
  double? _preview;
  bool _focused = false;
  bool get _interactive => widget.onSeekEnd != null;
  double get _progress => _preview ?? _safe(widget.progress);

  double _safe(double value) => value.isFinite ? value.clamp(0.0, 1.0) : 0;
  String _percent(double value) => '${(_safe(value) * 100).round()} percent';

  void _commit(double value) => widget.onSeekEnd?.call(_safe(value));

  void _cancel() {
    if (_preview == null) return;
    setState(() => _preview = null);
    widget.onSeekCancel?.call();
  }

  @override
  void didUpdateWidget(SeekBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_interactive && _preview != null) _preview = null;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    slider: true,
    enabled: _interactive,
    label: widget.semanticsLabel,
    value: _percent(_progress),
    increasedValue: _interactive ? _percent(_progress + .05) : null,
    decreasedValue: _interactive ? _percent(_progress - .05) : null,
    onIncrease: _interactive ? () => _commit(_progress + .05) : null,
    onDecrease: _interactive ? () => _commit(_progress - .05) : null,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final palette = context.palette;
        final baseTrack = widget.trackColor ?? palette.lineStrong;
        final trackColor = _focused
            ? Color.lerp(baseTrack, palette.text, .35)!
            : baseTrack;
        final width = constraints.maxWidth;
        double valueAt(Offset position) =>
            width > 0 ? _safe(position.dx / width) : 0;
        final bar = SizedBox(
          height: widget.hitHeight,
          child: Center(
            child: SizedBox(
              height: widget.trackHeight,
              width: double.infinity,
              child: CustomPaint(
                painter: _SeekBarPainter(
                  progress: _progress,
                  color: widget.color ?? palette.primary,
                  trackColor: trackColor,
                ),
              ),
            ),
          ),
        );
        if (!_interactive) return bar;
        return Focus(
          focusNode: _focus,
          onFocusChange: (value) => setState(() => _focused = value),
          onKeyEvent: (_, event) {
            if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
              return KeyEventResult.ignored;
            }
            final delta = switch (event.logicalKey) {
              LogicalKeyboardKey.arrowLeft => -widget.keyboardStep,
              LogicalKeyboardKey.arrowRight => widget.keyboardStep,
              _ => 0.0,
            };
            if (delta == 0) return KeyEventResult.ignored;
            _commit(_progress + delta);
            return KeyEventResult.handled;
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapUp: (details) {
              _focus.requestFocus();
              _commit(valueAt(details.localPosition));
            },
            onHorizontalDragStart: (details) {
              _focus.requestFocus();
              final value = valueAt(details.localPosition);
              setState(() => _preview = value);
              widget.onSeekStart?.call(value);
            },
            onHorizontalDragUpdate: (details) {
              final value = valueAt(details.localPosition);
              setState(() => _preview = value);
              widget.onSeekUpdate?.call(value);
            },
            onHorizontalDragEnd: (_) {
              final value = _preview;
              if (value == null) return;
              setState(() => _preview = null);
              _commit(value);
            },
            onHorizontalDragCancel: _cancel,
            child: bar,
          ),
        );
      },
    ),
  );
}

class _SeekBarPainter extends CustomPainter {
  const _SeekBarPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
  });

  final double progress;
  final Color color, trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, radius),
      Paint()..color = trackColor,
    );
    if (progress > 0) {
      final width = math.min(
        size.width,
        math.max(size.width * progress, size.height),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, width, size.height),
          radius,
        ),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_SeekBarPainter old) =>
      old.progress != progress ||
      old.color != color ||
      old.trackColor != trackColor;
}
