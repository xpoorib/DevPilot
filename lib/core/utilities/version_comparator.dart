/// Semantic version parsing and comparison.
///
/// DevPilot compares tool versions that are rarely perfectly semver:
/// `1.2.3`, `v1.2.3`, `21.7.0`, `3.11.9`, `17.0.11+8`, `1.0.0-beta.2`,
/// `0.13.0-x64`, `8.0.404-preview.3`. The parser is deliberately forgiving but
/// deterministic so version ordering is stable across the application.
library;

import 'package:devpilot/core/exceptions/devpilot_exception.dart';

/// A parsed version with an arbitrary number of numeric parts.
class Version implements Comparable<Version> {
  Version._({
    required this.raw,
    required this.numericParts,
    required this.preRelease,
    required this.buildMetadata,
  });

  /// The version string exactly as it was reported.
  final String raw;

  /// Numeric components, e.g. `[1, 24, 3]` for `1.24.3`.
  final List<int> numericParts;

  /// Dot separated pre-release identifiers, e.g. `['beta', '2']`.
  final List<String> preRelease;

  /// Build metadata after `+`, e.g. `8` for `17.0.11+8`.
  final String? buildMetadata;

  /// Parses [input] into a [Version].
  ///
  /// Throws [ValidationException] when no numeric component can be found.
  factory Version.parse(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) {
      throw const ValidationException('Empty version string.');
    }

    var working = trimmed;
    // Strip common prefixes and decorations.
    working = working.replaceFirst(RegExp(r'^[vV]\s*'), '');
    working = working.replaceAll(RegExp(r'^[^0-9]*'), '');
    if (working.isEmpty) {
      throw ValidationException('No numeric component in version "$input".');
    }

    // Split off build metadata.
    String? metadata;
    final plusIndex = working.indexOf('+');
    if (plusIndex >= 0) {
      metadata = working.substring(plusIndex + 1);
      working = working.substring(0, plusIndex);
    }

    // Split off pre-release.
    final List<String> preRelease = <String>[];
    final List<String> separators = ['-', '_', ' '];
    var cut = -1;
    for (final sep in separators) {
      final idx = working.indexOf(sep);
      if (idx >= 0 && (cut == -1 || idx < cut)) cut = idx;
    }
    if (cut >= 0) {
      final suffix = working.substring(cut + 1);
      working = working.substring(0, cut);
      for (final part in suffix.split(RegExp(r'[._\- ]'))) {
        if (part.trim().isNotEmpty) preRelease.add(part.trim().toLowerCase());
      }
      // Textual suffixes such as `21.7.0 LTS` or `8.0.404 preview`.
      working = working.replaceAll(RegExp(r'[^0-9.]'), '');
    }

    final parts = <int>[];
    for (final chunk in working.split(RegExp(r'[.]'))) {
      if (chunk.isEmpty) continue;
      final digits = RegExp(r'^\d+').firstMatch(chunk)?.group(0);
      if (digits == null) continue;
      final value = int.tryParse(digits);
      if (value != null) parts.add(value);
    }
    if (parts.isEmpty) {
      throw ValidationException('No numeric component in version "$input".');
    }

    // Any trailing textual marker not captured above is treated as pre-release
    // so that `21.7.0 LTS` sorts before `21.7.0`.
    final leftovers = RegExp(r'[A-Za-z][A-Za-z0-9.]*').allMatches(working);
    for (final match in leftovers) {
      final token = match.group(0)!.toLowerCase();
      if (!preRelease.contains(token)) preRelease.add(token);
    }

