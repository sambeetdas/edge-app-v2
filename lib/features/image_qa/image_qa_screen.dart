import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/utils/formatters.dart';
import '../../core/widgets/structured_response_card.dart';
import '../../data/services/agent_service.dart';
import '../../providers/app_providers.dart';
import '../../providers/model_loader_helper.dart';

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
  String _answer = '';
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
        _answer = '';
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

  Future<void> _ask() async {
    final file = _selectedImage;
    final question = _questionCtrl.text.trim();
    if (file == null || question.isEmpty || _isAsking) return;

    setState(() {
      _isAsking = true;
      _answer = '';
      _error = null;
    });

    try {
      await ensureModelLoadedFromWidget(ref);
      final info = await ref.read(modelManagerProvider).getDownloadedModel();

      final sb = StringBuffer();
      int lastUiMs = DateTime.now().millisecondsSinceEpoch;

      await for (final token in ref.read(visionEngineProvider).askAboutImage(
            imageFile: file,
            question: question,
            mmProjPath: info?.mmProjPath,
            preExtractedText: _ocrText,
          )) {
        sb.write(token);
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (nowMs - lastUiMs >= 80) {
          lastUiMs = nowMs;
          if (mounted) {
            setState(() => _answer = Formatters.stripMarkdown(sb.toString()));
          }
        }
      }

      if (mounted) {
        setState(() {
          _answer = Formatters.stripMarkdown(sb.toString());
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

  Future<void> _continueInChat() async {
    final history = ref.read(chatHistoryServiceProvider);
    final q = _questionCtrl.text.trim();
    final session = await history.createSession(
      title: q.isNotEmpty
          ? 'Scan: ${q.length > 32 ? '${q.substring(0, 32)}…' : q}'
          : 'Scan Follow-up',
    );
    final ocr = (_ocrText ?? '').trim();
    final clippedOcr = ocr.length > 1600 ? '${ocr.substring(0, 1600)}…' : ocr;
    await history.addMessage(
      sessionId: session.id,
      role: 'user',
      content: 'Scanned image text (OCR):\n$clippedOcr\n\nQuestion: $q',
    );
    await history.addMessage(
      sessionId: session.id,
      role: 'assistant',
      content: _answer,
    );
    ref.read(dataRefreshProvider.notifier).bump();
    if (!mounted) return;
    context.push('/chat/${session.id}');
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
      appBar: AppBar(title: const Text('Scan & Image OCR')),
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
          const SizedBox(height: 16),
          TextField(
            controller: _questionCtrl,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              hintText: 'Ask a question about this image...',
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: (_selectedImage == null || _isAsking) ? null : _ask,
            icon: Icon(_isAsking ? Icons.hourglass_top : Icons.search_rounded),
            label: Text(_isAsking ? 'Analyzing…' : 'Ask About Image'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          if (_answer.isNotEmpty) ...[
            const SizedBox(height: 18),
            StructuredResponseCard(
              title: 'Scan Result',
              icon: Icons.document_scanner_outlined,
              text: _answer,
              footer: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _isAsking ? null : _continueInChat,
                    icon: const Icon(Icons.forum_outlined, size: 18),
                    label: const Text('Continue in Chat'),
                  ),
                  if (_ocrText != null && _ocrText!.isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: _isAsking ? null : _sendScanToAgent,
                      icon: const Icon(Icons.smart_toy_outlined, size: 18),
                      label: const Text('Send to Agent'),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
