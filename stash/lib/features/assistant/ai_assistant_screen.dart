import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:uuid/uuid.dart';
import '../../core/models/collection.dart';
import '../../core/models/resource.dart';
import '../../core/providers/admin_provider.dart';
import '../../core/providers/app_providers.dart';
import '../../core/services/ai_assistant_service.dart';
import '../../core/services/link_intake.dart';
import '../../core/services/link_parser.dart';
import '../../core/services/supabase_service.dart';
import '../../core/services/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/resource_components.dart';
import '../../core/theme/stash_art.dart';
import '../add/item_actions.dart';

class ChatMessage {
  final String text;
  final bool isUser;
  final List<ResourceModel> attachedResources;
  final AiActionProposal? proposal;
  final DateTime timestamp;

  ChatMessage({
    required this.text,
    required this.isUser,
    this.attachedResources = const [],
    this.proposal,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

/// Kept while the app is open, so leaving the chat does not clear it.
final chatHistoryProvider = Provider((_) => <ChatMessage>[]);

class AiAssistantScreen extends ConsumerStatefulWidget {
  const AiAssistantScreen({super.key});

  @override
  ConsumerState<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends ConsumerState<AiAssistantScreen> {
  final _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  List<ChatMessage> get _messages => ref.read(chatHistoryProvider);
  bool _isThinking = false;
  bool _checkingLinks = false;

  AiToolRegistry get _tools => AiToolRegistry(
        getResources: () => ref.read(resourcesProvider),
        getCollections: () => ref.read(collectionsProvider),
        linkResourceToCollection: (rid, cid) =>
            ref.read(resourcesProvider.notifier).moveToCollection(rid, cid),
        deleteResource: (rid) =>
            ref.read(resourcesProvider.notifier).deleteResource(rid),
        createCollection: (name) => ref
            .read(collectionsProvider.notifier)
            .addCollection(CollectionModel(
              id: const Uuid().v4(),
              name: name,
              emoji: 'icon_0',
              colorIndex: ref.read(collectionsProvider).length,
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
            )),
      );

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage([String? predefinedText]) async {
    final query = predefinedText ?? _textController.text.trim();
    if (query.isEmpty || _isThinking) return;
    if (predefinedText == null) _textController.clear();

    final links = extractUrls(query);
    // "find github.com links" is a question; "https://..." is a link to save.
    final saving = links.isNotEmpty &&
        (query.contains('://') || !AiToolRegistry.isQuestion(query));
    setState(() {
      _messages.add(ChatMessage(text: query, isUser: true));
      _isThinking = true;
      _checkingLinks = saving;
    });
    _scrollToBottom();

    ChatMessage reply;
    try {
      reply = saving ? await _saveLinks(query) : await _answer(query);
    } catch (_) {
      reply = ChatMessage(
          text: 'Something went wrong there. Please try again.', isUser: false);
    }
    if (!mounted) return;
    setState(() {
      _isThinking = false;
      _messages.add(reply);
    });
    _scrollToBottom();
  }

  Box<dynamic> get _app => Hive.box<dynamic>('app');

  /// Clear requests are answered on the phone: instant, free and offline.
  /// Everything else goes to the AI, once the user has agreed to that.
  Future<ChatMessage> _answer(String query) async {
    final local = await _tools.processQuery(query);
    final offlineReply = ChatMessage(
      text: local.message,
      isUser: false,
      attachedResources: local.matchingResources,
      proposal: local.proposal,
    );
    if (local.understood ||
        !ref.read(appConfigProvider).smartAnswers ||
        !SupabaseService.instance.isAuthenticated) {
      return offlineReply;
    }
    if (_app.get('aiAllowed') != true) {
      return ChatMessage(
        text: local.message,
        isUser: false,
        attachedResources: local.matchingResources,
        proposal: AiActionProposal(
          id: 'allow_ai',
          description: 'Ask the AI instead?',
          details: 'Your question and the titles, tags and notes of related '
              'items are sent to Groq, an AI company, to write the answer. '
              'You can turn this off in your profile.',
          actionType: 'allow_ai',
          targetResourceIds: const [],
          parameters: {'query': query},
        ),
      );
    }
    try {
      return await _askAi();
    } on AssistantUnavailable catch (e) {
      final why = switch (e.code) {
        'ai_busy' => 'The AI is busy right now. Try again in a minute.',
        'daily_limit' => 'You reached the AI limit for today.',
        'no_connection' => 'I could not reach the AI.',
        'ai_not_set_up' ||
        'ai_key_rejected' =>
          'The AI is not set up correctly yet.',
        _ => 'The AI could not answer that.',
      };
      return ChatMessage(
        text: '$why\n\n${local.message}',
        isUser: false,
        attachedResources: local.matchingResources,
        proposal: local.proposal,
      );
    }
  }

  Future<ChatMessage> _askAi() async {
    // The AI reads the cloud copy, so send the newest changes first.
    await ref.read(syncProvider.notifier).sync();
    // End on the question itself: after "Allow" an offline reply follows it.
    final asked =
        _messages.sublist(0, _messages.lastIndexWhere((m) => m.isUser) + 1);
    final recent = asked.length > 6 ? asked.sublist(asked.length - 6) : asked;
    final answer = await SupabaseService.instance.askAssistant([
      for (final m in recent)
        {'role': m.isUser ? 'user' : 'assistant', 'content': m.text},
    ]);

    final byId = {for (final r in ref.read(resourcesProvider)) r.id: r};
    List<String> known(Object? ids) => ids is List
        ? ids.whereType<String>().where(byId.containsKey).toList()
        : const [];
    final shown = known(answer['itemIds']);
    final action = answer['action'];
    AiActionProposal? proposal;
    if (action is Map) {
      final ids = known(action['itemIds']);
      final collection = ref
          .read(collectionsProvider)
          .where((c) => c.id == action['collectionId'])
          .firstOrNull;
      final count = ids.length == 1 ? '1 item' : '${ids.length} items';
      final (description, type, parameters) = switch (action['type']) {
        'move' when ids.isNotEmpty && collection != null => (
            'Move $count to ${collection.name}',
            'reassign_collection',
            {'targetCollectionId': collection.id},
          ),
        'delete' when ids.isNotEmpty => (
            'Delete $count',
            'delete',
            <String, Object>{},
          ),
        'create_collection' when '${action['name']}'.isNotEmpty => (
            'Create the collection ${action['name']}',
            'create_collection',
            {'name': '${action['name']}'},
          ),
        _ => ('', '', <String, Object>{}),
      };
      if (type.isNotEmpty) {
        // Show exactly what would change, whatever the AI chose to list.
        shown.insertAll(0, ids.where((id) => !shown.contains(id)));
        proposal = AiActionProposal(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          description: description,
          actionType: type,
          targetResourceIds: ids,
          parameters: parameters,
        );
      }
    }
    return ChatMessage(
      text: '${answer['message']}',
      isUser: false,
      attachedResources: [for (final id in shown) byId[id]!],
      proposal: proposal,
    );
  }

  Future<void> _apply(AiActionProposal proposal) async {
    if (proposal.actionType == 'allow_ai') {
      await _app.put('aiAllowed', true);
      setState(() {
        proposal.isExecuted = true;
        _isThinking = true;
        _checkingLinks = false;
      });
      _scrollToBottom();
      final reply = await _answer(proposal.parameters['query'] as String);
      if (!mounted) return;
      setState(() {
        _isThinking = false;
        _messages.add(reply);
      });
    } else {
      await _tools.executeProposal(proposal);
      if (!mounted) return;
      setState(() => _messages.add(
          ChatMessage(text: 'Done. ${proposal.description}.', isUser: false)));
    }
    _scrollToBottom();
  }

  Future<ChatMessage> _saveLinks(String text) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final results = await ref.read(linkIntakeProvider).addFromText(text);
    final String summary;
    if (results.length == 1) {
      summary = describeIntake(
          results.single, collectionNameOf(container, results.single.resource));
    } else {
      final added = results.where((r) => r.isNew).length;
      summary = [
        'Saved $added of ${results.length} links.',
        for (final r in results)
          if (r.outcome != IntakeOutcome.saved)
            '${Uri.parse(r.url).host}: ${describeIntake(r, collectionNameOf(container, r.resource))}',
      ].join('\n');
    }
    return ChatMessage(
      text: summary,
      isUser: false,
      attachedResources: results.map((r) => r.resource).nonNulls.toList(),
    );
  }

  static const _suggestions = [
    ('Latest saves', CupertinoIcons.clock),
    ('Show GitHub links', CupertinoIcons.chevron_left_slash_chevron_right),
    ('Saved this week', CupertinoIcons.calendar),
    ('Sort my inbox', CupertinoIcons.tray),
    ('Help', CupertinoIcons.question_circle),
  ];

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final side = AppLayout.side(context, max: AppLayout.maxReading);
    final started = _messages.isNotEmpty;
    // Sits above the floating nav, which hides while typing.
    final typing = View.of(context).viewInsets.bottom > 0;
    // Older messages show live items, so rebuild when either changes.
    ref
      ..watch(resourcesProvider)
      ..watch(collectionsProvider);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(side, 12, side, 16),
              child: const ScreenTitle(title: 'Assistant').entrance(context),
            ),
            Expanded(
              child: started
                  ? ListView.separated(
                      controller: _scrollController,
                      padding: EdgeInsets.fromLTRB(side, 8, side, 16),
                      physics: const BouncingScrollPhysics(),
                      itemCount: _messages.length + (_isThinking ? 1 : 0),
                      separatorBuilder: (_, __) => const SizedBox(height: 20),
                      itemBuilder: (_, i) => i == _messages.length
                          ? _Thinking(
                              label: _checkingLinks
                                  ? 'Checking the link'
                                  : 'Searching your vault')
                          : _buildMessage(_messages[i])
                              .entrance(context, replay: _messages[i]),
                    )
                  : _buildIntro(side).entrance(context, index: 1),
            ),
            if (started)
              ChipRow(
                side: side,
                children: [
                  for (final (text, icon) in _suggestions)
                    AppChip(
                      label: text,
                      icon: icon,
                      onTap: () => _sendMessage(text),
                    ),
                ],
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(side, 12, side, typing ? 12 : 92),
              child: Row(
                children: [
                  Expanded(
                    child: AppField(
                      controller: _textController,
                      placeholder: 'Paste a link or ask',
                      fill: AppColors.surface,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  RoundIconButton(
                    icon: CupertinoIcons.arrow_up,
                    label: 'Send',
                    size: 54,
                    background: AppColors.ink,
                    foreground: Colors.white,
                    onTap: _sendMessage,
                  ),
                ],
              ),
            ).entrance(context, index: 3),
          ],
        ),
      ),
    );
  }

  Widget _buildIntro(double side) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: side),
      child: Container(
        width: double.infinity,
        clipBehavior: Clip.antiAlias, // cards fall from above the panel
        decoration: BoxDecoration(
          color: AppColors.lime,
          borderRadius: BorderRadius.circular(AppRadius.panel),
        ),
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Shrinks on shorter phones rather than disappearing.
                    if (box.maxHeight > 420) ...[
                      Center(
                        child: SizedBox(
                          height: (box.maxHeight - 330).clamp(110, 236),
                          child: const FittedBox(child: StashArt()),
                        ),
                      ),
                      const SizedBox(height: 28),
                    ],
                    Text('Send a link,\nor just ask.', style: AppText.display),
                    const SizedBox(height: 12),
                    Text(
                      'Paste links and I check, file and save them. Or ask about anything you saved.',
                      style: AppText.body.copyWith(
                        color: AppColors.ink.withValues(alpha: 0.75),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (text, icon) in _suggestions)
                          AppChip(
                            label: text,
                            icon: icon,
                            background: const Color(0x8CFFFFFF),
                            onTap: () => _sendMessage(text),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMessage(ChatMessage msg) {
    if (msg.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: FractionallySizedBox(
          widthFactor: 0.82,
          alignment: Alignment.centerRight,
          child: Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.ink,
                borderRadius: BorderRadius.circular(AppRadius.card)
                    .copyWith(bottomRight: const Radius.circular(6)),
              ),
              child: Text(
                msg.text,
                style: AppText.body.copyWith(color: Colors.white),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(msg.text, style: AppText.body),
        if (msg.attachedResources.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final res in msg.attachedResources) _buildResult(res),
        ],
        // Changes only run after the user confirms them here.
        if (msg.proposal != null && !msg.proposal!.isExecuted) ...[
          const SizedBox(height: 12),
          _buildProposal(msg.proposal!),
        ],
      ],
    );
  }

  Widget _buildResult(ResourceModel saved) {
    // Read again so edits and moves show up in older messages.
    final res =
        ref.read(resourcesProvider).where((r) => r.id == saved.id).firstOrNull;
    if (res == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text('${saved.title} (deleted)', style: AppText.label),
      );
    }
    final collection = ref
        .read(collectionsProvider)
        .where((c) => c.id == res.collectionId)
        .firstOrNull;
    return ResourceTile(
      resource: res,
      subtitle: [
        sourceLabel(res.source),
        if (collection != null) collection.name,
      ].join('  ·  '),
      trailing: ItemMenuButton(item: res),
    );
  }

  Widget _buildProposal(AiActionProposal proposal) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (proposal.actionType != 'allow_ai') ...[
            Text('Suggested change', style: AppText.label),
            const SizedBox(height: 4),
          ],
          Text(proposal.description, style: AppText.heading),
          if (proposal.details.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(proposal.details, style: AppText.label),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: proposal.actionType == 'allow_ai' ? 'Allow' : 'Apply',
                  height: 48,
                  style: AppButtonStyle.lime,
                  onTap: () => _apply(proposal),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AppButton(
                  label:
                      proposal.actionType == 'allow_ai' ? 'Not now' : 'Dismiss',
                  height: 48,
                  style: AppButtonStyle.soft,
                  onTap: () => setState(() => proposal.isExecuted = true),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Thinking extends StatelessWidget {
  final String label;
  const _Thinking({required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const CupertinoActivityIndicator(radius: 8, color: AppColors.ink),
        const SizedBox(width: 10),
        Text(label, style: AppText.label),
      ],
    );
  }
}