    return Version._(
      raw: trimmed,
      numericParts: List<int>.unmodifiable(parts),
      preRelease: List<String>.unmodifiable(preRelease),
      buildMetadata: metadata,
    );
  }

  /// Returns `true` when [input] looks like a version string.
  static bool tryParseOrNull(String? input) {
    if (input == null) return false;
    try {
      Version.parse(input);
      return true;
    } on DevPilotException {
      return false;
    }
  }

  /// Normalises to `major.minor.patch`-style display, preserving extra parts.
  String get normalized {
    final numeric = numericParts.join('.');
    if (preRelease.isEmpty) return numeric;
    return '$numeric-${preRelease.join('.')}';
  }

  /// `major.minor.patch`, padding missing components with zero.
  String get short {
    final padded = <int>[...numericParts.take(3)];
    while (padded.length < 3) {
      padded.add(0);
    }
    return padded.join('.');
  }

  int get major => numericParts.first;
  int get minor => numericParts.length > 1 ? numericParts[1] : 0;
  int get patch => numericParts.length > 2 ? numericParts[2] : 0;

  bool get isPreRelease => preRelease.isNotEmpty;

  @override
  int compareTo(Version other) {
    final length = numericParts.length > other.numericParts.length
        ? numericParts.length
        : other.numericParts.length;
    for (var i = 0; i < length; i++) {
      final a = i < numericParts.length ? numericParts[i] : 0;
      final b = i < other.numericParts.length ? other.numericParts[i] : 0;
      if (a != b) return a.compareTo(b);
    }
    // A release sorts after its pre-releases (`1.0.0` > `1.0.0-beta`).
    if (preRelease.isEmpty && other.preRelease.isNotEmpty) return 1;
    if (preRelease.isNotEmpty && other.preRelease.isEmpty) return -1;
    final preLength = preRelease.length > other.preRelease.length
        ? preRelease.length
        : other.preRelease.length;
    for (var i = 0; i < preLength; i++) {
      if (i >= preRelease.length) return -1;
      if (i >= other.preRelease.length) return 1;
      final a = preRelease[i];
      final b = other.preRelease[i];
      final aNum = int.tryParse(a);
      final bNum = int.tryParse(b);
      if (aNum != null && bNum != null && aNum != bNum) {
        return aNum.compareTo(bNum);
      }
      if (aNum != null && bNum == null) return -1;
      if (aNum == null && bNum != null) return 1;
      final cmp = a.compareTo(b);
      if (cmp != 0) return cmp;
    }
    return 0;
  }

  bool isNewerThan(Version other) => compareTo(other) > 0;
  bool isOlderThan(Version other) => compareTo(other) < 0;

  @override
  bool operator ==(Object other) =>
      other is Version && compareTo(other) == 0;

  /// Numeric parts with trailing zeros removed so that `2.0` and `2.0.0`
  /// (which compare equal) also hash equally.
  List<int> get _hashParts {
    final parts = <int>[...numericParts];
    while (parts.length > 1 && parts.last == 0) {
      parts.removeLast();
    }
    return parts;
  }

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(_hashParts), Object.hashAll(preRelease));

  @override
  String toString() => raw;
}

/// Compares two version strings. Returns a negative number, zero or a positive
/// number following the usual `Comparable` contract.
///
/// Unparseable strings sort before parseable ones, in lexicographic order, so
/// sorting a list never throws.
int compareVersionStrings(String a, String b) {
  final left = _tryParse(a);
  final right = _tryParse(b);
  if (left != null && right != null) return left.compareTo(right);
  // Unparseable values sort before parseable ones. When both are unparseable
  // they are ordered by their lowercased text, which keeps the comparator
  // antisymmetric and transitive (Dart's sort requires a total order).
  if (left == null && right != null) return -1;
  if (left != null && right == null) return 1;
  return a.toLowerCase().compareTo(b.toLowerCase());
}

Version? _tryParse(String input) {
  try {
    return Version.parse(input);
  } on ValidationException {
    return null;
  }
}

/// Sorts version strings ascending without mutating the input.
List<String> sortVersions(Iterable<String> versions, {bool descending = false}) {
  final sorted = versions.toList()..sort(compareVersionStrings);
  return descending ? sorted.reversed.toList() : sorted;
}

/// Returns the newest parseable version from [versions], or `null`.
String? latestVersion(Iterable<String> versions) {
  final sorted = sortVersions(versions);
  return sorted.isEmpty ? null : sorted.last;
}
