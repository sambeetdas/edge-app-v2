import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/utils/formatters.dart';
import '../../core/widgets/structured_response_card.dart';
import '../../data/services/agent_service.dart';
import '../../data/services/knowledge_service.dart';
import '../../engine/models/chat_models.dart';
import '../../providers/app_providers.dart';
import '../../providers/model_loader_helper.dart';

class _ScanTurn {
  final String question;
  String answer = '';

  _ScanTurn({required this.question});
}

class ImageQaScreen extends ConsumerStatefulWidget {
  const ImageQaScreen({super.key});

  @override
  ConsumerState<ImageQaScreen> createState() => _ImageQaScreenState();
}

class _ImageQaScreenState extends ConsumerState<ImageQaScreen> {
  final _picker = ImagePicker();
  final _questionCtrl = TextEditingController();
  File? _selectedImage;
  String? _ocrText;
  final List<_ScanTurn> _turns = [];
  bool _isAsking = false;
  bool _isScanning = false;
  String? _error;

  @override
  void dispose() {
    _questionCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (picked == null || !mounted) return;
      final file = File(picked.path);
      setState(() {
        _selectedImage = file;
        _ocrText = null;
        _turns.clear();
        _error = null;
        _isScanning = true;
      });
      final ocr = await ref.read(visionEngineProvider).extractText(file);
      if (!mounted) return;
      setState(() {
        _ocrText = ocr;
        _isScanning = false;
      });
    } catch (e, st) {
      debugPrint('Scan image error: $e\n$st');
      if (mounted) {
        setState(() {
          _error = 'Failed to scan image: $e';
          _isScanning = false;
        });
      }
    }
  }

  static final _scanGeneralIntentRe = RegExp(
    r'\b(summarize|summary|summarise|extract|explain|describe|list|read|translate|key points|dates|total|amount|price|items|email|phone|number|name|address|contact|it|this|that|them|above|more|details|elaborate|clarify|all text|code|formula|equation|math|symbol|snippet|function|calculate)\b',
    caseSensitive: false,
  );

  bool _isRelevantToScan(String question, String ocrText) {
    if (_scanGeneralIntentRe.hasMatch(question)) return true;
    final lowerQ = question.trim().toLowerCase();
    if (lowerQ.length >= 2 && ocrText.toLowerCase().contains(lowerQ)) {
      return true;
    }
    final qTokens = KnowledgeService.tokenize(question).toSet();
    if (qTokens.isEmpty) return true;
    final ocrTokens = KnowledgeService.tokenize(ocrText).toSet();
    return qTokens.any(ocrTokens.contains);
  }

  Future<void> _ask() async {
    final file = _selectedImage;
    final question = _questionCtrl.text.trim();
    if (file == null || question.isEmpty || _isAsking) return;
    FocusScope.of(context).unfocus();

    setState(() {
      _isAsking = true;
      _error = null;
    });

    try {
      await ensureModelLoadedFromWidget(ref);
      final ocrText =
          _ocrText ?? await ref.read(visionEngineProvider).extractText(file);
      if (ocrText.trim().isEmpty) {
        if (mounted) {
          setState(() {
            _error =
                'No readable text was detected in this image. Try a clearer photo.';
            _isAsking = false;
          });
        }
        return;
      }

      if (!_isRelevantToScan(question, ocrText)) {
        if (mounted) {
          setState(() {
            _ocrText = ocrText;
            _error = 'No relevant text matched your question in this scan.';
            _isAsking = false;
          });
        }
        return;
      }

      _questionCtrl.clear();
      final turn = _ScanTurn(question: question);
      setState(() {
        _ocrText = ocrText;
        _turns.add(turn);
      });

      final historyMessages = <ChatMessage>[];
      final priorTurns = _turns.length > 1
          ? _turns.sublist(
              (_turns.length - 5).clamp(0, _turns.length - 1),
              _turns.length - 1,
            )
          : const <_ScanTurn>[];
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
            'You are Edged Scan, an offline image text assistant. '
            'Answer the user\'s question directly using only the extracted OCR text below '
            '(whether it is a note, visiting card, document, screenshot, sign, or receipt). '
            'Match the format the user asks for (e.g., a concise paragraph for a summary, bullets only if they ask for key points or a list, or a direct answer for a specific question). '
            'Preserve any code, math formulas, and special characters verbatim (wrap code in fenced ``` blocks). '
            'If the OCR text does not contain the answer, reply ONLY with: This information is not in the scanned image.\n\n'
            'Extracted OCR Text:\n$ocrText',
        messages: historyMessages,
        temperature: 0.2,
        maxTokens: 512,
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
            setState(
              () => turn.answer =
                  Formatters.stripThinkAndControlTokens(sb.toString()),
            );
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

  Future<void> _sendScanToAgent() async {
    final ocr = (_ocrText ?? '').trim();
    if (ocr.isEmpty) return;
    final custom = await ref.read(agentServiceProvider).getCustomAgents();
    if (!mounted) return;
    final preferredIds = [
      'card_to_email',
      'contact_saver',
      'calendar_event',
      'code_explainer',
      'action_reminder',
      'scheduled_email',
      'scheduled_whatsapp',
      'summarizer',
    ];
    final ordered = <AgentDefinition>[
      for (final id in preferredIds)
        ...AgentService.builtInAgents.where((a) => a.id == id),
      ...custom,
    ];
    final picked = await showModalBottomSheet<AgentDefinition>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Text(
                'Send Scanned Text to Agent',
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
            for (final agent in ordered)
              ListTile(
                leading: Text(agent.icon, style: const TextStyle(fontSize: 22)),
                title: Text(agent.name),
                subtitle: Text(
                  agent.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.pop(ctx, agent),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final clipped = ocr.length > 2000 ? '${ocr.substring(0, 2000)}…' : ocr;
    context.push(
      '/agents/run/${picked.id}',
      extra: {'initialInput': clipped},
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan & Image OCR'),
        actions: [
          if (_turns.isNotEmpty)
            IconButton(
              tooltip: 'Clear Q&A thread',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: _isAsking
                  ? null
                  : () => setState(() {
                        _turns.clear();
                        _error = null;
                      }),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickImage(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: const Text('Take Photo'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickImage(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Pick Image'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_selectedImage != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.file(
                _selectedImage!,
                height: 240,
                width: double.infinity,
                fit: BoxFit.cover,
              ),
            )
          else
            Container(
              height: 180,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: theme.colorScheme.outline.withValues(alpha: 0.35),
                ),
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.image_outlined,
                      size: 44,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Select or capture an image to analyze offline',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_isScanning) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ] else if (_ocrText != null) ...[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _ocrText!.isEmpty
                      ? 'No text detected via offline OCR.'
                      : 'Offline OCR detected ${_ocrText!.length} chars.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final prompt in const [
                  'Summarize this text',
                  'Extract key points & dates',
                  'Extract all text cleanly',
                ])
                  ActionChip(
                    label: Text(prompt),
                    onPressed: () {
                      _questionCtrl.text = prompt;
                      _ask();
                    },
                  ),
                if (_ocrText!.isNotEmpty)
                  ActionChip(
                    avatar: const Icon(Icons.smart_toy_outlined, size: 16),
                    label: const Text('Run Agent on Scan'),
                    onPressed: _sendScanToAgent,
                  ),
              ],
            ),
          ],
          if (_turns.isNotEmpty) ...[
            const SizedBox(height: 18),
            for (var i = 0; i < _turns.length; i++) ...[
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
                    _turns[i].question,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              StructuredResponseCard(
                title: 'Scan Result',
                icon: Icons.document_scanner_outlined,
                text: _turns[i].answer.isEmpty ? 'Thinking…' : _turns[i].answer,
                footer: (i == _turns.length - 1 &&
                        _ocrText != null &&
                        _ocrText!.isNotEmpty)
                    ? OutlinedButton.icon(
                        onPressed: _isAsking ? null : _sendScanToAgent,
                        icon: const Icon(Icons.smart_toy_outlined, size: 18),
                        label: const Text('Send to Agent'),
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
                  ? 'Ask a question about this image...'
                  : 'Ask a follow-up question about this scan...',
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: (_selectedImage == null || _isAsking) ? null : _ask,
            icon: Icon(_isAsking ? Icons.hourglass_top : Icons.search_rounded),
            label: Text(
              _isAsking
                  ? 'Analyzing…'
                  : (_turns.isEmpty ? 'Ask About Image' : 'Ask Follow-up'),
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
