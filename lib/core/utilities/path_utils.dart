/// Path handling and validation helpers.
///
/// All filesystem mutations in DevPilot pass through these helpers so that a
/// single policy governs what counts as a safe path. The policy is deliberately
/// conservative: destructive operations are restricted to DevPilot-managed
/// roots, and paths with traversal segments are rejected outright.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:devpilot/core/exceptions/devpilot_exception.dart';

/// Pure path utilities that do not touch the filesystem.
class PathValidator {
  PathValidator._();

  /// Segments that must never appear in a candidate path.
  static final List<RegExp> _dangerousSegments = <RegExp>[
    RegExp(r'^\.\.$'),
    RegExp(r'^\.$'),
    RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'),
  ];

  /// Windows-reserved device names that cannot be used as file names.
  static final RegExp _reservedWindowsNames = RegExp(
    r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\..*)?$',
    caseSensitive: false,
  );

  /// Validates a generic path supplied by a manifest or the user.
  ///
  /// Throws [PathValidationException] when the path is relative with traversal,
  /// contains control characters, or is otherwise ambiguous.
  static String validate(String raw, {String field = 'path'}) {
    final value = raw.trim();
    if (value.isEmpty) {
      throw PathValidationException('The $field must not be empty.');
    }
    final normalized = p.normalize(p.absolute(value));
    final segments = p.split(normalized);
    for (final segment in segments) {
      for (final rule in _dangerousSegments) {
        if (rule.hasMatch(segment)) {
          throw PathValidationException(
            'The $field contains a forbidden segment.',
            details: 'segment="$segment"',
          );
        }
      }
    }
    return normalized;
  }

  /// Validates a directory name that must be a single safe component.
  static String validateDirectoryName(String raw, {String field = 'name'}) {
    final value = raw.trim();
    if (value.isEmpty) {
      throw PathValidationException('The $field must not be empty.');
    }
    if (value.length > 120) {
      throw PathValidationException('The $field is too long (max 120 characters).');
    }
    if (value == '.' || value == '..') {
      throw PathValidationException('The $field must not be a relative marker.');
    }
    if (p.split(value).length != 1) {
      throw PathValidationException('The $field must be a single directory name.');
    }
    if (RegExp(r'[<>:"/\\|?*\x00-\x1F]').hasMatch(value)) {
      throw PathValidationException('The $field contains invalid characters.');
    }
    if (_reservedWindowsNames.hasMatch(value)) {
      throw PathValidationException('The $field is a reserved Windows device name.');
    }
    return value;
  }

  /// Ensures [candidate] resolves inside [root] (both may be absolute).
  static bool isInside(String candidate, String root) {
    final normalizedCandidate = p.normalize(p.absolute(candidate)).toLowerCase();
    final normalizedRoot = p.normalize(p.absolute(root)).toLowerCase();
    if (normalizedCandidate == normalizedRoot) return true;
    return p.isWithin(normalizedRoot, normalizedCandidate);
  }

  /// Like [isInside] but throws when the path escapes its root.
  static void assertInside(String candidate, String root, {String? operation}) {
    if (!isInside(candidate, root)) {
      throw PathValidationException(
        operation == null
            ? 'The path is outside the permitted root directory.'
            : 'Refusing to $operation a path outside the DevPilot root.',
        details: 'root="$root"',
      );
    }
  }

  /// Returns `true` when [value] is a safe release version string
  /// (starts with a digit, contains no path separators or traversal).
  static bool looksLikeVersion(String value) {
    if (!RegExp(r'^[0-9]').hasMatch(value)) return false;
    if (value.contains('/') || value.contains(r'\') || value.contains('..')) return false;
    return RegExp(r'^[0-9][0-9A-Za-z.+_-]{0,31}$').hasMatch(value);
  }

  /// Returns `true` when [value] looks like a plausible executable path.
  static bool looksLikeExecutable(String value) {
    final extension = p.extension(value).toLowerCase();
    const allowed = {'.exe', '.bat', '.cmd', '.com', '.ps1', '.dll', '.jar'};
    return allowed.contains(extension);
  }

  /// Removes redundant quotes and whitespace commonly found in PATH values.
  static String cleanPathEntry(String entry) {
    var value = entry.trim();
    if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
      value = value.substring(1, value.length - 1);
    }
    return value.trim();
  }
}

/// Filesystem helpers with defensive error handling.
class FileSystemService {
  const FileSystemService();

  bool exists(String path) => File(path).existsSync();

  bool directoryExists(String path) => Directory(path).existsSync();

