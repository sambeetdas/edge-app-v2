import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import 'document_service.dart';

class KnowledgeDocumentEntity {
  final String id;
  final String fileName;
  final int fileSizeBytes;
  final int chunkCount;
  final DateTime createdAt;

  const KnowledgeDocumentEntity({
    required this.id,
    required this.fileName,
    required this.fileSizeBytes,
    required this.chunkCount,
    required this.createdAt,
  });

  factory KnowledgeDocumentEntity.fromMap(Map<String, Object?> map) {
    return KnowledgeDocumentEntity(
      id: map['Id'] as String,
      fileName: map['FileName'] as String,
      fileSizeBytes: map['FileSizeBytes'] as int,
      chunkCount: map['ChunkCount'] as int,
      createdAt: DateTime.parse(map['CreatedAt'] as String),
    );
  }
}

class KnowledgeChunkMatch {
  final String documentId;
  final String fileName;
  final int chunkIndex;
  final String content;
  final double score;

  const KnowledgeChunkMatch({
    required this.documentId,
    required this.fileName,
    required this.chunkIndex,
    required this.content,
    required this.score,
  });

  String get citationLabel => '$fileName §${chunkIndex + 1}';
}

/// 100% offline SQLite-backed document chunking and hybrid keyword/BM25 retrieval.
class KnowledgeService {
  final AppDatabase _db;
  final DocumentService _docService;
  static const _uuid = Uuid();

  static const Set<String> _stopWords = {
    'the', 'a', 'an', 'and', 'or', 'but', 'in', 'on', 'at', 'to', 'for',
    'of', 'with', 'by', 'is', 'are', 'was', 'were', 'be', 'been', 'being',
    'what', 'which', 'who', 'whom', 'this', 'that', 'these', 'those', 'it',
    'its', 'from', 'as', 'about', 'into', 'how', 'when', 'where', 'why',
  };

  KnowledgeService(this._db, this._docService);

  Future<List<KnowledgeDocumentEntity>> getDocuments() async {
    final db = await _db.database;
    final rows = await db.query(
      'KnowledgeDocumentEntity',
      orderBy: 'CreatedAt DESC',
    );
    return rows.map(KnowledgeDocumentEntity.fromMap).toList();
  }

  Future<KnowledgeDocumentEntity> addDocument({
    required String fileName,
    required Uint8List bytes,
  }) async {
    // Run heavy PDF/DOCX extraction off the UI thread to prevent jank.
    final chunks = await Isolate.run(
      () => DocumentService().extractChunksFromBytes(
        fileName: fileName,
        bytes: bytes,
      ),
    );
    final db = await _db.database;
    final docId = _uuid.v4();
    final now = DateTime.now().toUtc();

    await db.transaction((txn) async {
      await txn.insert('KnowledgeDocumentEntity', {
        'Id': docId,
        'FileName': fileName,
        'FileSizeBytes': bytes.length,
        'ChunkCount': chunks.length,
        'CreatedAt': now.toIso8601String(),
      });
      final batch = txn.batch();
      for (var i = 0; i < chunks.length; i++) {
        batch.insert('KnowledgeChunkEntity', {
          'Id': _uuid.v4(),
          'DocumentId': docId,
          'FileName': fileName,
          'ChunkIndex': i,
          'Content': chunks[i],
        });
      }
      await batch.commit(noResult: true);
    });

    return KnowledgeDocumentEntity(
      id: docId,
      fileName: fileName,
      fileSizeBytes: bytes.length,
      chunkCount: chunks.length,
      createdAt: now,
    );
  }

  Future<void> deleteDocument(String documentId) async {
    final db = await _db.database;
    await db.transaction((txn) async {
      await txn.delete(
        'KnowledgeChunkEntity',
        where: 'DocumentId = ?',
        whereArgs: [documentId],
      );
      await txn.delete(
        'KnowledgeDocumentEntity',
        where: 'Id = ?',
        whereArgs: [documentId],
      );
    });
  }

  Future<List<KnowledgeChunkMatch>> searchChunks(
    String query, {
    int topK = 4,
    double minScore = 0.1,
  }) async {
    final db = await _db.database;
    final rows = await db.query('KnowledgeChunkEntity');
    return rankChunks(
      query: query,
      rows: rows,
      topK: topK,
      minScore: minScore,
    );
  }

  static final _overviewIntentRe = RegExp(
    r'\b(explain|summarize|summary|summarise|overview|describe|outline|takeaways|highlights|key points|what is this|about this|tell me about|code|formula|equation|math|symbol|snippet|function|calculate)\b',
    caseSensitive: false,
  );

