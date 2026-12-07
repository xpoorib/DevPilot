/// Per-operation console log files.
///
/// Every installation job writes a dedicated log under `<root>/logs/operations`,
/// so users can inspect exactly what a provider did even after the UI is closed.
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:devpilot/core/utilities/time_formats.dart';

/// A writable log file for one operation.
class OperationLog {
  OperationLog._(this.path, this._sink, this._file);

  final String path;
  final IOSink _sink;
  final File _file;
  final Stopwatch _clock = Stopwatch()..start();
  bool _closed = false;

  /// Creates (or appends to) a log file named after [operationName].
  static Future<OperationLog> create(
    String directory, {
    required String operationName,
    String? suffix,
  }) async {
    final dir = Directory(directory);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final safeName = operationName.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-');
    final stamp = TimeFormats.fileStamp(DateTime.now());
    final file = File(p.join(directory, '$safeName-$stamp${suffix ?? ''}.log'));
    final sink = file.openWrite(mode: FileMode.write);
    final log = OperationLog._(file.path, sink, file);
    log.line('DevPilot operation log — $operationName — ${TimeFormats.timestamp(DateTime.now())}');
    return log;
  }

  /// Writes one line prefixed with elapsed seconds.
  void line(String message) {
    if (_closed) return;
    final seconds = (_clock.elapsedMilliseconds / 1000).toStringAsFixed(1).padLeft(6);
    _sink.writeln('[$seconds s] $message');
  }

  void stdout(String message) => line('stdout  $message');
  void stderr(String message) => line('stderr  $message');
  void error(String message) => line('ERROR   $message');

  Future<String> readTail({int lines = 400}) async {
    await _sink.flush();
    if (!await _file.exists()) return '';
    final content = await _file.readAsLines();
    if (content.length <= lines) return content.join('\n');
    return content.sublist(content.length - lines).join('\n');
  }

  Future<int> sizeBytes() async {
    await _sink.flush();
    return _file.existsSync() ? _file.lengthSync() : 0;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _sink.writeln('[${(_clock.elapsedMilliseconds / 1000).toStringAsFixed(1).padLeft(6)} s] end of log');
    await _sink.flush();
    await _sink.close();
  }
}
