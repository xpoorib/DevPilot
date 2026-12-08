/// Time and duration formatting helpers used across the UI and logs.
library;

import 'package:intl/intl.dart';

/// Formats timestamps and durations consistently across the application.
class TimeFormats {
  TimeFormats._();

  static final DateFormat _timestamp = DateFormat('yyyy-MM-dd HH:mm:ss');
  static final DateFormat _shortDate = DateFormat('dd MMM yyyy');
  static final DateFormat _clock = DateFormat('HH:mm');
  static final DateFormat _fileStamp = DateFormat('yyyyMMdd-HHmmss');

  static String timestamp(DateTime value) => _timestamp.format(value.toLocal());
  static String shortDate(DateTime value) => _shortDate.format(value.toLocal());
  static String clock(DateTime value) => _clock.format(value.toLocal());
  static String fileStamp(DateTime value) => _fileStamp.format(value.toLocal());

  /// Compact relative time, e.g. `just now`, `4 min ago`, `2 h ago`.
  static String relative(DateTime value, {DateTime? now}) {
    final reference = now ?? DateTime.now();
    final delta = reference.difference(value);
    if (delta.isNegative) return 'in the future';
    if (delta.inSeconds < 45) return 'just now';
    if (delta.inMinutes < 60) return '${delta.inMinutes} min ago';
    if (delta.inHours < 24) return '${delta.inHours} h ago';
    if (delta.inDays < 7) return '${delta.inDays} d ago';
    if (delta.inDays < 30) return '${(delta.inDays / 7).floor()} wk ago';
    return shortDate(value);
  }

  /// Formats a duration as `mm:ss` or `h:mm:ss`.
  static String duration(Duration value) {
    final hours = value.inHours;
    final minutes = value.inMinutes.remainder(60);
    final seconds = value.inSeconds.remainder(60);
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:'
          '${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  /// Human friendly rate such as `12.4 MB/s`.
  static String rate(double bytesPerSecond) {
    if (bytesPerSecond <= 0 || !bytesPerSecond.isFinite) return '—';
    const units = ['B/s', 'KB/s', 'MB/s', 'GB/s'];
    var value = bytesPerSecond;
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    return '${value.toStringAsFixed(value >= 100 ? 0 : 1)} ${units[unit]}';
  }
}
