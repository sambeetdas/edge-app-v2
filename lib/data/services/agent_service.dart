import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../../engine/services/skills_engine.dart';

enum AgentTool {
  llm('AI Reasoning'),
  rag('Knowledge RAG'),
  ocr('Scan OCR'),
  email('Email Draft'),
  whatsapp('WhatsApp Draft'),
  reminder('Local Reminder'),
  calendar('Calendar Event'),
  contact('Save Contact');

  final String label;
  const AgentTool(this.label);

  static List<AgentTool> parseList(String raw) {
    if (raw.trim().isEmpty) return const [AgentTool.llm];
    final items = raw
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .map((name) {
          for (final t in AgentTool.values) {
            if (t.name == name) return t;
          }
          return null;
        })
        .whereType<AgentTool>()
        .toList();
    return items.isEmpty ? const [AgentTool.llm] : items;
  }

  static String encodeList(List<AgentTool> tools) =>
      tools.map((t) => t.name).join(',');
}

class AgentDefinition {
  final String id;
  final String name;
  final String description;
  final String icon;
  final String category;
  final String systemPrompt;
  final String inputPlaceholder;
  final List<AgentTool> tools;
  final String? nextAgentId;
  final bool isBuiltIn;

  const AgentDefinition({
    required this.id,
    required this.name,
    required this.description,
    required this.icon,
    required this.category,
    required this.systemPrompt,
    required this.inputPlaceholder,
    this.tools = const [AgentTool.llm],
    this.nextAgentId,
    this.isBuiltIn = true,
  });

  bool hasTool(AgentTool tool) => tools.contains(tool);
}

class AgentRunRecord {
  final String id;
  final String title;
  final DateTime createdAt;

  const AgentRunRecord({
    required this.id,
    required this.title,
    required this.createdAt,
  });

  factory AgentRunRecord.fromMap(Map<String, Object?> map) {
    return AgentRunRecord(
      id: map['Id'] as String,
      title: map['Title'] as String,
      createdAt: DateTime.parse(map['CreatedAt'] as String),
    );
  }
}

class AgentMessageRecord {
  final String id;
  final String runId;
  final String fromAgent;
  final String toAgent;
  final String content;
  final String? actionType;
  final String? actionPayload;
  final DateTime createdAt;

  const AgentMessageRecord({
    required this.id,
    required this.runId,
    required this.fromAgent,
    required this.toAgent,
    required this.content,
    this.actionType,
    this.actionPayload,
    required this.createdAt,
  });

  factory AgentMessageRecord.fromMap(Map<String, Object?> map) {
    return AgentMessageRecord(
      id: map['Id'] as String,
      runId: map['RunId'] as String,
      fromAgent: map['FromAgent'] as String,
      toAgent: map['ToAgent'] as String,
      content: map['Content'] as String,
      actionType: map['ActionType'] as String?,
      actionPayload: map['ActionPayload'] as String?,
      createdAt: DateTime.parse(map['CreatedAt'] as String),
    );
  }
}

/// Manages predefined Agents (including classic Skills), custom SQLite Agents,
/// and Agent-to-Agent (A2A) message logs.
class AgentService {
  final AppDatabase _db;
  static const _uuid = Uuid();

  AgentService(this._db);

