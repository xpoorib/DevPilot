import 'package:devpilot/core/utilities/time_formats.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TimeFormats.relative', () {
    final now = DateTime(2026, 6, 15, 12, 0, 0);

    test('describes very recent timestamps', () {
      expect(TimeFormats.relative(now.subtract(const Duration(seconds: 5)), now: now), 'just now');
      expect(TimeFormats.relative(now, now: now), 'just now');
    });

    test('describes minutes, hours, days and weeks', () {
      expect(TimeFormats.relative(now.subtract(const Duration(minutes: 4)), now: now), '4 min ago');
      expect(TimeFormats.relative(now.subtract(const Duration(hours: 2)), now: now), '2 h ago');
      expect(TimeFormats.relative(now.subtract(const Duration(days: 3)), now: now), '3 d ago');
      expect(TimeFormats.relative(now.subtract(const Duration(days: 14)), now: now), '2 wk ago');
    });

    test('falls back to a date for anything older than a month', () {
      final old = now.subtract(const Duration(days: 60));
      final formatted = TimeFormats.relative(old, now: now);
      expect(formatted, contains('2026'));
      expect(formatted.contains('ago'), isFalse);
    });

    test('handles future timestamps without negative durations', () {
      expect(
        TimeFormats.relative(now.add(const Duration(minutes: 10)), now: now),
        'in the future',
      );
    });
  });

  group('TimeFormats.duration', () {
    test('formats mm:ss and h:mm:ss', () {
      expect(TimeFormats.duration(const Duration(seconds: 42)), '00:42');
      expect(TimeFormats.duration(const Duration(minutes: 3, seconds: 7)), '03:07');
      expect(TimeFormats.duration(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
    });

    test('handles zero', () {
      expect(TimeFormats.duration(Duration.zero), '00:00');
    });
  });

  group('TimeFormats.rate', () {
    test('scales units', () {
      // Rates at or above 100 drop the decimal; below that one decimal is kept.
      expect(TimeFormats.rate(512), '512 B/s');
      expect(TimeFormats.rate(2048), '2.0 KB/s');
      expect(TimeFormats.rate(12.4 * 1024 * 1024), '12.4 MB/s');
      expect(TimeFormats.rate(99.5), '99.5 B/s');
    });

    test('returns a placeholder for a non-positive or infinite rate', () {
      expect(TimeFormats.rate(0), '—');
      expect(TimeFormats.rate(-1), '—');
      expect(TimeFormats.rate(double.infinity), '—');
    });
  });

  group('TimeFormats timestamps', () {
    test('produce parseable, sortable strings', () {
      final value = DateTime(2026, 1, 2, 3, 4, 5);
      expect(TimeFormats.timestamp(value), '2026-01-02 03:04:05');
      expect(TimeFormats.fileStamp(value), '20260102-030405');
      expect(TimeFormats.clock(value), '03:04');
      expect(TimeFormats.shortDate(value), '02 Jan 2026');
    });
  });
}
