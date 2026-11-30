import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';

class ChatBubbleModel {
  String id;
  final bool isUser;
  String content;
  bool isStreaming;
  bool hasStartedStreaming;
  bool isStillThinking;
  bool hasFailed;
  bool isTruncated;
  final DateTime timestamp;

  ChatBubbleModel({
    required this.id,
    required this.isUser,
    required this.content,
    this.isStreaming = false,
    this.hasStartedStreaming = false,
    this.isStillThinking = false,
    this.hasFailed = false,
    this.isTruncated = false,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

class ChatBubbleWidget extends StatelessWidget {
  final ChatBubbleModel bubble;
  final VoidCallback? onRetry;
  final VoidCallback? onRegenerate;
  final VoidCallback? onContinue;

  const ChatBubbleWidget({
    super.key,
    required this.bubble,
    this.onRetry,
    this.onRegenerate,
    this.onContinue,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final userBg = isDark ? AppColors.userBubbleDark : AppColors.userBubbleLight;
    final aiBg = isDark ? AppColors.aiBubbleDark : AppColors.aiBubbleLight;
    final aiText =
        isDark ? AppColors.aiBubbleTextDark : AppColors.aiBubbleTextLight;

    final alignment =
        bubble.isUser ? Alignment.centerRight : Alignment.centerLeft;
    final bgColor = bubble.isUser ? userBg : aiBg;
    final textColor = bubble.isUser ? Colors.white : aiText;

    final rawContent = bubble.isUser
        ? bubble.content
        : _stripThinkBlocks(bubble.content);
    final plainCopyContent = bubble.isUser
        ? bubble.content
        : Formatters.stripMarkdown(bubble.content);

    return Align(
      alignment: alignment,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.86,
        ),
        margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 12),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: bubble.isUser ? null : bgColor,
          gradient: bubble.isUser ? AppColors.brandGradient : null,
          border: bubble.isUser
              ? null
              : Border.all(
                  color: (isDark ? AppColors.outlineDark : AppColors.outline)
                      .withValues(alpha: 0.55),
                ),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(20),
            topRight: const Radius.circular(20),
            bottomLeft: Radius.circular(bubble.isUser ? 20 : 6),
            bottomRight: Radius.circular(bubble.isUser ? 6 : 20),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (bubble.isStreaming &&
                (!bubble.hasStartedStreaming || rawContent.isEmpty))
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    bubble.isStillThinking
                        ? 'Still thinking…'
                        : 'Responding…',
                    style: TextStyle(
                      color: textColor.withValues(alpha: 0.85),
                      fontStyle: FontStyle.italic,
                      fontSize: 13.5,
                    ),
                  ),
                ],
              )
            else if (bubble.isUser)
              SelectableText(
                rawContent,
                style: TextStyle(
                  color: textColor,
                  fontSize: 16,
                  height: 1.45,
                ),
              )
            else
              _MarkdownMessageBody(
                text: rawContent,
                textColor: textColor,
                isDark: isDark,
              ),
            if (!bubble.isUser && bubble.isStreaming && rawContent.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: textColor.withValues(alpha: 0.75),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Generating…',
                      style: TextStyle(
                        color: textColor.withValues(alpha: 0.75),
                        fontStyle: FontStyle.italic,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            if (!bubble.isUser && !bubble.isStreaming && rawContent.isNotEmpty)
              Wrap(
                spacing: 4,
                children: [
                  if (bubble.isTruncated &&
                      !bubble.hasFailed &&
                      onContinue != null)
                    FilledButton.tonalIcon(
                      onPressed: onContinue,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        tapTargetSize: MaterialTapTargetSize.padded,
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 17),
                      label: const Text(
                        'Continue',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                  TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: plainCopyContent));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Copied to clipboard'),
                          duration: Duration(seconds: 1),
                        ),
                      );
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: textColor.withValues(alpha: 0.78),
                      minimumSize: const Size(48, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      tapTargetSize: MaterialTapTargetSize.padded,
                    ),
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copy', style: TextStyle(fontSize: 13)),
                  ),
                  if ((bubble.hasFailed ? onRetry : onRegenerate) != null)
                    TextButton.icon(
                      onPressed: bubble.hasFailed ? onRetry : onRegenerate,
                      style: TextButton.styleFrom(
                        foregroundColor: bubble.hasFailed
                            ? Theme.of(context).colorScheme.error
                            : textColor.withValues(alpha: 0.78),
                        minimumSize: const Size(48, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        tapTargetSize: MaterialTapTargetSize.padded,
                      ),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: Text(
                        bubble.hasFailed ? 'Retry' : 'Regenerate',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: bubble.hasFailed
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  static String _stripThinkBlocks(String raw) {
    return raw
        .replaceAll(RegExp(r'<think>[\s\S]*?</think>', caseSensitive: false), '')
        .replaceAll(RegExp(r'<think>[\s\S]*$', caseSensitive: false), '')
        .trim();
  }
}

class _MarkdownMessageBody extends StatelessWidget {
  final String text;
  final Color textColor;
  final bool isDark;

  const _MarkdownMessageBody({
    required this.text,
    required this.textColor,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final segments = _splitCodeFences(text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < segments.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          if (segments[i].isCode)
            _CodeBlockCard(
              language: segments[i].language,
              code: segments[i].content,
              isDark: isDark,
            )
          else
            SelectableText.rich(
              TextSpan(
                style: TextStyle(
                  color: textColor,
                  fontSize: 15.5,
                  height: 1.48,
                ),
                children: _parseInlineSpans(
                  segments[i].content,
                  textColor: textColor,
                  isDark: isDark,
                ),
              ),
            ),
        ],
      ],
    );
  }

  List<({bool isCode, String language, String content})> _splitCodeFences(
    String input,
  ) {
    final result = <({bool isCode, String language, String content})>[];
    final fence = RegExp(r'```([a-zA-Z0-9_+-]*)\n?([\s\S]*?)```');
    var cursor = 0;
    for (final m in fence.allMatches(input)) {
      if (m.start > cursor) {
        final prose = input.substring(cursor, m.start).trim();
        if (prose.isNotEmpty) {
          result.add((isCode: false, language: '', content: prose));
        }
      }
      final lang = (m.group(1) ?? '').trim();
      final code = (m.group(2) ?? '').trimRight();
      result.add((isCode: true, language: lang, content: code));
      cursor = m.end;
    }
    if (cursor < input.length) {
      final tail = input.substring(cursor).trim();
      if (tail.isNotEmpty) {
        result.add((isCode: false, language: '', content: tail));
      }
    }
    if (result.isEmpty) {
      result.add((isCode: false, language: '', content: input));
    }
    return result;
  }

  List<InlineSpan> _parseInlineSpans(
    String prose, {
    required Color textColor,
    required bool isDark,
  }) {
    final normalized = prose
        .replaceAll(RegExp(r'^#{1,6}\s+', multiLine: true), '')
        .replaceAll(RegExp(r'^[\-\*]\s+', multiLine: true), '• ');

    final spans = <InlineSpan>[];
    final pattern = RegExp(r'(\*\*[^*]+\*\*|`[^`]+`|\*[^*\n]+\*)');
    var cursor = 0;
    for (final m in pattern.allMatches(normalized)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: normalized.substring(cursor, m.start)));
      }
      final token = m.group(0)!;
      if (token.startsWith('**') && token.endsWith('**')) {
        spans.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        );
      } else if (token.startsWith('`') && token.endsWith('`')) {
        spans.add(
          TextSpan(
            text: ' ${token.substring(1, token.length - 1)} ',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 13.5,
              backgroundColor: isDark
                  ? Colors.white.withValues(alpha: 0.1)
                  : Colors.black.withValues(alpha: 0.07),
            ),
          ),
        );
      } else if (token.startsWith('*') && token.endsWith('*')) {
        spans.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: const TextStyle(fontStyle: FontStyle.italic),
          ),
        );
      }
      cursor = m.end;
    }
    if (cursor < normalized.length) {
      spans.add(TextSpan(text: normalized.substring(cursor)));
    }
    return spans;
  }
}

class _CodeBlockCard extends StatelessWidget {
  final String language;
  final String code;
  final bool isDark;

  const _CodeBlockCard({
    required this.language,
    required this.code,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? const Color(0xFF0E1117) : const Color(0xFFF1F3F8);
    final headerBg = isDark ? const Color(0xFF181D27) : const Color(0xFFE3E7F0);
    final fg = isDark ? const Color(0xFFE6EDF3) : const Color(0xFF1F2328);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.12),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: headerBg,
            padding: const EdgeInsets.only(left: 12, right: 4),
            child: Row(
              children: [
                Text(
                  language.isEmpty ? 'code' : language,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: fg.withValues(alpha: 0.75),
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: code));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Code copied'),
                        duration: Duration(seconds: 1),
                      ),
                    );
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: fg.withValues(alpha: 0.85),
                    minimumSize: const Size(48, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(Icons.copy_rounded, size: 14),
                  label: const Text('Copy', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(12),
            child: SelectableText(
              code,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                height: 1.45,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