  static final List<AgentDefinition> builtInAgents = [
    const AgentDefinition(
      id: 'scheduled_email',
      name: 'Scheduled Email',
      description: 'Draft an email offline & schedule a 1-tap send reminder',
      icon: '📧',
      category: 'Automation',
      tools: [AgentTool.llm, AgentTool.email],
      inputPlaceholder:
          'Describe the email you want to send (topic, key points, tone)...',
      systemPrompt:
          'You are Edged Email Agent. Draft a clear, polite email using ONLY:\n'
          'SUBJECT: <concise subject>\n'
          'BODY:\n<email body>',
    ),
    const AgentDefinition(
      id: 'scheduled_whatsapp',
      name: 'Scheduled WhatsApp',
      description: 'Draft a WhatsApp message & schedule a 1-tap send alert',
      icon: '💬',
      category: 'Automation',
      tools: [AgentTool.llm, AgentTool.whatsapp],
      inputPlaceholder:
          'What message should I draft for WhatsApp? (e.g. Confirm tomorrow 10 AM call)',
      systemPrompt:
          'You are Edged WhatsApp Agent. Write a concise, natural WhatsApp message '
          'ready to send. Output ONLY the message text with no markdown or quotes.',
    ),
    const AgentDefinition(
      id: 'card_to_email',
      name: 'Card to Email',
      description: 'Photo of any visiting card (multi-language) → pre-filled email',
      icon: '💼',
      category: 'Vision',
      tools: [AgentTool.ocr, AgentTool.llm, AgentTool.email],
      inputPlaceholder:
          'Optional note (e.g. "Nice meeting you at the expo, let\'s connect next week" or leave blank)...',
      systemPrompt:
          'You are Edged Business Card Email Agent. Read the visiting card text '
          '(which may be in any language or script) and any optional user note. '
          'Extract the recipient email address and draft a polite, concise email using ONLY:\n'
          'TO: <email address found on the card, or leave blank if none>\n'
          'SUBJECT: <concise subject>\n'
          'BODY:\n<email body in the language requested by the user, or English by default>',
    ),
    const AgentDefinition(
      id: 'action_reminder',
      name: 'Action & Reminder',
      description: 'Extract tasks from notes & schedule local reminders',
      icon: '⏰',
      category: 'Automation',
      tools: [AgentTool.llm, AgentTool.reminder],
      inputPlaceholder:
          'Paste meeting notes or tasks to turn into a scheduled reminder...',
      systemPrompt:
          'You are Edged Reminder Agent. Extract the single most important action item '
          'in under 12 words on the first line, followed by a brief 1-sentence note.',
    ),
    const AgentDefinition(
      id: 'calendar_event',
      name: 'Calendar Event',
      description: 'Extract event details & open native Calendar pre-filled',
      icon: '📅',
      category: 'Automation',
      tools: [AgentTool.llm, AgentTool.calendar],
      inputPlaceholder:
          'Paste an invite, message, or scanned flyer (e.g. Dentist on 2026-12-05 at 10:30)...',
      systemPrompt:
          'You are Edged Calendar Agent. Extract event details using ONLY these plain-text fields:\n'
          'TITLE: <short event title>\n'
          'DATE: <YYYY-MM-DD HH:MM in 24h format, or leave blank if unknown>\n'
          'LOCATION: <location or blank>\n'
          'NOTES: <concise 1-2 sentence notes>',
    ),
    const AgentDefinition(
      id: 'contact_saver',
      name: 'Save Contact',
      description: 'Extract contact info from text or business cards into Contacts',
      icon: '👤',
      category: 'Automation',
      tools: [AgentTool.llm, AgentTool.contact],
      inputPlaceholder:
          'Paste contact details or send scanned business card text...',
      systemPrompt:
          'You are Edged Contact Agent. Extract contact details using ONLY these plain-text fields:\n'
          'NAME: <full name>\n'
          'PHONE: <phone number or blank>\n'
          'EMAIL: <email address or blank>\n'
          'COMPANY: <company or organization or blank>\n'
          'NOTES: <role or brief note>',
    ),
    const AgentDefinition(
      id: 'daily_briefing',
      name: 'Daily Briefing',
      description: 'Summarize local chats, docs, and due reminders on-device',
      icon: '✨',
      category: 'Automation',
      tools: [AgentTool.llm],
      inputPlaceholder:
          'Optional focus (e.g. Focus on pending deadlines and top docs)...',
      systemPrompt:
          'You are Edged Proactive Assistant. Write a crisp daily briefing with:\n'
          'OVERVIEW:\n<1-2 sentences>\n\n'
          'HIGHLIGHTS:\n• <point>\n\n'
          'NEXT ACTIONS:\n• <action>',
    ),
    // Classic built-in Skills folded into Agents
    for (final s in SkillsEngine.builtInSkills)
      AgentDefinition(
        id: s.id,
        name: s.name,
        description: s.description,
        icon: s.icon,
        category: s.category,
        systemPrompt: s.systemPrompt,
        inputPlaceholder: s.inputPlaceholder,
        tools: s.id == 'code_explainer'
            ? const [AgentTool.ocr, AgentTool.llm]
            : const [AgentTool.llm],
        isBuiltIn: true,
      ),
  ];

