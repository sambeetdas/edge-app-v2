import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/formatters.dart';
import '../../core/widgets/structured_response_card.dart';
import '../../data/services/knowledge_service.dart';
import '../../engine/models/chat_models.dart';
import '../../providers/app_providers.dart';
import '../../providers/model_loader_helper.dart';

class _KnowledgeTurn {
  final String question;
  String answer = '';
  List<KnowledgeChunkMatch> citations;

  _KnowledgeTurn({
    required this.question,
    this.citations = const [],
  });
}

class DocumentQaScreen extends ConsumerStatefulWidget {
  const DocumentQaScreen({super.key});

  @override
  ConsumerState<DocumentQaScreen> createState() => _DocumentQaScreenState();
}

class _DocumentQaScreenState extends ConsumerState<DocumentQaScreen> {
  static const MethodChannel _deviceChannel =
      MethodChannel('com.edgedai.app/device');

  final _questionCtrl = TextEditingController();
  List<KnowledgeDocumentEntity> _docs = [];
  final List<_KnowledgeTurn> _turns = [];
  List<KnowledgeChunkMatch> _lastCitations = [];
  bool _isExtracting = false;
  bool _isAsking = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadDocs();
  }

  @override
  void dispose() {
    _questionCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDocs() async {
    final docs = await ref.read(knowledgeServiceProvider).getDocuments();
    if (!mounted) return;
    setState(() => _docs = docs);
  }

  Future<void> _pickDocument() async {
    setState(() {
      _error = null;
      _isExtracting = true;
    });

    try {
      String fileName;
      Uint8List bytes;

      if (!kIsWeb && Platform.isAndroid) {
        final raw = await _deviceChannel.invokeMapMethod<String, dynamic>(
          'pickDocument',
        );
        if (raw == null) {
          setState(() => _isExtracting = false);
          return;
        }
        fileName = (raw['name'] as String?) ?? 'document';
        final tempPath = raw['path'] as String?;
        if (tempPath != null && tempPath.isNotEmpty) {
          final tempFile = File(tempPath);
          try {
            bytes = await tempFile.readAsBytes();
          } finally {
            if (await tempFile.exists()) {
              await tempFile.delete();
            }
          }
        } else {
          final rawBytes = raw['bytes'];
          if (rawBytes is Uint8List) {
            bytes = rawBytes;
          } else if (rawBytes is List) {
            bytes = Uint8List.fromList(rawBytes.cast<int>());
          } else {
            throw Exception('Selected file returned invalid data.');
          }
        }
      } else {
        final picked = await FilePicker.pickFile(type: FileType.any);
        if (picked == null) {
          setState(() => _isExtracting = false);
          return;
        }
        fileName = picked.name;
        bytes = await picked.readAsBytes();
      }

      await ref.read(knowledgeServiceProvider).addDocument(
            fileName: fileName,
            bytes: bytes,
          );
      await _loadDocs();
      if (!mounted) return;
      setState(() {
        _isExtracting = false;
        _error = null;
      });
    } catch (e, st) {
      debugPrint('Knowledge upload error: $e\n$st');
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isExtracting = false;
      });
    }
  }

  Future<void> _deleteDoc(KnowledgeDocumentEntity doc) async {
    await ref.read(knowledgeServiceProvider).deleteDocument(doc.id);
    await _loadDocs();
  }

  static final _followUpRe = RegExp(
    r'\b(it|this|that|them|those|above|more|elaborate|clarify|detail|details|expand|example|point|points|first|second|third|why|how so)\b',
    caseSensitive: false,
  );

  Future<void> _ask() async {
    final question = _questionCtrl.text.trim();
    if (_docs.isEmpty || question.isEmpty || _isAsking) return;
    FocusScope.of(context).unfocus();

    setState(() {
      _isAsking = true;
      _error = null;
    });

    try {
      await ensureModelLoadedFromWidget(ref);
      var matches = await ref
          .read(knowledgeServiceProvider)
          .searchChunks(question, topK: 4);

      // Only reuse prior excerpts when the user asks a genuine contextual follow-up
      // (e.g. "elaborate on point 2" or "explain that more"), not an off-topic question.
      if (matches.isEmpty &&
          _turns.isNotEmpty &&
          _lastCitations.isNotEmpty &&
          _followUpRe.hasMatch(question)) {
        matches = _lastCitations;
      }

      if (matches.isEmpty) {
        setState(() {
          _error = _docs.isEmpty
              ? 'No indexed documents yet. Upload a document first.'
              : 'No relevant excerpts matched your question in the indexed documents.';
          _isAsking = false;
        });
        return;
      }

      _questionCtrl.clear();
      final turn = _KnowledgeTurn(question: question, citations: matches);
      setState(() {
        _turns.add(turn);
        _lastCitations = matches;
      });

      final contextBlock = matches
          .map((m) => '[${m.citationLabel}]\n${m.content}')
          .join('\n\n---\n\n');

      final historyMessages = <ChatMessage>[];
      final priorTurns = _turns.length > 1
          ? _turns.sublist(
              (_turns.length - 5).clamp(0, _turns.length - 1),
              _turns.length - 1,
            )
          : const <_KnowledgeTurn>[];
      for (final t in priorTurns) {
        historyMessages.add(ChatMessage(role: ChatRole.user, content: t.question));
        if (t.answer.isNotEmpty) {
          historyMessages.add(
            ChatMessage(role: ChatRole.assistant, content: t.answer),
          );
        }
      }
      historyMessages.add(ChatMessage(role: ChatRole.user, content: question));

      final request = ChatRequest(
        systemPrompt:
            'You are Edged Knowledge, an offline document assistant. '
            'Answer strictly using the provided document excerpts and cite sources inline like [filename §chunk]. '
            'Match the format the user asks for (e.g., a concise paragraph for a summary, bullets only if they ask for key points or a list, or a direct answer for a specific question). '
            'Preserve any code, math formulas, and special characters verbatim (wrap code in fenced ``` blocks). '
            'If the excerpts do not contain the answer, reply ONLY with: This information is not in your indexed documents.\n\n'
            'Document Excerpts:\n$contextBlock',
        messages: historyMessages,
        temperature: 0.3,
        topP: 0.9,
        maxTokens: 512,
        repeatPenalty: 1.1,
      );

      final sb = StringBuffer();
      int lastUiMs = DateTime.now().millisecondsSinceEpoch;

      await for (final token
          in ref.read(chatEngineProvider).generateStream(request)) {
        sb.write(token);
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (nowMs - lastUiMs >= 80) {
          lastUiMs = nowMs;
          if (mounted) {
            setState(() {
              turn.answer = Formatters.stripThinkAndControlTokens(sb.toString());
            });
          }
        }
      }

      if (mounted) {
        setState(() {
          turn.answer = Formatters.stripThinkAndControlTokens(sb.toString());
          _isAsking = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isAsking = false;
        });
      }
    }
  }

  void _showCitationSheet(KnowledgeChunkMatch match) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.article_outlined,
                    color: Theme.of(ctx).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      match.citationLabel,
                      style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const Divider(),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.5,
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    match.content,
                    style: Theme.of(ctx)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(height: 1.5),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(dataRefreshProvider, (_, __) => _loadDocs());
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Knowledge Base'),
        actions: [
          if (_turns.isNotEmpty)
            IconButton(
              tooltip: 'Clear Q&A thread',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: _isAsking
                  ? null
                  : () => setState(() {
                        _turns.clear();
                        _lastCitations = [];
                        _error = null;
                      }),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: _isExtracting ? null : _pickDocument,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 22,
                ),
                child: Column(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer
                            .withValues(alpha: 0.8),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.upload_file_rounded,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _isExtracting
                          ? 'Indexing document offline…'
                          : 'Add Document to Knowledge Base',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Offline RAG across .txt, .md, .docx, and .pdf (up to 10 MB)',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_docs.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'Indexed Documents (${_docs.length})',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 8),
            for (final doc in _docs)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(
                    Icons.description_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  title: Text(
                    doc.fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${Formatters.formatBytes(doc.fileSizeBytes)} · ${doc.chunkCount} chunks',
                    style: theme.textTheme.bodySmall,
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline_rounded),
                    tooltip: 'Remove document',
                    onPressed: () => _deleteDoc(doc),
                  ),
                ),
              ),
          ],
          if (_turns.isNotEmpty) ...[
            const SizedBox(height: 18),
            for (final turn in _turns) ...[
              Align(
                alignment: Alignment.centerRight,
                child: Container(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.82,
                  ),
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    turn.question,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              StructuredResponseCard(
                title: 'Knowledge Answer',
                icon: Icons.auto_awesome_outlined,
                text: turn.answer.isEmpty ? 'Thinking…' : turn.answer,
                footer: turn.citations.isNotEmpty
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Sources (tap to inspect excerpt)',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: turn.citations
                                .map(
                                  (c) => ActionChip(
                                    avatar: Icon(
                                      Icons.article_outlined,
                                      size: 16,
                                      color: theme.colorScheme.primary,
                                    ),
                                    label: Text(c.citationLabel),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => _showCitationSheet(c),
                                  ),
                                )
                                .toList(),
                          ),
                        ],
                      )
                    : null,
              ),
              const SizedBox(height: 14),
            ],
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _questionCtrl,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(
              hintText: _turns.isEmpty
                  ? 'Search & ask across your indexed documents...'
                  : 'Ask a follow-up question in this thread...',
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: (_docs.isEmpty || _isAsking) ? null : _ask,
            icon: Icon(_isAsking ? Icons.hourglass_top : Icons.search_rounded),
            label: Text(
              _isAsking
                  ? 'Searching & Answering…'
                  : (_turns.isEmpty ? 'Ask Knowledge Base' : 'Ask Follow-up'),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
        ],
      ),
    );
  }
}
