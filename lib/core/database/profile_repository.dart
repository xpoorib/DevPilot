/// Persistence for project profiles and project version pins.

import 'dart:convert';

import 'package:devpilot/core/database/database_connection.dart';
import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/models/project_profile.dart';

/// CRUD operations for `project_profiles`.
class ProfileRepository {
  ProfileRepository(this._db);

  final DevPilotDatabase _db;

  List<ProjectProfile> all() {
    final rows = _db.select('SELECT * FROM project_profiles ORDER BY updated_at DESC');
    return rows.map(_fromRow).toList(growable: false);
  }

  ProjectProfile? byId(int id) {
    final row = _db.selectOne('SELECT * FROM project_profiles WHERE id = ?', <Object?>[id]);
    return row == null ? null : _fromRow(row);
  }

  ProjectProfile? active() {
    final row = _db.selectOne('SELECT * FROM project_profiles WHERE is_active = 1 LIMIT 1');
    return row == null ? null : _fromRow(row);
  }

  ProjectProfile insert(ProjectProfile profile) {
    _db.execute(
      '''
      INSERT INTO project_profiles (
        name, description, project_path, tools_json, variables_json,
        template_id, color_value, is_active, created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      <Object?>[
        profile.name,
        profile.description,
        profile.projectPath,
        jsonEncode(profile.tools.map((t) => t.toJson()).toList()),
        jsonEncode(profile.variables.map((v) => v.toJson()).toList()),
        profile.templateId,
        profile.colorValue,
        profile.isActive ? 1 : 0,
        profile.createdAt.toUtc().toIso8601String(),
        profile.updatedAt.toUtc().toIso8601String(),
      ],
    );
    final row = _db.selectOne('SELECT last_insert_rowid() AS id');
    final id = (row?['id'] as int?) ?? 0;
    final stored = byId(id);
    if (stored == null) {
      throw const DatabaseException('Profile insert did not produce a row.');
    }
    return stored;
  }

  ProjectProfile update(ProjectProfile profile) {
    final id = profile.id;
    if (id == null) {
      throw const ValidationException('Cannot update a profile without an id.');
    }
    _db.execute(
      '''
      UPDATE project_profiles SET
        name = ?, description = ?, project_path = ?, tools_json = ?,
        variables_json = ?, template_id = ?, color_value = ?, updated_at = ?
      WHERE id = ?
      ''',
      <Object?>[
        profile.name,
        profile.description,
        profile.projectPath,
        jsonEncode(profile.tools.map((t) => t.toJson()).toList()),
        jsonEncode(profile.variables.map((v) => v.toJson()).toList()),
        profile.templateId,
        profile.colorValue,
        DateTime.now().toUtc().toIso8601String(),
        id,
      ],
    );
    return byId(id)!;
  }

  void delete(int id) {
    _db.execute('DELETE FROM project_profiles WHERE id = ?', <Object?>[id]);
  }

  /// Activates [id] exclusively; clears any other active profile.
  void activate(int id) {
    _db.transaction(() {
      _db.execute('UPDATE project_profiles SET is_active = 0 WHERE is_active = 1');
      _db.execute(
        'UPDATE project_profiles SET is_active = 1, last_activated_at = ? WHERE id = ?',
        <Object?>[DateTime.now().toUtc().toIso8601String(), id],
      );
    });
  }

  void deactivateAll() {
    _db.execute('UPDATE project_profiles SET is_active = 0 WHERE is_active = 1');
  }

  bool nameExists(String name, {int? excludingId}) {
    final row = excludingId == null
        ? _db.selectOne('SELECT id FROM project_profiles WHERE name = ?', <Object?>[name])
        : _db.selectOne(
            'SELECT id FROM project_profiles WHERE name = ? AND id != ?',
            <Object?>[name, excludingId],
          );
    return row != null;
  }

  /// Creates a copy of [id] with " (copy)" appended to the name.
  ProjectProfile duplicate(int id) {
    final original = byId(id);
    if (original == null) {
      throw InstallationNotFoundException('profile:$id');
    }
    var name = '${original.name} (copy)';
    var counter = 2;
    while (nameExists(name)) {
      name = '${original.name} (copy $counter)';
      counter++;
    }
    final now = DateTime.now();
    return insert(
      original.copyWith(
        id: null,
        name: name,
        isActive: false,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  ProjectProfile _fromRow(dynamic row) {
    final toolsRaw = row['tools_json'] as String? ?? '[]';
    final variablesRaw = row['variables_json'] as String? ?? '[]';
    final tools = (jsonDecode(toolsRaw) as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .map(ProfileToolPin.fromJson)
        .toList(growable: false);
    final variables = (jsonDecode(variablesRaw) as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .map(ProfileVariable.fromJson)
        .toList(growable: false);
    return ProjectProfile(
      id: row['id'] as int?,
      name: row['name'] as String,
      description: row['description'] as String? ?? '',
      projectPath: row['project_path'] as String?,
      tools: tools,
      variables: variables,
      createdAt: DateTime.tryParse(row['created_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      updatedAt: DateTime.tryParse(row['updated_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      isActive: (row['is_active'] as int? ?? 0) == 1,
      templateId: row['template_id'] as String?,
      colorValue: row['color_value'] as int?,
    );
  }
}

/// Per-project version pins (`.devpilot.json` mirrors this table).
class ProjectVersionPinRepository {
  ProjectVersionPinRepository(this._db);

  final DevPilotDatabase _db;

  Map<String, String> forProject(String projectPath) {
    final rows = _db.select(
      'SELECT tool_id, version FROM project_version_pins WHERE project_path = ?',
      <Object?>[projectPath],
    );
    return <String, String>{
      for (final row in rows) row['tool_id'] as String: row['version'] as String,
    };
  }

  void pin(String projectPath, String toolId, String version) {
    _db.execute(
      '''
      INSERT INTO project_version_pins (project_path, tool_id, version, created_at)
      VALUES (?, ?, ?, ?)
      ON CONFLICT (project_path, tool_id) DO UPDATE SET version = excluded.version
      ''',
      <Object?>[
        projectPath,
        toolId,
        version,
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
  }

  void unpin(String projectPath, String toolId) {
    _db.execute(
      'DELETE FROM project_version_pins WHERE project_path = ? AND tool_id = ?',
      <Object?>[projectPath, toolId],
    );
  }

  void clearProject(String projectPath) {
    _db.execute(
      'DELETE FROM project_version_pins WHERE project_path = ?',
      <Object?>[projectPath],
    );
  }
}
