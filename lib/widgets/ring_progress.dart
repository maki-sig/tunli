import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

class RingProgress extends StatefulWidget {
  const RingProgress({
    super.key,
    required this.progress,
    required this.size,
    required this.strokeWidth,
    this.color,
    this.trackColor,
    this.center,
    this.onSeekStart,
    this.onSeekUpdate,
    this.onSeekEnd,
    this.onSeekCancel,
    this.semanticsLabel = 'Playback position',
    this.keyboardStep = .05,
  });

  final double progress, size, strokeWidth, keyboardStep;
  final Color? color, trackColor;
  final Widget? center;
  final ValueChanged<double>? onSeekStart, onSeekUpdate, onSeekEnd;
  final VoidCallback? onSeekCancel;
  final String semanticsLabel;

  @override
  State<RingProgress> createState() => _RingProgressState();
}

class _RingProgressState extends State<RingProgress> {
  final _focus = FocusNode();
  double? _preview;
  bool _validStart = false, _focused = false;
  bool get _interactive => widget.onSeekEnd != null;
  double get _progress => _preview ?? _safe(widget.progress);

  double _safe(double value) => value.isFinite ? value.clamp(0.0, 1.0) : 0;

  Offset _relative(Offset offset) =>
      offset - Offset(widget.size / 2, widget.size / 2);

  bool _inBand(Offset offset) {
    final radius = (widget.size - widget.strokeWidth) / 2;
    return (_relative(offset).distance - radius).abs() <= 24;
  }

  double _angle(Offset offset) {
    final point = _relative(offset);
    const circle = 2 * math.pi;
    return ((math.atan2(point.dy, point.dx) + math.pi / 2) % circle) / circle;
  }

  void _commit(double value) => widget.onSeekEnd?.call(_safe(value));

  void _cancel() {
    _validStart = false;
    if (_preview == null) return;
    setState(() => _preview = null);
    widget.onSeekCancel?.call();
  }

  @override
  void didUpdateWidget(RingProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_interactive && _preview != null) {
      _preview = null;
      _validStart = false;
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final ring = SizedBox.square(
      dimension: widget.size,
      child: CustomPaint(
        painter: _RingPainter(
          progress: _progress,
          strokeWidth: widget.strokeWidth,
          color: widget.color ?? palette.primary,
          trackColor: _focused
              ? palette.muted
              : widget.trackColor ?? palette.line,
        ),
        child: Center(child: widget.center),
      ),
    );
    if (!_interactive) return ring;
    String percent(double value) => '${(_safe(value) * 100).round()} percent';
    return Semantics(
      slider: true,
      label: widget.semanticsLabel,
      value: percent(_progress),
      increasedValue: percent(_progress + .05),
      decreasedValue: percent(_progress - .05),
      onIncrease: () => _commit(_progress + .05),
      onDecrease: () => _commit(_progress - .05),
      child: Focus(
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
          dragStartBehavior: DragStartBehavior.down,
          onTapUp: (details) {
            if (_inBand(details.localPosition)) {
              _focus.requestFocus();
              _commit(_angle(details.localPosition));
            }
          },
          onPanDown: (details) => _validStart = _inBand(details.localPosition),
          onPanStart: (details) {
            if (!_validStart) return;
            _focus.requestFocus();
            final value = _angle(details.localPosition);
            setState(() => _preview = value);
            widget.onSeekStart?.call(value);
          },
          onPanUpdate: (details) {
            if (!_validStart) return;
            final value = _angle(details.localPosition);
            setState(() => _preview = value);
            widget.onSeekUpdate?.call(value);
          },
          onPanEnd: (_) {
            final value = _preview;
            _validStart = false;
            if (value == null) return;
            setState(() => _preview = null);
            _commit(value);
          },
          onPanCancel: _cancel,
          child: ring,
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.strokeWidth,
    required this.color,
    required this.trackColor,
  });

  final double progress, strokeWidth;
  final Color color, trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - strokeWidth) / 2;
    if (radius <= 0) return;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.butt
      ..strokeWidth = strokeWidth
      ..color = trackColor;
    canvas.drawCircle(center, radius, paint);
    if (progress <= 0) return;
    paint.color = color;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress ||
      old.strokeWidth != strokeWidth ||
      old.color != color ||
      old.trackColor != trackColor;
}
