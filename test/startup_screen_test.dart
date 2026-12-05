import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunli/screens/startup_screen.dart';

void main() {
  testWidgets('startup centers the logo and app name on white in dark mode', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 580);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    final app = Completer<Widget>();
    var initializations = 0;
    await tester.pumpWidget(
      StartupScreen(
        initialize: () {
          initializations++;
          return app.future;
        },
      ),
    );
    await tester.pump();

    final logo = find.byType(Image);
    final name = find.text('Tunli');
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      Colors.white,
    );
    expect(tester.widget<Text>(name).style?.color, Colors.black);
    expect(tester.getSize(logo), const Size(112, 112));
    expect(tester.getCenter(logo).dx, 160);
    expect(tester.getCenter(name).dx, 160);
    expect(tester.getTopLeft(name).dy - tester.getBottomLeft(logo).dy, 16);
    expect(
      (tester.getTopLeft(logo).dy + tester.getBottomLeft(name).dy) / 2,
      290,
    );
    expect(initializations, 1);

    app.complete(const SizedBox(key: ValueKey('main-app')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('main-app')), findsOneWidget);
    expect(name, findsNothing);
    expect(initializations, 1);
  });

  testWidgets('startup displays a message when initialization fails', (
    tester,
  ) async {
    final app = Completer<Widget>();
    await tester.pumpWidget(StartupScreen(initialize: () => app.future));
    await tester.pump();
    app.completeError(StateError('test startup failure'));
    await tester.pumpAndSettle();

    expect(find.text('Tunli'), findsOneWidget);
    expect(
      find.text('Tunli couldn’t start. Close and reopen the app.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
