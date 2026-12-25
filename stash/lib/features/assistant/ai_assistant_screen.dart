import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:latlong2/latlong.dart';
import 'package:uuid/uuid.dart';
import '../../core/models/collection.dart';
import '../../core/models/resource.dart';
import '../../core/providers/admin_provider.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/explore_provider.dart';
import '../../core/providers/places_provider.dart';
import '../../core/services/ai_assistant_service.dart';
import '../../core/services/city_places.dart';
import '../../core/services/day_plan.dart';
import '../../core/services/haptics.dart';
import '../../core/services/link_intake.dart';
import '../../core/services/link_parser.dart';
import '../../core/services/map_spots.dart';
import '../../core/services/place_finder.dart';
import '../../core/services/reel_places.dart';
import '../../core/services/supabase_service.dart';
import '../../core/services/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/resource_components.dart';
import '../../core/theme/stash_art.dart';
import '../add/item_actions.dart';
import '../explore/post_places_sheet.dart';
import 'plan_card.dart';

class ChatMessage {
  final String text;
  final bool isUser;
  final List<ResourceModel> attachedResources;
  final AiActionProposal? proposal;
  final DayPlan? plan;
  final DateTime timestamp;

  ChatMessage({
    required this.text,
    required this.isUser,
    this.attachedResources = const [],
    this.proposal,
    this.plan,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

/// Kept while the app is open, so leaving the chat does not clear it.
final chatHistoryProvider = Provider((_) => <ChatMessage>[]);

/// A question another page wants asked in the chat.
final chatAskProvider = StateProvider<String?>((_) => null);

class AiAssistantScreen extends ConsumerStatefulWidget {
  /// Space kept free under the text box.
  final double below;
  const AiAssistantScreen({super.key, this.below = 12});

  @override
  ConsumerState<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends ConsumerState<AiAssistantScreen> {
  final _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  List<ChatMessage> get _messages => ref.read(chatHistoryProvider);
  bool _isThinking = false;
  bool _checkingLinks = false;
  bool _planning = false;

  /// Waiting to hear which city to plan this in.
  String? _planNeedsCity;

  /// The city planned last, for "and on Sunday?".
  String? _planCity;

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

  final _newest = GlobalKey();

  @override
  void initState() {
    super.initState();
    ref.listenManual(chatAskProvider, (_, question) {
      if (question == null) return;
      // After this frame: the page may only just be opening.
      Future.microtask(() {
        if (!mounted) return;
        ref.read(chatAskProvider.notifier).state = null;
        _sendMessage(question);
      });
    }, fireImmediately: true);
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        // The list is built upwards from the newest message, so 0 shows its
        // end. One taller than the screen is shown from its beginning.
        final tall = _newest.currentContext?.size?.height ?? 0;
        final room = _scrollController.position.viewportDimension;
        _scrollController.animateTo(
          (tall + 24 - room).clamp(0, double.infinity),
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
      _planning = _planNeedsCity != null ||
          PlanRequest.parse(query, DateTime.now()) != null;
    });
    _scrollToBottom();

    ChatMessage reply;
    try {
      reply = saving ? await _saveLinks(query) : await _answer(query);
    } catch (e) {
      debugPrint('[Assistant] $e');
      reply = ChatMessage(
          text: 'Something went wrong there. Please try again.', isUser: false);
    }
    if (!mounted) return;
    setState(() {
      _isThinking = false;
      _messages.add(reply);
    });
    Haptics.tick();
    _scrollToBottom();
  }

  Box<dynamic> get _app => Hive.box<dynamic>('app');

  /// Clear requests are answered on the phone: instant, free and offline.
  /// Everything else goes to the AI, once the user has agreed to that.
  Future<ChatMessage> _answer(String query) async {
    final now = DateTime.now();
    final waiting = _planNeedsCity;
    _planNeedsCity = null;
    final asked = PlanRequest.parse(query, now) ??
        (waiting != null && query.split(' ').length < 4
            ? PlanRequest.parse('$waiting in ${cityName(query)}', now)
            : null);
    if (asked != null) return _planDay(query, asked, now);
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

  /// Made on the phone. Saved places come first; the map fills what is open.
  Future<ChatMessage> _planDay(
      String query, PlanRequest asked, DateTime now) async {
    ChatMessage say(String text) => ChatMessage(text: text, isUser: false);
    final spots =
        buildSpots(ref.read(resourcesProvider), ref.read(placesProvider))
            .where(canVisit)
            .toList();
    // "I'm free Saturday" right after talking about Hyderabad means there.
    var where = asked.city ?? (asked.here ? null : _planCity);

    ChatMessage askCity([String before = '']) {
      _planNeedsCity = query;
      final cities = {
        for (final s in spots)
          if ((s.place?.city ?? cityIn(s.name)) case final city?) city,
      }.take(4);
      return say([
        if (before.isNotEmpty) before,
        'Which city should I plan it in?',
        if (cities.isNotEmpty) 'You saved places in ${cities.join(', ')}.',
      ].join(' '));
    }

    // Only decides where to start when a city is known, so do not wait long.
    Future<(double, double)?> locate() async => ref.read(locateProvider)();
    final here = await locate().timeout(
        Duration(seconds: where == null ? 12 : 2),
        onTimeout: () => null);
    final me = here == null ? null : LatLng(here.$1, here.$2);

    City? city;
    var offline = false;
    try {
      if (where != null) {
        city = await ref.read(findCityProvider)(where);
      } else if (me != null) {
        city = City('', '', me.latitude, me.longitude);
        final named = await ref
            .read(cityPlacesProvider)
            .cityAt(me.latitude, me.longitude);
        where = named?.name;
        city = City(where ?? '', '', me.latitude, me.longitude);
      }
    } catch (_) {
      offline = true; // the city written on each saved place is enough
    }
    if (where == null && city == null) return askCity();

    final centre = city == null ? null : LatLng(city.latitude, city.longitude);
    final near = spots
        .where((s) =>
            centre != null && s.distanceFrom(centre)! < 40000 ||
            where != null &&
                (s.place?.city.toLowerCase() == where.toLowerCase() ||
                    s.name.toLowerCase().contains(where.toLowerCase())))
        .toList();
    if (city == null && !offline && near.isEmpty) {
      return askCity('I could not find $where on the map.');
    }
    _planCity = where;

    // Somewhere new first; places already visited only if nothing else is left.
    final fresh = near.where((s) => s.place?.isVisited != true).toList();
    final pool = fresh.isEmpty ? near : fresh;
    final isHere = me != null &&
        (centre == null
            ? pool.any((s) => s.distanceFrom(me)! < 40000)
            : const Distance()(me, centre) < 40000);
    final start = isHere ? me : centre;
    var stops = planStops(pool, asked.slots, start: start);
    final mine = stops.length;
    if (mine < 3 && mine < asked.slots.length && city != null) {
      try {
        final known = await ref.read(cityStoreProvider).sights(city);
        final visited = {
          for (final p in ref.read(placesProvider))
            if (p.isVisited) p.id
        };
        stops = planStops(
          pool,
          asked.slots,
          start: start,
          extra: suggestions(
              known.where((p) => !visited.contains(p.id)).toList(), near),
        );
      } catch (_) {
        offline = true;
      }
    }
    final place = where ?? 'your area';
    if (stops.isEmpty) {
      return say(offline
          ? 'I could not reach the map. Check your internet and ask me again.'
          : 'The map has too little in $place to plan a day. Try a bigger city nearby.');
    }
    final day = asked.dayName(now);
    final left = near.isEmpty ? 0 : pool.length - mine;
    final added = stops.length - mine;
    return ChatMessage(
      isUser: false,
      text: [
        if (mine == 0)
          'You have no saved places in $place yet, so I picked well-known sights.'
        else if (added > 0)
          'I started with the ${mine == 1 ? 'place' : '$mine places'} you saved and added well-known sights.'
        else
          'Here is a day from places you saved, each one close to the last.',
        if (left > 0 && added == 0) '$left more did not fit.',
        'Check opening hours before you go.',
      ].join(' '),
      plan: DayPlan(
        where == null ? '$day near you' : '$day in $where',
        withMeals(stops, asked.slots),
        left: left,
        fromHere: isHere,
      ),
    );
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
    if (proposal.actionType == 'places') {
      showPostPlaces(context, proposal.parameters['item'] as ResourceModel);
      return;
    }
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
    final items = results.map((r) => r.resource).nonNulls.toList();
    final listing = items.where((r) => placesInPost(r) != null).firstOrNull;
    return ChatMessage(
      text: summary,
      isUser: false,
      attachedResources: items,
      proposal: listing == null
          ? null
          : AiActionProposal(
              id: listing.id,
              description:
                  'This post lists ${placesInPost(listing)!.length} places',
              details: 'See them on a map and save the ones you like.',
              actionType: 'places',
              targetResourceIds: const [],
              parameters: {'item': listing},
            ),
    );
  }

  static const _suggestions = [
    ('Plan my day', CupertinoIcons.map),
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
    final shown = _messages.length + (_isThinking ? 1 : 0);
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
                  // Built from the bottom up, so the newest message stays in
                  // view when the keyboard opens or the text box grows. A short
                  // chat still starts at the top.
                  ? Align(
                      alignment: Alignment.topCenter,
                      child: ListView.separated(
                        controller: _scrollController,
                        reverse: true,
                        shrinkWrap: true,
                        padding: EdgeInsets.fromLTRB(side, 8, side, 16),
                        physics: const BouncingScrollPhysics(),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: shown,
                        separatorBuilder: (_, __) => const SizedBox(height: 20),
                        itemBuilder: (_, fromEnd) {
                          final i = shown - 1 - fromEnd;
                          return i == _messages.length
                              ? _Thinking(
                                  label: _checkingLinks
                                      ? 'Checking the link'
                                      : _planning
                                          ? 'Planning your day'
                                          : 'Searching your vault')
                              : KeyedSubtree(
                                  key: fromEnd == 0 ? _newest : null,
                                  child: _buildMessage(_messages[i]),
                                ).entrance(context, replay: _messages[i]);
                        },
                      ),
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
            AnimatedPadding(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              padding: EdgeInsets.fromLTRB(side, 12, side, widget.below),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: AppField(
                      controller: _textController,
                      placeholder: 'Paste a link or ask',
                      fill: AppColors.surface,
                      maxLines: 4,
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
                    feel: Haptics.tap,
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
        if (msg.plan case final plan?) ...[
          const SizedBox(height: 12),
          PlanCard(plan),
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
          if (!const {'allow_ai', 'places'}.contains(proposal.actionType)) ...[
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
                  label: switch (proposal.actionType) {
                    'allow_ai' => 'Allow',
                    'places' => 'See places',
                    _ => 'Apply',
                  },
                  height: 48,
                  style: AppButtonStyle.lime,
                  onTap: () => _apply(proposal),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AppButton(
                  label:
                      const {'allow_ai', 'places'}.contains(proposal.actionType)
                          ? 'Not now'
                          : 'Dismiss',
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
