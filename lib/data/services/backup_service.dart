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

  static const _tables = [
    'ChatSessionEntity',
    'ChatMessageEntity',
    'CustomAgentEntity',
    'CustomSkillEntity',
    'KnowledgeDocumentEntity',
    'KnowledgeChunkEntity',
    'ProactiveReminderEntity',
  ];

  BackupService(this._db, this._auth);

  Future<({String path, int recordCount})> exportBackup() async {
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
      'schemaVersion': 4,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'profile': {
        'name': profile.name,
        'phone': profile.phone,
        'email': profile.email,
      },
      'tables': data,
    };

    final dir = await getApplicationDocumentsDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final file = File(p.join(dir.path, 'edged_backup_$stamp.json'));
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(payload));
    return (path: file.path, recordCount: count);
  }

  Future<int> importBackupJson(String jsonString) async {
    final decoded = jsonDecode(jsonString);
    if (decoded is! Map<String, dynamic> || decoded['tables'] is! Map) {
      throw const FormatException('Invalid Edged backup file.');
    }

    final tables = Map<String, dynamic>.from(decoded['tables'] as Map);
    final db = await _db.database;
    var restored = 0;

    await db.transaction((txn) async {
      for (final table in _tables) {
        final rawRows = tables[table];
        if (rawRows is! List) continue;
        for (final item in rawRows) {
          if (item is Map) {
            await txn.insert(
              table,
              Map<String, Object?>.from(item),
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