  /// Pure-Dart Okapi BM25 + exact-phrase ranker with conservative plural
  /// normalization. Returns only chunks meeting [minScore], except for
  /// broad overview/explanation queries which fall back to opening chunks.
  @visibleForTesting
  static List<KnowledgeChunkMatch> rankChunks({
    required String query,
    required List<Map<String, Object?>> rows,
    int topK = 4,
    double minScore = 0.1,
  }) {
    if (rows.isEmpty) return const [];

    final queryTokens = tokenize(query);
    final uniqueQueryTokens = queryTokens.toSet();
    final lowerQuery = query.trim().toLowerCase();
    final isOverviewQuery = _overviewIntentRe.hasMatch(lowerQuery);
    if (uniqueQueryTokens.isEmpty && lowerQuery.length < 4 && !isOverviewQuery) {
      return const [];
    }

    // Tokenize corpus once and compute document frequencies + average length.
    final tokenizedDocs = <List<String>>[];
    final docFreq = <String, int>{};
    var totalLen = 0;

    for (final row in rows) {
      final tokens = tokenize(row['Content'] as String);
      tokenizedDocs.add(tokens);
      totalLen += tokens.length;
      for (final term in tokens.toSet()) {
        docFreq[term] = (docFreq[term] ?? 0) + 1;
      }
    }

    final n = rows.length;
    final avgDl = n > 0 ? (totalLen / n).clamp(1.0, double.infinity) : 1.0;
    const k1 = 1.2;
    const b = 0.75;

    final scored = <KnowledgeChunkMatch>[];
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final content = row['Content'] as String;
      final lowerContent = content.toLowerCase();
      final tokens = tokenizedDocs[i];

      double score = 0;
      if (lowerQuery.length >= 4 && lowerContent.contains(lowerQuery)) {
        score += 3.0;
      }

      if (uniqueQueryTokens.isNotEmpty && tokens.isNotEmpty) {
        final freq = <String, int>{};
        for (final t in tokens) {
          freq[t] = (freq[t] ?? 0) + 1;
        }
        final dl = tokens.length;
        for (final qt in uniqueQueryTokens) {
          final tf = freq[qt] ?? 0;
          if (tf == 0) continue;
          final df = docFreq[qt] ?? 0;
          // Smoothed IDF that stays strongly positive even when n == 1.
          final idf = math.log(1.0 + (n + 1.0) / (df + 0.5));
          final denom = tf + k1 * (1.0 - b + b * (dl / avgDl));
          score += idf * ((tf * (k1 + 1.0)) / denom);
        }
      }

      if (score >= minScore) {
        scored.add(
          KnowledgeChunkMatch(
            documentId: row['DocumentId'] as String,
            fileName: row['FileName'] as String,
            chunkIndex: row['ChunkIndex'] as int,
            content: content,
            score: score,
          ),
        );
      }
    }

    if (scored.isEmpty && isOverviewQuery) {
      final opening = rows
          .map(
            (row) => KnowledgeChunkMatch(
              documentId: row['DocumentId'] as String,
              fileName: row['FileName'] as String,
              chunkIndex: row['ChunkIndex'] as int,
              content: row['Content'] as String,
              score: 0.5,
            ),
          )
          .toList()
        ..sort((a, b) => a.chunkIndex.compareTo(b.chunkIndex));
      return opening.take(topK).toList();
    }

    scored.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      if (cmp != 0) return cmp;
      return a.chunkIndex.compareTo(b.chunkIndex);
    });

    return scored.take(topK).toList();
  }

  static List<String> tokenize(String text) {
    return RegExp(r'[a-z0-9]{2,}')
        .allMatches(text.toLowerCase())
        .map((m) => stem(m.group(0)!))
        .where((w) => w.length >= 2 && !_stopWords.contains(w))
        .toList();
  }

  /// Conservative English plural normalizer (e.g. invoices -> invoice,
  /// policies -> policy, boxes -> box) without over-stemming roots.
  @visibleForTesting
  static String stem(String word) {
    if (word.length <= 3) return word;
    if (word.endsWith('ies') && word.length > 4) {
      return '${word.substring(0, word.length - 3)}y';
    }
    if (RegExp(r'(ch|sh|x|z|ss)es$').hasMatch(word) && word.length > 4) {
      return word.substring(0, word.length - 2);
    }
    if (word.endsWith('s') &&
        !word.endsWith('ss') &&
        !word.endsWith('us') &&
        !word.endsWith('is')) {
      return word.substring(0, word.length - 1);
    }
    return word;
  }
}