  static AgentDefinition? getBuiltInById(String id) {
    for (final a in builtInAgents) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// Fast offline hybrid intent router that picks the best matching Agent
  /// for a natural-language request (typed or spoken).
  static AgentDefinition routePrompt(
    String query,
    List<AgentDefinition> availableAgents,
  ) {
    final q = query.toLowerCase();
    AgentDefinition? find(String id) {
      for (final a in availableAgents) {
        if (a.id == id) return a;
      }
      return getBuiltInById(id);
    }

    if (RegExp(r'\b(visiting card|business card)\b').hasMatch(q) &&
        RegExp(r'\b(email|mail)\b').hasMatch(q)) {
      return find('card_to_email') ?? availableAgents.first;
    }
    if (RegExp(r'\b(calendar|meeting|appointment|event|invite|book)\b')
        .hasMatch(q)) {
      return find('calendar_event') ?? availableAgents.first;
    }
    if (RegExp(r'\b(contact|business card|save number|vcard|phonebook)\b')
        .hasMatch(q)) {
      return find('contact_saver') ?? availableAgents.first;
    }
    if (RegExp(r'\b(whatsapp|wa\b|text him|text her|send message)\b')
        .hasMatch(q)) {
      return find('scheduled_whatsapp') ?? availableAgents.first;
    }
    if (RegExp(r'\b(email|mail|subject|draft mail|reply to)\b').hasMatch(q)) {
      return find('scheduled_email') ?? availableAgents.first;
    }
    if (RegExp(r'\b(remind|reminder|alert me|don.?t forget|todo|due)\b')
        .hasMatch(q)) {
      return find('action_reminder') ?? availableAgents.first;
    }
    if (RegExp(r'\b(briefing|daily summary|overview|what.?s pending)\b')
        .hasMatch(q)) {
      return find('daily_briefing') ?? availableAgents.first;
    }
    if (RegExp(r'\b(code|snippet|function|algorithm|debug|explain code)\b')
        .hasMatch(q)) {
      return find('code_explainer') ?? availableAgents.first;
    }
    if (RegExp(r'\b(translate|translation|in hindi|in spanish|in french|in japanese)\b')
        .hasMatch(q)) {
      return find('translator') ?? availableAgents.first;
    }
    if (RegExp(r'\b(grammar|proofread|rewrite|polish|fix writing)\b')
        .hasMatch(q)) {
      return find('writing_assistant') ?? availableAgents.first;
    }
    return find('summarizer') ?? availableAgents.first;
  }

  Future<List<AgentDefinition>> getCustomAgents() async {
    final db = await _db.database;
    final agentRows = await db.query(
      'CustomAgentEntity',
      orderBy: 'CreatedAt DESC',
    );
    final agents = agentRows
        .map(
          (r) => AgentDefinition(
            id: r['Id'] as String,
            name: r['Name'] as String,
            description: r['Description'] as String,
            icon: r['Icon'] as String,
            category: r['Category'] as String,
            systemPrompt: r['SystemPrompt'] as String,
            inputPlaceholder: r['InputPlaceholder'] as String,
            tools: AgentTool.parseList(r['Tools'] as String? ?? 'llm'),
            nextAgentId: r['NextAgentId'] as String?,
            isBuiltIn: false,
          ),
        )
        .toList();

    // Preserve legacy CustomSkillEntity rows seamlessly as Custom Agents.
    final skillRows = await db.query(
      'CustomSkillEntity',
      orderBy: 'CreatedAt DESC',
    );
    final existingIds = agents.map((a) => a.id).toSet();
    for (final r in skillRows) {
      final id = r['Id'] as String;
      if (existingIds.contains(id)) continue;
      agents.add(
        AgentDefinition(
          id: id,
          name: r['Name'] as String,
          description: r['Description'] as String,
          icon: r['Icon'] as String,
          category: r['Category'] as String,
          systemPrompt: r['SystemPrompt'] as String,
          inputPlaceholder: r['InputPlaceholder'] as String,
          tools: const [AgentTool.llm],
          isBuiltIn: false,
        ),
      );
    }
    return agents;
  }

  Future<AgentDefinition?> getAgentById(String id) async {
    final builtIn = getBuiltInById(id);
    if (builtIn != null) return builtIn;
    final custom = await getCustomAgents();
    for (final a in custom) {
      if (a.id == id) return a;
    }
    return null;
  }

  Future<AgentDefinition> createCustomAgent({
    required String name,
    required String description,
    required String icon,
    required String category,
    required String systemPrompt,
    required String inputPlaceholder,
    required List<AgentTool> tools,
    String? nextAgentId,
  }) async {
    final db = await _db.database;
    final id = _uuid.v4();
    final now = DateTime.now().toUtc().toIso8601String();
    final effectiveTools = tools.isEmpty ? [AgentTool.llm] : tools;

    await db.insert('CustomAgentEntity', {
      'Id': id,
      'Name': name.trim(),
      'Description': description.trim(),
      'Icon': icon.trim().isEmpty ? '🤖' : icon.trim(),
      'Category': category.trim().isEmpty ? 'Custom' : category.trim(),
      'SystemPrompt': systemPrompt.trim(),
      'InputPlaceholder': inputPlaceholder.trim().isEmpty
          ? 'Enter instructions for this agent...'
          : inputPlaceholder.trim(),
      'Tools': AgentTool.encodeList(effectiveTools),
      'NextAgentId': (nextAgentId != null && nextAgentId.isNotEmpty)
          ? nextAgentId
          : null,
      'CreatedAt': now,
    });

    return AgentDefinition(
      id: id,
      name: name.trim(),
      description: description.trim(),
      icon: icon.trim().isEmpty ? '🤖' : icon.trim(),
      category: category.trim().isEmpty ? 'Custom' : category.trim(),
      systemPrompt: systemPrompt.trim(),
      inputPlaceholder: inputPlaceholder.trim().isEmpty
          ? 'Enter instructions for this agent...'
          : inputPlaceholder.trim(),
      tools: effectiveTools,
      nextAgentId: (nextAgentId != null && nextAgentId.isNotEmpty)
          ? nextAgentId
          : null,
      isBuiltIn: false,
    );
  }

  Future<void> deleteCustomAgent(String id) async {
    final db = await _db.database;
    await db.delete('CustomAgentEntity', where: 'Id = ?', whereArgs: [id]);
    await db.delete('CustomSkillEntity', where: 'Id = ?', whereArgs: [id]);
  }

  Future<String> createRun(String title) async {
    final db = await _db.database;
    final id = _uuid.v4();
    await db.insert('AgentRunEntity', {
      'Id': id,
      'Title': title,
      'CreatedAt': DateTime.now().toUtc().toIso8601String(),
    });
    return id;
  }

  Future<void> logAgentMessage({
    required String runId,
    required String fromAgent,
    required String toAgent,
    required String content,
    String? actionType,
    String? actionPayload,
  }) async {
    final db = await _db.database;
    await db.insert('AgentMessageEntity', {
      'Id': _uuid.v4(),
      'RunId': runId,
      'FromAgent': fromAgent,
      'ToAgent': toAgent,
      'Content': content,
      'ActionType': actionType,
      'ActionPayload': actionPayload,
      'CreatedAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<List<AgentRunRecord>> getRecentRuns({int limit = 20}) async {
    final db = await _db.database;
    final rows = await db.query(
      'AgentRunEntity',
      orderBy: 'CreatedAt DESC',
      limit: limit,
    );
    return rows.map(AgentRunRecord.fromMap).toList();
  }

  Future<List<AgentMessageRecord>> getRunMessages(String runId) async {
    final db = await _db.database;
    final rows = await db.query(
      'AgentMessageEntity',
      where: 'RunId = ?',
      whereArgs: [runId],
      orderBy: 'CreatedAt ASC',
    );
    return rows.map(AgentMessageRecord.fromMap).toList();
  }
}
