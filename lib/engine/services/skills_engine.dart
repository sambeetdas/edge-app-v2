import '../models/chat_models.dart';
import 'chat_engine.dart';

class SkillsEngine {
  final ChatEngine _chatEngine;

  SkillsEngine(this._chatEngine);

  static const List<SkillDefinition> builtInSkills = [
    SkillDefinition(
      id: 'summarizer',
      name: 'Summarizer',
      description: 'Condense long text into key points',
      icon: '📋',
      category: 'Writing',
      inputPlaceholder: 'Paste the text you want to summarize...',
      systemPrompt:
          'You are an expert summarizer. Read the provided text carefully and produce a clear, concise summary that captures the main points and key takeaways. Use bullet points for clarity. Keep the summary to about 20-30% of the original length.',
    ),
    SkillDefinition(
      id: 'translator',
      name: 'Translator',
      description: 'Translate text between languages',
      icon: '🌐',
      category: 'Language',
      inputPlaceholder:
          'Enter text to translate...\n\nTip: Specify the target language, e.g. "Translate to Spanish: Hello world"',
      systemPrompt:
          'You are a professional translator. Translate the given text accurately while preserving tone, context, and nuances. If the target language is not specified, translate to English.',
    ),
    SkillDefinition(
      id: 'code_explainer',
      name: 'Code Explainer',
      description: 'Snap a photo or paste code to explain it simply',
      icon: '💻',
      category: 'Development',
      inputPlaceholder:
          'Take a photo of code, or paste code / ask a specific question about it...',
      systemPrompt:
          'You are a patient programming teacher. Explain the provided code '
          '(whether pasted or extracted via OCR from a photo/screenshot—silently infer minor OCR typos or spacing glitches) '
          'in simple, clear language. Summarize what it does overall, then break down each important part step by step.',
    ),
    SkillDefinition(
      id: 'writing_assistant',
      name: 'Writing & Grammar',
      description: 'Fix grammar, spelling, clarity, and tone in one pass',
      icon: '✏️',
      category: 'Writing',
      inputPlaceholder: 'Paste your text to polish and fix grammar...',
      systemPrompt:
          'You are a professional editor and grammar expert. Fix all grammar, '
          'spelling, and punctuation errors while improving clarity, flow, and '
          'tone without changing the original meaning. Provide the polished text first, '
          'followed by a brief bullet list of key fixes if helpful.',
    ),
  ];

  SkillDefinition? getBuiltInById(String id) {
    for (final s in builtInSkills) {
      if (s.id == id) return s;
    }
    return null;
  }

  Stream<String> executeSkill({
    required SkillDefinition skill,
    required String userInput,
    int? maxTokens,
  }) {
    final request = ChatRequest(
      systemPrompt: skill.systemPrompt,
      messages: [ChatMessage(role: ChatRole.user, content: userInput)],
      maxTokens: maxTokens ?? (skill.isBuiltIn ? 512 : 1024),
    );
    return _chatEngine.generateStream(request);
  }
}
