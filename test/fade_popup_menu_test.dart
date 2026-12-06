import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunli/core/theme.dart';
import 'package:tunli/widgets/fade_popup_menu.dart';

const _anchor = Key('menu-trigger');
const _item = Key('menu-item');

Widget _app({
  required Alignment alignment,
  FadeMenuPlacement placement = FadeMenuPlacement.belowEnd,
  bool reduceMotion = false,
  ValueChanged<int>? onSelected,
}) => MaterialApp(
  theme: buildLightTheme(),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
    child: child!,
  ),
  home: Scaffold(
    body: Align(
      alignment: alignment,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Align(
          alignment: Alignment.topRight,
          child: Builder(
            builder: (anchor) => IconButton(
              key: _anchor,
              tooltip: 'Options',
              icon: const Icon(Icons.more_horiz),
              onPressed: () async {
                final selected = await showFadePopupMenu<int>(
                  anchor: anchor,
                  placement: placement,
                  items: const [
                    CheckedPopupMenuItem(
                      key: _item,
                      value: 1,
                      checked: true,
                      child: Text('Name'),
                    ),
                  ],
                );
                if (selected != null) onSelected?.call(selected);
              },
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'popup fades at a fixed size and dismisses outside or on Escape',
    (tester) async {
      await tester.pumpWidget(_app(alignment: Alignment.topRight));
      final trigger = find.byKey(_anchor);
      final item = find.byKey(_item);
      await tester.tap(trigger);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 45));
      final opening = tester.getRect(item);
      final fade = find.ancestor(
        of: item,
        matching: find.byType(FadeTransition),
      );
      expect(
        tester
            .widgetList<FadeTransition>(fade)
            .any(
              (widget) => widget.opacity.value > 0 && widget.opacity.value < 1,
            ),
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(item), opening);
      expect(opening.top, greaterThan(tester.getRect(trigger).bottom));
      expect(opening.right, lessThanOrEqualTo(tester.getRect(trigger).right));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(item, findsNothing);
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(24, 320));
      await tester.pumpAndSettle();
      expect(item, findsNothing);
    },
  );

  testWidgets(
    'popup prefers above and flips above if space below is too small',
    (tester) async {
      final trigger = find.byKey(_anchor);
      final item = find.byKey(_item);
      for (final (placement, alignment) in [
        (FadeMenuPlacement.aboveEnd, Alignment.centerRight),
        (FadeMenuPlacement.belowEnd, Alignment.bottomRight),
      ]) {
        int? selected;
        await tester.pumpWidget(
          _app(
            alignment: alignment,
            placement: placement,
            reduceMotion: true,
            onSelected: (value) => selected = value,
          ),
        );
        await tester.tap(trigger);
        await tester.pump();
        expect(
          tester.getRect(item).bottom,
          lessThan(tester.getRect(trigger).top),
        );
        final route = ModalRoute.of(tester.element(item))!;
        expect(route.transitionDuration, Duration.zero);
        expect(route.animation!.value, 1);
        await tester.tap(item);
        await tester.pumpAndSettle();
        expect(selected, 1);
        expect(item, findsNothing);
      }
    },
  );
}
