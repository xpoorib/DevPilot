/// Application logging with redaction and database persistence.
///
/// Logs are written to a rotating file under `<root>/logs` and mirrored into the
/// `activity_logs` table. A redaction pass removes environment values whose
/// names look secret-bearing so tokens never reach disk.
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:devpilot/core/database/history_repository.dart';
import 'package:devpilot/core/models/activity_log.dart';
import 'package:devpilot/core/utilities/time_formats.dart';

/// Persistent, redacting logger.
class LogService {
  LogService({
    required this.logDirectory,
    ActivityLogRepository? repository,
    this.minimumLevel = LogLevel.debug,
    this.maxFileBytes = 5 * 1024 * 1024,
    this.maxFiles = 5,
    this.echoToConsole = false,
  }) : _repository = repository;

  final String logDirectory;
  final ActivityLogRepository? _repository;
  final LogLevel minimumLevel;
  final int maxFileBytes;
  final int maxFiles;

  /// When true, entries are also printed (used by CLI smoke tooling only).
  final bool echoToConsole;

  IOSink? _sink;
  File? _activeFile;
  final StreamController<ActivityLogEntry> _broadcast =
      StreamController<ActivityLogEntry>.broadcast();

  /// A broadcast stream of log entries for the live activity view.
  Stream<ActivityLogEntry> get stream => _broadcast.stream;

  static final RegExp _secretPattern = RegExp(
    r'(?<name>[A-Za-z0-9_]*(?:TOKEN|SECRET|PASSWORD|PASSWD|API_?KEY|AUTH|CREDENTIAL)[A-Za-z0-9_]*)\s*=\s*(?<value>[^\s;]+)',
    caseSensitive: false,
  );

  /// Removes `NAME=value` pairs that look like secrets.
  static String redact(String message) => message.replaceAllMapped(
        _secretPattern,
        (match) => '${match.group(1)}=<redacted>',
      );

  Future<void> init() async {
    final directory = Directory(logDirectory);
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    await _rotateIfNeeded();
    _activeFile = File(p.join(logDirectory, 'devpilot.log'));
    _sink = _activeFile!.openWrite(mode: FileMode.append);
  }

  Future<void> _rotateIfNeeded() async {
    final current = File(p.join(logDirectory, 'devpilot.log'));
    if (!await current.exists()) return;
    final size = await current.length();
    if (size < maxFileBytes) return;
    for (var index = maxFiles - 1; index >= 1; index--) {
      final source = File(p.join(logDirectory, 'devpilot.$index.log'));
      if (await source.exists()) {
        final target = File(p.join(logDirectory, 'devpilot.${index + 1}.log'));
        await source.rename(target.path);
      }
    }
    await current.rename(p.join(logDirectory, 'devpilot.1.log'));
  }

  void debug(String message, {LogCategory category = LogCategory.application, String? details}) =>
      _write(LogLevel.debug, category, message, details: details);

  void info(String message, {LogCategory category = LogCategory.application, String? details, String? toolId}) =>
      _write(LogLevel.info, category, message, details: details, toolId: toolId);

  void warning(String message, {LogCategory category = LogCategory.application, String? details, String? toolId}) =>
      _write(LogLevel.warning, category, message, details: details, toolId: toolId);

  void error(
    String message, {
    LogCategory category = LogCategory.application,
    String? details,
    String? toolId,
    Object? error,
  }) =>
      _write(
        LogLevel.error,
        category,
        message,
        details: error == null ? details : '${details ?? ''}${details == null ? '' : ' | '}$error',
        toolId: toolId,
      );

  void _write(
    LogLevel level,
    LogCategory category,
    String message, {
    String? details,
    String? toolId,
  }) {
    if (level.index < minimumLevel.index) return;
    final safeMessage = redact(message);
    final safeDetails = details == null ? null : redact(details);
    final entry = ActivityLogEntry(
      occurredAt: DateTime.now(),
      level: level,
      category: category,
      message: safeMessage,
      details: safeDetails,
      relatedToolId: toolId,
    );

    final line = StringBuffer()
      ..write(TimeFormats.timestamp(entry.occurredAt))
      ..write(' [')
      ..write(level.id.toUpperCase())
      ..write('] ')
      ..write(category.id)
      ..write(' — ')
      ..write(safeMessage);
    if (safeDetails != null && safeDetails.isNotEmpty) {
      line.write(' :: $safeDetails');
    }
    final rendered = line.toString();
    try {
      _sink?.writeln(rendered);
    } on FileSystemException {
      // Logging must never crash the application.
    }
    if (echoToConsole) {
      // ignore: avoid_print
      print(rendered);
    }

    try {
      _repository?.add(entry);
    } on Object {
      // A failing repository (e.g. before migrations finish) is non-fatal.
    }
    if (!_broadcast.isClosed) {
      _broadcast.add(entry);
    }
  }

  /// Reads the newest log file tail for the diagnostics screen.
  Future<List<String>> tail({int lines = 200}) async {
    if (_activeFile == null) return const <String>[];
    await _sink?.flush();
    if (!await _activeFile!.exists()) return const <String>[];
    final content = await _activeFile!.readAsLines();
    if (content.length <= lines) return content;
    return content.sublist(content.length - lines);
  }

  Future<void> dispose() async {
    await _sink?.flush();
    await _sink?.close();
    await _broadcast.close();
  }
}
