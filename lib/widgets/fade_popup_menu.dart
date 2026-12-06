import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:material_ui/material_ui.dart';

enum FadeMenuPlacement { belowEnd, aboveEnd, belowStart }

Future<T?> showFadePopupMenu<T>({
  required BuildContext anchor,
  required List<PopupMenuEntry<T>> items,
  FadeMenuPlacement placement = FadeMenuPlacement.belowEnd,
  BuildContext? boundsContext,
  T? initialValue,
}) {
  if (items.isEmpty) return Future.value();
  final navigator = Navigator.of(anchor);
  final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;

  Rect boundsOf(BuildContext context) {
    final box = context.findRenderObject()! as RenderBox;
    return Rect.fromPoints(
      box.localToGlobal(Offset.zero, ancestor: overlay),
      box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
    );
  }

  return navigator.push<T>(
    _FadePopupRoute<T>(
      anchor: boundsOf(anchor),
      panelBounds: boundsContext == null ? null : boundsOf(boundsContext),
      items: items,
      placement: placement,
      initialValue: initialValue,
      label: MaterialLocalizations.of(anchor).popupMenuLabel,
      barrierLabel: MaterialLocalizations.of(anchor).modalBarrierDismissLabel,
      themes: InheritedTheme.capture(from: anchor, to: navigator.context),
      reduceMotion: MediaQuery.disableAnimationsOf(anchor),
    ),
  );
}

class FadePopupMenuButton<T> extends StatefulWidget {
  const FadePopupMenuButton({
    super.key,
    required this.itemBuilder,
    required this.onSelected,
    required this.icon,
    required this.tooltip,
    this.style,
    this.enabled = true,
    this.initialValue,
    this.boundsContext,
  });

  final List<PopupMenuEntry<T>> Function(BuildContext) itemBuilder;
  final ValueChanged<T> onSelected;
  final Widget icon;
  final String tooltip;
  final ButtonStyle? style;
  final bool enabled;
  final T? initialValue;
  final BuildContext? boundsContext;

  @override
  State<FadePopupMenuButton<T>> createState() => FadePopupMenuButtonState<T>();
}

class FadePopupMenuButtonState<T> extends State<FadePopupMenuButton<T>> {
  bool _open = false;

  Future<void> showButtonMenu() async {
    if (_open || !widget.enabled) return;
    setState(() => _open = true);
    try {
      final selected = await showFadePopupMenu(
        anchor: context,
        items: widget.itemBuilder(context),
        initialValue: widget.initialValue,
        boundsContext: widget.boundsContext,
      );
      if (mounted && selected != null) widget.onSelected(selected);
    } finally {
      if (mounted) setState(() => _open = false);
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    icon: Semantics(expanded: _open, child: widget.icon),
    tooltip: widget.tooltip,
    style: widget.style,
    padding: EdgeInsets.zero,
    onPressed: widget.enabled ? showButtonMenu : null,
  );
}

class _FadePopupRoute<T> extends PopupRoute<T> {
  _FadePopupRoute({
    required this.anchor,
    required this.panelBounds,
    required this.items,
    required this.placement,
    required this.initialValue,
    required this.label,
    required this.barrierLabel,
    required this.themes,
    required this.reduceMotion,
  }) : super(
         requestFocus: true,
         traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
       );

  final Rect anchor;
  final Rect? panelBounds;
  final List<PopupMenuEntry<T>> items;
  final FadeMenuPlacement placement;
  final T? initialValue;
  final String label;
  final CapturedThemes themes;
  final bool reduceMotion;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration =>
      reduceMotion ? Duration.zero : const Duration(milliseconds: 140);

