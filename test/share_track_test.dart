import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:tunli/widgets/share_track.dart';

import 'support/fixtures.dart';

void main() {
  testWidgets('sharing tries the audio file, then text if the file fails', (
    tester,
  ) async {
    const key = ValueKey('share source');
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SizedBox.square(key: key, dimension: 50)),
      ),
    );
    final context = tester.element(find.byKey(key));
    await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('tunli-share-');
      final file = await File(p.join(directory.path, 'audio.wav'))
          .writeAsBytes([1, 2, 3]);
      try {
        final track = testTrack(
          'share',
          title: 'Sunrise',
          artist: 'Atlas',
        ).copyWith(filePath: file.path);
        final requests = <ShareParams>[];
        await shareTrack(
          context,
          track,
          share: (params) async {
            requests.add(params);
            if (params.files != null) throw UnsupportedError('Test file share');
            return ShareResult.unavailable;
          },
        );
        expect(requests, hasLength(2));
        expect(requests.first.files!.single.path, file.path);
        expect(requests.last.files, isNull);
        expect(requests.last.text, 'Sunrise - Atlas');
        expect(requests.last.subject, 'Sunrise');
        expect(requests.first.sharePositionOrigin, isNotNull);
      } finally {
        await file.delete();
        await directory.delete();
      }
    });
  });

  testWidgets('missing audio shares the labels and reports share failures', (
    tester,
  ) async {
    const key = ValueKey('share source');
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SizedBox(key: key)),
      ),
    );
    final context = tester.element(find.byKey(key));
    final requests = <ShareParams>[];
    await tester.runAsync(
      () => shareTrack(
        context,
        testTrack('missing-audio', title: 'Sunrise', artist: 'Atlas'),
        share: (params) async {
          requests.add(params);
          throw UnsupportedError('Test share failure');
        },
      ),
    );
    await tester.pump();
    expect(requests, hasLength(1));
    expect(requests.single.files, isNull);
    expect(requests.single.text, 'Sunrise - Atlas');
    expect(find.text('This track could not be shared.'), findsOneWidget);
  });
}
