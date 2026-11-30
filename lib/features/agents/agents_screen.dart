import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/utils/formatters.dart';
import '../../data/services/agent_service.dart';
import '../../providers/app_providers.dart';

class AgentsScreen extends ConsumerStatefulWidget {
  const AgentsScreen({super.key});

  @override
  ConsumerState<AgentsScreen> createState() => _AgentsScreenState();
}

class _AgentsScreenState extends ConsumerState<AgentsScreen> {
  final _dispatchCtrl = TextEditingController();
  List<AgentDefinition> _customAgents = [];
  String _selectedCategory = 'All';
  bool _isListening = false;

  @override
  void initState() {
    super.initState();
    _loadCustom();
  }

  @override
  void dispose() {
    if (_isListening) {
      ref.read(voiceServiceProvider).stopListening();
    }
    _dispatchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadCustom() async {
    final custom = await ref.read(agentServiceProvider).getCustomAgents();
    if (!mounted) return;
    setState(() => _customAgents = custom);
  }

  void _smartDispatch([String? overrideText]) {
    final query = (overrideText ?? _dispatchCtrl.text).trim();
    if (query.isEmpty) return;
    final all = [...AgentService.builtInAgents, ..._customAgents];
    final routed = AgentService.routePrompt(query, all);
    final attachKnowledge = RegExp(
      r'\b(doc|pdf|knowledge|contract|policy|uploaded|notes)\b',
      caseSensitive: false,
    ).hasMatch(query);
    _dispatchCtrl.clear();
    FocusScope.of(context).unfocus();
    context.push(
      '/agents/run/${routed.id}',
      extra: {
        'initialInput': query,
        'attachKnowledge': attachKnowledge,
      },
    );
  }

  Future<void> _toggleDispatchVoice() async {
    final voice = ref.read(voiceServiceProvider);
    if (_isListening) {
      await voice.stopListening();
      if (mounted) setState(() => _isListening = false);
      return;
    }
    setState(() => _isListening = true);
    final started = await voice.startListening(
      onResult: (text, isFinal) {
        if (!mounted) return;
        setState(() {
          _dispatchCtrl.text = text;
          if (isFinal) _isListening = false;
        });
        if (isFinal && text.trim().isNotEmpty) {
          _smartDispatch(text);
        }
      },
    );
    if (!started && mounted) {
      setState(() => _isListening = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Offline speech recognition is unavailable on this device.'),
        ),
      );
    }
  }

  Future<void> _deleteCustom(AgentDefinition agent) async {
    await ref.read(agentServiceProvider).deleteCustomAgent(agent.id);
    _loadCustom();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(dataRefreshProvider, (_, __) => _loadCustom());
    final theme = Theme.of(context);
    final all = [...AgentService.builtInAgents, ..._customAgents];
    final categories = ['All', ...{for (final a in all) a.category}];
    final filtered = _selectedCategory == 'All'
        ? all
        : all.where((a) => a.category == _selectedCategory).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Agents'),
        actions: [
          IconButton(
            tooltip: 'Recent Agent Runs',
            icon: const Icon(Icons.history_rounded),
            onPressed: _showRecentRuns,
          ),
          IconButton(
            tooltip: 'Create Custom Agent',
            icon: const Icon(Icons.add_circle_outline_rounded),
            onPressed: () async {
              await context.push('/agents/create');
              _loadCustom();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _dispatchCtrl,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _smartDispatch(),
              decoration: InputDecoration(
                hintText: 'Ask or speak anything (auto-picks Agent)…',
                prefixIcon: const Icon(Icons.auto_awesome_rounded, size: 20),
                isDense: true,
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: _isListening ? 'Stop listening' : 'Speak task',
                      icon: Icon(
                        _isListening
                            ? Icons.mic_rounded
                            : Icons.mic_none_rounded,
                        color: _isListening ? theme.colorScheme.error : null,
                      ),
                      onPressed: _toggleDispatchVoice,
                    ),
                    IconButton(
                      tooltip: 'Auto-route to Agent',
                      icon: const Icon(Icons.arrow_forward_rounded),
                      onPressed: () => _smartDispatch(),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: categories.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final cat = categories[i];
                return ChoiceChip(
                  label: Text(cat),
                  selected: _selectedCategory == cat,
                  onSelected: (_) => setState(() => _selectedCategory = cat),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.88,
              ),
              itemCount: filtered.length,
              itemBuilder: (_, i) {
                final agent = filtered[i];
                return Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => context.push('/agents/run/${agent.id}'),
                    onLongPress: agent.isBuiltIn
                        ? null
                        : () => _confirmDelete(agent),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primaryContainer
                                      .withValues(alpha: 0.7),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  agent.icon,
                                  style: const TextStyle(fontSize: 21),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primaryContainer,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  agent.category,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: theme.colorScheme.onPrimaryContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            agent.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Expanded(
                            child: Text(
                              agent.description,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          if (agent.nextAgentId != null ||
                              agent.tools.any((t) => t != AgentTool.llm))
                            Row(
                              children: [
                                Icon(
                                  agent.nextAgentId != null
                                      ? Icons.hub_outlined
                                      : Icons.bolt_rounded,
                                  size: 13,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    agent.nextAgentId != null
                                        ? 'A2A Chained'
                                        : agent.tools
                                            .where((t) => t != AgentTool.llm)
                                            .map((t) => t.label)
                                            .join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: theme.colorScheme.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await context.push('/agents/create');
          _loadCustom();
        },
        icon: const Icon(Icons.add),
        label: const Text('New Agent'),
      ),
    );
  }

  Future<void> _showRecentRuns() async {
    final svc = ref.read(agentServiceProvider);
    final runs = await svc.getRecentRuns();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.65,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                child: Row(
                  children: [
                    const Icon(Icons.history_rounded),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Recent Agent Runs (${runs.length})',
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
              ),
              const Divider(height: 1),
              Expanded(
                child: runs.isEmpty
                    ? const Center(
                        child: Text('No agent runs yet. Run an agent to see history.'),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: runs.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final run = runs[i];
                          return Card(
                            child: ListTile(
                              leading: const Icon(Icons.smart_toy_outlined),
                              title: Text(
                                run.title,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                Formatters.formatRelativeDate(run.createdAt),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () async {
                                final msgs = await svc.getRunMessages(run.id);
                                if (!ctx.mounted) return;
                                showDialog<void>(
                                  context: ctx,
                                  builder: (dCtx) => AlertDialog(
                                    title: Text(run.title),
                                    content: SizedBox(
                                      width: double.maxFinite,
                                      child: ListView.separated(
                                        shrinkWrap: true,
                                        itemCount: msgs.length,
                                        separatorBuilder: (_, __) =>
                                            const Divider(height: 16),
                                        itemBuilder: (_, idx) {
                                          final m = msgs[idx];
                                          return Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '${m.fromAgent} → ${m.toAgent}',
                                                style: Theme.of(dCtx)
                                                    .textTheme
                                                    .labelMedium
                                                    ?.copyWith(
                                                      fontWeight: FontWeight.w700,
                                                      color: Theme.of(dCtx)
                                                          .colorScheme
                                                          .primary,
                                                    ),
                                              ),
                                              const SizedBox(height: 4),
                                              SelectableText(m.content),
                                            ],
                                          );
                                        },
                                      ),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(dCtx),
                                        child: const Text('Close'),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(AgentDefinition agent) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${agent.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _deleteCustom(agent);
    }
  }
}