  /// Creates [path] (recursively) and returns the normalised path.
  Future<String> ensureDirectory(String path) async {
    final directory = Directory(path);
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory.path;
  }

  /// Best-effort recursive delete restricted to [root].
  ///
  /// Returns `true` when the directory no longer exists afterwards.
  Future<bool> deleteManagedDirectory(
    String path, {
    required String root,
  }) async {
    PathValidator.assertInside(path, root, operation: 'delete');
    final normalized = p.normalize(p.absolute(path)).toLowerCase();
    if (normalized == p.normalize(p.absolute(root)).toLowerCase()) {
      throw const PathValidationException(
        'Refusing to delete the DevPilot root directory itself.',
      );
    }
    final directory = Directory(path);
    if (!await directory.exists()) return true;
    try {
      await directory.delete(recursive: true);
      return !await directory.exists();
    } on FileSystemException {
      return false;
    }
  }

  /// Lists immediate child directory names, sorted.
  List<String> listDirectories(String path) {
    final directory = Directory(path);
    if (!directory.existsSync()) return const <String>[];
    try {
      return directory
          .listSync(followLinks: false)
          .whereType<Directory>()
          .map((d) => p.basename(d.path))
          .toList()
        ..sort();
    } on FileSystemException {
      return const <String>[];
    }
  }

  /// Total size of a directory tree in bytes (best effort).
  int directorySizeBytes(String path) {
    final directory = Directory(path);
    if (!directory.existsSync()) return 0;
    var total = 0;
    try {
      for (final entity in directory.listSync(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            total += entity.lengthSync();
          } on FileSystemException {
            // Ignore unreadable entries.
          }
        }
      }
    } on FileSystemException {
      return total;
    }
    return total;
  }

  /// First existing file among [candidates].
  String? firstExisting(Iterable<String> candidates) {
    for (final candidate in candidates) {
      if (candidate.trim().isEmpty) continue;
      if (File(candidate).existsSync()) return candidate;
    }
    return null;
  }

  /// Formats a byte count for compact display.
  static String formatBytes(int bytes) {
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var value = bytes.toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    final decimals = value >= 100 || unit == 0 ? 0 : 1;
    return '${value.toStringAsFixed(decimals)} ${units[unit]}';
  }
}

/// Helpers for locating well-known Windows locations without plugins.
class WindowsLocations {
  WindowsLocations._();

  /// `%LOCALAPPDATA%` or `null` when not set.
  static String? get localAppData => Platform.environment['LOCALAPPDATA'];

  /// `%APPDATA%` or `null` when not set.
  static String? get roamingAppData => Platform.environment['APPDATA'];

  /// `%PROGRAMFILES%` or `null` when not set.
  static String? get programFiles => Platform.environment['PROGRAMFILES'];

  /// `%PROGRAMFILES(X86)%` or `null` when not set.
  static String? get programFilesX86 => Platform.environment['PROGRAMFILES(X86)'];

  /// `%PROGRAMDATA%` or `null` when not set.
  static String? get programData => Platform.environment['PROGRAMDATA'];

  /// Per-user DevPilot root, e.g. `C:\Users\dev\AppData\Local\DevPilot`.
  static String devPilotRoot() {
    final base = localAppData ??
        (Platform.isWindows ? r'C:\ProgramData' : Platform.environment['HOME'] ?? '.');
    return p.join(base, 'DevPilot');
  }

  /// Standard user `PATH`-adjacent locations that commonly host tool shims.
  static List<String> commonUserBinDirectories() {
    final dirs = <String>[];
    final local = localAppData;
    if (local != null) {
      dirs.addAll(<String>[
        p.join(local, r'Microsoft\WindowsApps'),
        p.join(local, r'Programs\Python'),
        p.join(local, 'pnpm'),
        p.join(local, 'Yarn', 'bin'),
        p.join(local, 'Microsoft', 'dotnet'),
        p.join(local, r'Programs\Microsoft VS Code\bin'),
      ]);
    }
    final roaming = roamingAppData;
    if (roaming != null) {
      dirs.addAll(<String>[
        p.join(roaming, 'npm'),
        p.join(roaming, 'Composer', 'vendor', 'bin'),
        p.join(roaming, r'Python\Scripts'),
      ]);
    }
    final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (home != null) {
      dirs.addAll(<String>[
        p.join(home, '.cargo', 'bin'),
        p.join(home, 'scoop', 'shims'),
        p.join(home, 'go', 'bin'),
        p.join(home, '.local', 'bin'),
        p.join(home, '.pub-cache', 'bin'),
      ]);
    }
    return dirs;
  }
}
