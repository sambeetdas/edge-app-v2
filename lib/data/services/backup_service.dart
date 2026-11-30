import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../database/app_database.dart';
import 'auth_service.dart';

/// 100% offline JSON export & restore for Edged local data.
class BackupService {
  final AppDatabase _db;
  final AuthService _auth;

  static const int currentSchemaVersion = 4;

  static const _tables = [
    'ChatSessionEntity',
    'ChatMessageEntity',
    'CustomAgentEntity',
    'AgentRunEntity',
    'AgentMessageEntity',
    'CustomSkillEntity',
    'KnowledgeDocumentEntity',
    'KnowledgeChunkEntity',
    'ProactiveReminderEntity',
  ];

  BackupService(this._db, this._auth);

  Future<({String fileName, String json, int recordCount})>
      buildBackupJson() async {
    final db = await _db.database;
    final data = <String, dynamic>{};
    var count = 0;

    for (final table in _tables) {
      final rows = await db.query(table);
      data[table] = rows;
      count += rows.length;
    }

    final profile = await _auth.getProfile();
    final payload = {
      'app': 'Edged',
      'schemaVersion': currentSchemaVersion,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'profile': {
        'name': profile.name,
        'phone': profile.phone,
        'email': profile.email,
      },
      'tables': data,
    };

    final stamp = DateTime.now().millisecondsSinceEpoch;
    return (
      fileName: 'edged_backup_$stamp.json',
      json: const JsonEncoder.withIndent('  ').convert(payload),
      recordCount: count,
    );
  }

  Future<({String path, int recordCount})> exportBackup() async {
    final built = await buildBackupJson();
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, built.fileName));
    await file.writeAsString(built.json);
    return (path: file.path, recordCount: built.recordCount);
  }

  Future<int> importBackupJson(String jsonString) async {
    final decoded = jsonDecode(jsonString);
    if (decoded is! Map<String, dynamic> ||
        decoded['app'] != 'Edged' ||
        decoded['tables'] is! Map) {
      throw const FormatException('Invalid Edged backup file.');
    }

    final schemaVersion = decoded['schemaVersion'];
    if (schemaVersion is! int ||
        schemaVersion < 1 ||
        schemaVersion > currentSchemaVersion) {
      throw FormatException(
        'Unsupported backup schema version: $schemaVersion (max supported: $currentSchemaVersion).',
      );
    }

    final tables = Map<String, dynamic>.from(decoded['tables'] as Map);
    final db = await _db.database;
    var restored = 0;

    await db.transaction((txn) async {
      for (final table in _tables) {
        final rawRows = tables[table];
        if (rawRows is! List) continue;
        final colInfo = await txn.rawQuery('PRAGMA table_info($table)');
        final allowedCols = {
          for (final c in colInfo)
            if (c['name'] is String) c['name'] as String,
        };
        if (allowedCols.isEmpty) continue;

        for (final item in rawRows) {
          if (item is Map) {
            final sanitized = <String, Object?>{};
            for (final entry in item.entries) {
              final key = entry.key.toString();
              if (allowedCols.contains(key)) {
                sanitized[key] = entry.value;
              }
            }
            if (sanitized.isEmpty) continue;
            await txn.insert(
              table,
              sanitized,
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
            restored++;
          }
        }
      }
    });

    final profileMap = decoded['profile'];
    if (profileMap is Map) {
      await _auth.saveProfile(
        UserProfile(
          name: (profileMap['name'] as String?) ?? '',
          phone: (profileMap['phone'] as String?) ?? '',
          email: (profileMap['email'] as String?) ?? '',
        ),
      );
    }

    return restored;
  }
}
