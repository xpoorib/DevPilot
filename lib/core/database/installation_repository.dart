/// Persistence for tool installations and installation history.

import 'dart:convert';

import 'package:devpilot/core/database/database_connection.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/models/tool_manifest.dart';

/// CRUD operations for installations.
class InstallationRepository {
  InstallationRepository(this._db);

  final DevPilotDatabase _db;

  /// Inserts or updates an installation, returning the stored record.
  ///
  /// Detection writes the same (tool, version, paths) row repeatedly; upserting
  /// keeps `detected_at` fresh without duplicating rows.
  ToolInstallation upsert(ToolInstallation installation) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      '''
      INSERT INTO installations (
        tool_id, version, install_path, executable_path, source, is_active,
        managed_by_devpilot, provider_id, verified_at, detected_at, architecture, extra_json
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT (tool_id, version, install_path, executable_path) DO UPDATE SET
        source = excluded.source,
        managed_by_devpilot = excluded.managed_by_devpilot,
        provider_id = excluded.provider_id,
        verified_at = COALESCE(excluded.verified_at, installations.verified_at),
        detected_at = excluded.detected_at,
        architecture = COALESCE(excluded.architecture, installations.architecture),
        extra_json = COALESCE(excluded.extra_json, installations.extra_json)
      ''',
      <Object?>[
        installation.toolId,
        installation.version,
        installation.installPath,
        installation.executablePath,
        installation.source.id,
        installation.isActive ? 1 : 0,
        installation.managedByDevPilot ? 1 : 0,
        installation.providerId,
        installation.verifiedAt?.toUtc().toIso8601String(),
        installation.detectedAt.toUtc().toIso8601String(),
        installation.architecture,
        installation.extra == null ? null : jsonEncode(installation.extra),
      ],
    );
    final row = _db.selectOne(
      'SELECT * FROM installations WHERE tool_id = ? AND version = ? '
      'AND install_path IS ? AND executable_path IS ?',
      <Object?>[
        installation.toolId,
        installation.version,
        installation.installPath,
        installation.executablePath,
      ],
    );
    if (row == null) {
      // Fallback for engines whose `IS ?` comparison semantics differ.
      final all = byTool(installation.toolId);
      if (all.isNotEmpty) return all.first;
      throw StateError('Failed to persist installation ${installation.toolId} $now');
    }
    return _fromRow(row);
  }

  /// All installations for a tool.
  List<ToolInstallation> byTool(String toolId) {
    final rows = _db.select(
      'SELECT * FROM installations WHERE tool_id = ? ORDER BY detected_at DESC',
      <Object?>[toolId],
    );
    return rows.map(_fromRow).toList(growable: false);
  }

  /// All installations recorded.
  List<ToolInstallation> all() {
    final rows = _db.select('SELECT * FROM installations ORDER BY tool_id, detected_at DESC');
    return rows.map(_fromRow).toList(growable: false);
  }

  /// Installations that DevPilot created and therefore may remove.
  List<ToolInstallation> managedOnly() {
    final rows = _db.select(
      'SELECT * FROM installations WHERE managed_by_devpilot = 1 '
      'AND install_path IS NOT NULL ORDER BY tool_id',
    );
    return rows.map(_fromRow).toList(growable: false);
  }

  /// The active installation for [toolId], if any.
  ToolInstallation? activeFor(String toolId) {
    final rows = _db.select(
      'SELECT * FROM installations WHERE tool_id = ? AND is_active = 1 LIMIT 1',
      <Object?>[toolId],
    );
    return rows.isEmpty ? null : _fromRow(rows.first);
  }

  /// Marks [installationId] as active for its tool and clears other flags.
  void setActive(String toolId, int installationId, {required String currentPathValue}) {
    _db.transaction(() {
      _db.execute(
        'UPDATE installations SET is_active = 0 WHERE tool_id = ?',
        <Object?>[toolId],
      );
      _db.execute(
        'UPDATE installations SET is_active = 1, verified_at = ? WHERE id = ?',
        <Object?>[DateTime.now().toUtc().toIso8601String(), installationId],
      );
      final row = _db.selectOne(
        'SELECT install_path FROM installations WHERE id = ?',
        <Object?>[installationId],
      );
      if (row != null) {
        _db.execute(
          'INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
          <Object?>[
            'active_path.$toolId',
            currentPathValue,
            DateTime.now().toUtc().toIso8601String(),
          ],
        );
      }
    });
  }

  /// Clears the active flag for a tool (used when the active installation is
  /// removed).
  void clearActive(String toolId) {
    _db.execute('UPDATE installations SET is_active = 0 WHERE tool_id = ?', <Object?>[toolId]);
  }

  void delete(int installationId) {
    _db.execute('DELETE FROM installations WHERE id = ?', <Object?>[installationId]);
  }

  void deleteForTool(String toolId) {
    _db.execute('DELETE FROM installations WHERE tool_id = ?', <Object?>[toolId]);
  }

  /// Removes detected rows of a tool whose version/paths are no longer present.
  int pruneMissing(String toolId, Set<String> keepIdentityKeys) {
    final existing = byTool(toolId);
    var removed = 0;
    for (final installation in existing) {
      if (installation.managedByDevPilot) continue;
      if (!keepIdentityKeys.contains(installation.identityKey)) {
        if (installation.id != null) {
          delete(installation.id!);
          removed++;
        }
      }
    }
    return removed;
  }

  /// Total number of installations.
  int count() {
    final row = _db.selectOne('SELECT COUNT(*) AS c FROM installations');
    return (row?['c'] as int?) ?? 0;
  }

  /// Upserts catalogue metadata for a manifest so the tools table is a mirror
  /// of the bundled manifests (useful for joins and history names).
  void syncManifest(ToolManifest manifest) {
    _db.execute(
      '''
      INSERT INTO tools (id, name, category, description, website, documentation,
        manifest_version, is_supported, notes, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT (id) DO UPDATE SET
        name = excluded.name,
        category = excluded.category,
        description = excluded.description,
        website = excluded.website,
        documentation = excluded.documentation,
        manifest_version = excluded.manifest_version,
        is_supported = excluded.is_supported,
        notes = excluded.notes,
        updated_at = excluded.updated_at
      ''',
      <Object?>[
        manifest.id,
        manifest.name,
        manifest.category.id,
        manifest.description,
        manifest.website,
        manifest.documentation,
        manifest.manifestVersion,
        manifest.isSupported ? 1 : 0,
        manifest.notes,
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
  }

  ToolInstallation _fromRow(dynamic row) {
    final extraRaw = row['extra_json'] as String?;
    Map<String, Object?>? extra;
    if (extraRaw != null && extraRaw.isNotEmpty) {
      final decoded = jsonDecode(extraRaw);
      if (decoded is Map<String, dynamic>) {
        extra = decoded;
      }
    }
    return ToolInstallation(
      id: row['id'] as int?,
      toolId: row['tool_id'] as String,
      version: row['version'] as String,
      installPath: row['install_path'] as String?,
      executablePath: row['executable_path'] as String?,
      source: InstallationSource.fromId(row['source'] as String?),
      isActive: (row['is_active'] as int? ?? 0) == 1,
      managedByDevPilot: (row['managed_by_devpilot'] as int? ?? 0) == 1,
      providerId: row['provider_id'] as String?,
      verifiedAt: _parseDate(row['verified_at'] as String?),
      detectedAt: _parseDate(row['detected_at'] as String?) ?? DateTime.now(),
      architecture: row['architecture'] as String?,
      extra: extra,
    );
  }
}

DateTime? _parseDate(String? value) =>
    value == null ? null : DateTime.tryParse(value)?.toLocal();
