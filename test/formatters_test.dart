import 'package:flutter_test/flutter_test.dart';
import 'package:tunli/core/formatters.dart';

void main() {
  test('formats elapsed time and totals', () {
    expect(clockTime(Duration.zero), '0:00');
    expect(clockTime(const Duration(minutes: 59, seconds: 59)), '59:59');
    expect(
      clockTime(const Duration(hours: 1, minutes: 2, seconds: 3)),
      '1:02:03',
    );
    expect(listeningTime(const Duration(hours: 1, minutes: 24)), '1 hr 24 min');
  });

  test('formats file sizes and pluralization', () {
    expect(fileSizeLabel(0), '0 B');
    expect(fileSizeLabel(1536), '1.5 KB');
    expect(fileSizeLabel(2 * 1024 * 1024), '2.0 MB');
    expect(countLabel(1, 'track'), '1 track');
    expect(countLabel(0, 'track'), '0 tracks');
  });
}