  @override
  Duration get reverseTransitionDuration =>
      reduceMotion ? Duration.zero : const Duration(milliseconds: 100);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => FadeTransition(opacity: animation, child: child);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final media = MediaQuery.of(context);
    return CustomSingleChildLayout(
      delegate: _FadeMenuLayout(
        anchor: anchor,
        panelBounds: panelBounds,
        placement: placement,
        direction: Directionality.of(context),
        insets: EdgeInsets.fromLTRB(
          math.max(media.padding.left, media.viewInsets.left),
          math.max(media.padding.top, media.viewInsets.top),
          math.max(media.padding.right, media.viewInsets.right),
          math.max(media.padding.bottom, media.viewInsets.bottom),
        ),
      ),
      child: themes.wrap(
        Builder(
          builder: (context) {
            final theme = Theme.of(context);
            final menu = PopupMenuTheme.of(context);
            return Semantics(
              role: SemanticsRole.menu,
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: label,
              child: IntrinsicWidth(
                stepWidth: 56,
                child: Material(
                  type: MaterialType.card,
                  color: menu.color,
                  elevation: menu.elevation ?? 0,
                  shadowColor: menu.shadowColor,
                  surfaceTintColor: menu.surfaceTintColor,
                  shape: menu.shape,
                  clipBehavior: Clip.antiAlias,
                  child: SingleChildScrollView(
                    primary: false,
                    padding:
                        menu.menuPadding ??
                        const EdgeInsets.symmetric(vertical: 8),
                    child: ListBody(
                      children: [
                        for (final item in items)
                          if (initialValue != null &&
                              item.represents(initialValue))
                            ColoredBox(color: theme.highlightColor, child: item)
                          else
                            item,
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _FadeMenuLayout extends SingleChildLayoutDelegate {
  const _FadeMenuLayout({
    required this.anchor,
    required this.panelBounds,
    required this.placement,
    required this.direction,
    required this.insets,
  });

  static const _margin = 8.0;
  static const _gap = 4.0;

  final Rect anchor;
  final Rect? panelBounds;
  final FadeMenuPlacement placement;
  final TextDirection direction;
  final EdgeInsets insets;

  Rect _screen(Size size) => Rect.fromLTRB(
    insets.left + _margin,
    insets.top + _margin,
    math.max(insets.left + _margin, size.width - insets.right - _margin),
    math.max(insets.top + _margin, size.height - insets.bottom - _margin),
  );

  Rect _horizontalBounds(Rect screen) {
    final panel = panelBounds?.deflate(_margin).intersect(screen);
    return panel != null && panel.width > 0 ? panel : screen;
  }

  double _above(Rect screen) => math.max(0, anchor.top - _gap - screen.top);
  double _below(Rect screen) =>
      math.max(0, screen.bottom - anchor.bottom - _gap);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final screen = _screen(constraints.biggest);
    final width = _horizontalBounds(screen).width;
    final space = math.max(_above(screen), _below(screen));
    return BoxConstraints(
      minWidth: math.min(112, width),
      maxWidth: math.min(280, width),
      maxHeight: space >= 48 ? math.min(screen.height, space) : screen.height,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final screen = _screen(size);
    final horizontal = _horizontalBounds(screen);
    final alignRight =
        (placement != FadeMenuPlacement.belowStart) ==
        (direction == TextDirection.ltr);
    final x = alignRight ? anchor.right - childSize.width : anchor.left;
    final fitsAbove = childSize.height <= _above(screen);
    final fitsBelow = childSize.height <= _below(screen);
    final above = placement == FadeMenuPlacement.aboveEnd
        ? fitsAbove || !fitsBelow
        : !fitsBelow && fitsAbove;
    final y = above
        ? anchor.top - _gap - childSize.height
        : anchor.bottom + _gap;
    return Offset(
      x.clamp(horizontal.left, horizontal.right - childSize.width),
      y.clamp(screen.top, screen.bottom - childSize.height),
    );
  }

  @override
  bool shouldRelayout(_FadeMenuLayout oldDelegate) =>
      anchor != oldDelegate.anchor ||
      panelBounds != oldDelegate.panelBounds ||
      placement != oldDelegate.placement ||
      direction != oldDelegate.direction ||
      insets != oldDelegate.insets;
}
