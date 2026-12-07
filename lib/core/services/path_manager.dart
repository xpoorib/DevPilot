/// Safe PATH mutation with mandatory backups.
///
/// Every change:
///   1. captures the previous PATH value (encrypted in `environment_backups`);
///   2. applies the smallest possible edit (append/prepend/remove one entry);
///   3. refuses to produce an empty PATH;
///   4. supports restore from the backup repository.
library;

import 'dart:convert';
import 'dart:io';

import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/models/environment_backup.dart';
import 'package:devpilot/core/security/secret_vault.dart';
import 'package:devpilot/core/services/system_environment_service.dart';
import 'package:devpilot/core/database/settings_repository.dart';
import 'package:devpilot/core/utilities/path_utils.dart';

/// Applies and reverts PATH edits for a scope.
class PathManager {
  PathManager({
    required this.environment,
    required this.backups,
    required this.vault,
  });

  final SystemEnvironmentService environment;
  final EnvironmentBackupRepository backups;
  final SecretVault vault;

  /// Adds [directory] to the PATH of [scope] when it is not already present.
  ///
  /// Returns the backup id of the change, or `null` when nothing changed.
  Future<int?> addDirectory(
    EnvironmentScope scope,
    String directory, {
    bool prepend = false,
    String reason = 'Add directory to PATH',
  }) async {
    final normalizedDirectory = PathValidator.cleanPathEntry(directory);
    if (normalizedDirectory.isEmpty) {
      throw const ValidationException('The directory must not be empty.');
    }
    final current = await environment.read(scope, 'PATH') ?? '';
    final analysis = analysePathValue(current, scope);
    final key = PathAnalysis.normalizeEntry(normalizedDirectory);
    final alreadyPresent = analysis.entries.any((e) => e.normalized == key);
    if (alreadyPresent) return null;

    final separator = PlatformScopeHelper.separatorFor(scope);
    final updated = prepend
        ? '$normalizedDirectory$separator$current'
        : _appendEntry(current, scope, normalizedDirectory);
    return _commit(scope, updated, current, reason, <String, String?>{
      'PATH': current.isEmpty ? null : current,
    });
  }

  /// Removes [entries] from the PATH of [scope].
  Future<int?> removeEntries(
    EnvironmentScope scope,
    List<String> entries, {
    String reason = 'Remove PATH entries',
  }) async {
    final current = await environment.read(scope, 'PATH') ?? '';
    final removeKeys = entries
        .map(PathValidator.cleanPathEntry)
        .where((e) => e.isNotEmpty)
        .map(PathAnalysis.normalizeEntry)
        .toSet();
    if (removeKeys.isEmpty) return null;
    final separator = PlatformScopeHelper.separatorFor(scope);
    final kept = <String>[];
    for (final entry in current.split(separator)) {
      final cleaned = PathValidator.cleanPathEntry(entry);
      if (cleaned.isEmpty) continue;
      if (!removeKeys.contains(PathAnalysis.normalizeEntry(cleaned))) {
        kept.add(cleaned);
      }
    }
    if (kept.isEmpty) {
      throw const ValidationException(
        'Refusing to remove every PATH entry — that would leave the system unusable.',
      );
    }
    final updated = kept.join(';');
    if (updated == current) return null;
    return _commit(scope, updated, current, reason, <String, String?>{
      'PATH': current.isEmpty ? null : current,
    });
  }

  /// Removes duplicate entries, keeping the first occurrence.
  Future<int?> deduplicate(EnvironmentScope scope) async {
    final current = await environment.read(scope, 'PATH') ?? '';
    final analysis = analysePathValue(current, scope);
    final cleaned = analysis.cleanedValue;
    if (cleaned == current) return null;
    return _commit(scope, cleaned, current, 'Remove duplicate PATH entries', <String, String?>{
      'PATH': current.isEmpty ? null : current,
    });
  }

  /// Removes entries whose directories no longer exist.
  Future<int?> pruneMissing(
    EnvironmentScope scope, {
    required List<String> missingEntries,
  }) async =>
      removeEntries(
        scope,
        missingEntries,
        reason: 'Remove missing PATH entries',
      );

  Future<int> _commit(
    EnvironmentScope scope,
    String updatedValue,
    String previousValue,
    String reason,
    Map<String, String?> captured,
  ) async {
    if (!environment.supportsMutation) {
      throw const UnsupportedPlatformException('change the system PATH');
    }
    // Capture a backup *before* the platform write. The payload is encrypted at
    // rest and only contains the variables touched by this change.
    final encrypted = await vault.seal(jsonEncode(captured));
    final backupId = backups.insert(
      scope: scope,
      reason: reason,
      encryptedPayload: encrypted,
    );

    try {
      await environment.write(
        scope,
        <String, String?>{'PATH': updatedValue},
        previousValues: captured,
        reason: reason,
      );
    } on Object catch (error) {
      backups.markRestored(backupId);
      throw DevPilotException(
        'The PATH update failed; the previous value is preserved in backup #$backupId.',
        code: 'devpilot.path.update_failed',
        details: '$error',
      );
    }
    return backupId;
  }

  /// Restores the PATH recorded in [backupId].
  Future<void> restore(int backupId) async {
    final metadata = backups.recent(limit: 200).where((b) => b.id == backupId);
    if (metadata.isEmpty) {
      throw InstallationNotFoundException('backup:$backupId');
    }
    final backup = metadata.first;
    final payload = backups.encryptedPayload(backupId);
    if (payload == null) {
      throw InstallationNotFoundException('backup payload:$backupId');
    }
    final decoded = jsonDecode(await vault.open(payload));
    if (decoded is! Map<String, dynamic>) {
      throw const DatabaseException('The backup payload is not a variable map.');
    }
    if (PlatformScopeHelper.isSystem(backup.scope)) {
      throw const PermissionDeniedException(
        'Restoring system-scope variables requires an elevated DevPilot session. '
        'Open DevPilot as administrator and try again.',
      );
    }
    final variables = <String, String?>{
      for (final entry in decoded.entries) entry.key: entry.value as String?,
    };
    if (!variables.containsKey('PATH')) {
      throw const DatabaseException('The backup does not contain a PATH value.');
    }
    // A null value is meaningful: it records that PATH did not exist before the
    // change. Restoring that state means deleting the variable, not writing ''.
    final pathValue = variables['PATH'];
    await environment.write(
      backup.scope,
      <String, String?>{'PATH': pathValue},
      previousValues: variables,
      reason: 'Restore backup #$backupId',
    );
    backups.markRestored(backupId);
  }

  String _appendEntry(String current, EnvironmentScope scope, String entry) {
    if (current.trim().isEmpty) return entry;
    final separator = PlatformScopeHelper.separatorFor(scope);
    final trimmed = current.endsWith(separator) ? current.substring(0, current.length - 1) : current;
    return '$trimmed$separator$entry';
  }
}

/// Small helpers shared by the environment features.
class PlatformScopeHelper {
  PlatformScopeHelper._();

  static bool isSystem(EnvironmentScope scope) => scope == EnvironmentScope.system;

  /// PATH list separator for [scope].
  ///
  /// Windows always uses `;`. POSIX uses `:`, and it applies to both scopes:
  /// the system/user split is a Windows concept, while on Linux and macOS the
  /// backend is read-only and PATH values are still colon-delimited.
  static String separatorFor(EnvironmentScope scope) {
    if (Platform.isWindows || scope == EnvironmentScope.system) return ';';
    return ':';
  }
}
