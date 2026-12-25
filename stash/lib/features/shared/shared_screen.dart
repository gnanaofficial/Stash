import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/providers/places_provider.dart';
import '../../core/providers/shared_provider.dart';
import '../../core/services/haptics.dart';
import '../../core/services/link_intake.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/places_map.dart';
import '../../core/theme/resource_components.dart';
import '../add/item_actions.dart';
import '../explore/place_detail_screen.dart';
import '../story/story_painter.dart';
import '../story/story_screen.dart';
import 'shared_sheets.dart';
import 'swipe_screen.dart';

String sharedSummary(SharedCollection c) => [
      c.members.length == 1 ? 'Only you' : '${c.members.length} people',
      c.items.length == 1 ? '1 idea' : '${c.items.length} ideas',
    ].join('  \u00b7  ');

Color sharedTone(SharedCollection c) =>
    AppColors.tone(c.id.codeUnits.fold(0, (a, b) => a + b));

/// First letters of everyone in it, overlapping.
class Faces extends StatelessWidget {
  final Iterable<String> names;
  const Faces(this.names, {super.key});

  @override
  Widget build(BuildContext context) {
    const shown = 4;
    final more = names.length - shown;
    final letters = [
      for (final n in names.take(shown)) n.characters.first.toUpperCase(),
      if (more > 0) '+$more',
    ];
    return ExcludeSemantics(
      child: SizedBox(
        height: 36,
        width: 36.0 + (letters.length - 1) * 26,
        child: Stack(
          children: [
            for (final (i, letter) in letters.indexed)
              Positioned(
                left: i * 26,
                child: Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.ink,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: Text(
                    letter,
                    textScaler: TextScaler.noScaling,
                    style: AppText.bodyStrong
                        .copyWith(fontSize: 13, color: AppColors.lime),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One shared collection: a map, and every idea with the most wanted first.
class SharedScreen extends ConsumerStatefulWidget {
  final String id;
  const SharedScreen({super.key, required this.id});

  @override
  ConsumerState<SharedScreen> createState() => _SharedScreenState();
}

class _SharedScreenState extends ConsumerState<SharedScreen> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    final shared = ref.read(sharedProvider.notifier);
    Future.microtask(shared.refresh);
    // ponytail: asks every 8 seconds while open; Supabase Realtime if groups
    // grow large enough for that to matter.
    _timer = Timer.periodic(const Duration(seconds: 8), (_) {
      final open = ModalRoute.of(context)?.isCurrent ?? false;
      final awake = WidgetsBinding.instance.lifecycleState !=
              AppLifecycleState.paused &&
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.hidden;
      if (open && awake) shared.refresh();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _tell(Future<SharedAnswer> work) async {
    final answer = await work;
    if (answer != SharedAnswer.ok) showNotice(sharedProblem(answer));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(sharedProvider);
    final c = state.all.where((c) => c.id == widget.id).firstOrNull;
    final side = AppLayout.side(context, max: AppLayout.maxReading);
    if (c == null) {
      return Scaffold(
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(side, 12, side, 24),
            child: const Column(
              children: [
                PageBar(),
                Expanded(
                  child: EmptyState(
                    icon: CupertinoIcons.person_2,
                    title: 'Not here any more',
                    message:
                        'It was deleted, or you are no longer in this group.',
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    void add() => showAppSheet<void>(context, (_) => AddToSharedSheet(c.id));
    void people() => showAppSheet<void>(context, (_) => PeopleSheet(c.id));
    final undecided = toDecide(c, state.me).length;
    final places = [
      for (final i in c.items.where((i) => i.isPlace).take(8))
        StoryStop(i.title, i.at),
    ];
    final top =
        c.items.length > 1 && c.items[0].votes.length > c.items[1].votes.length;

    return Scaffold(
      body: RefreshIndicator(
        color: AppColors.ink,
        backgroundColor: AppColors.surface,
        edgeOffset: MediaQuery.paddingOf(context).top,
        onRefresh: () async {
          if (!await ref.read(sharedProvider.notifier).refresh()) {
            showNotice(sharedProblem(SharedAnswer.failed));
          }
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics()),
          slivers: [
            SliverToBoxAdapter(
              child: Container(
                padding: EdgeInsets.fromLTRB(
                    side, MediaQuery.paddingOf(context).top + 12, side, 24),
                decoration: BoxDecoration(
                  color: sharedTone(c),
                  borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(AppRadius.panel)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PageBar(
                      buttonColor: const Color(0x73FFFFFF),
                      action: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          RoundIconButton(
                            icon: CupertinoIcons.person_add,
                            label: 'Invite friends',
                            background: const Color(0x73FFFFFF),
                            onTap: () => inviteTo(c),
                          ),
                          const SizedBox(width: 8),
                          RoundIconButton(
                            icon: CupertinoIcons.add,
                            label: 'Add from your vault',
                            background: AppColors.ink,
                            foreground: Colors.white,
                            onTap: add,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 40),
                    Semantics(
                      header: true,
                      child: Text(c.name,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.display),
                    ),
                    const SizedBox(height: 14),
                    Pressable(
                      onTap: people,
                      radius: AppRadius.pill,
                      label: 'People and invite code',
                      child: Row(
                        children: [
                          Faces(c.members.values),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(sharedSummary(c), style: AppText.body),
                          ),
                          const Icon(CupertinoIcons.chevron_right, size: 16),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (c.items.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: CupertinoIcons.hand_thumbsup,
                  title: 'No ideas yet',
                  message:
                      'Add places and reels from your vault, then vote for the ones you want.',
                  action: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppButton(label: 'Add from your vault', onTap: add),
                      const SizedBox(height: 10),
                      AppButton(
                        label: 'Invite friends',
                        style: AppButtonStyle.soft,
                        onTap: () => inviteTo(c),
                      ),
                    ],
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 20, side, 48),
                sliver: SliverList.list(
                  children: [
                    if (c.items.any((i) => i.isPlace)) ...[
                      PlacesMap(pins: {
                        for (final (i, item) in c.items.indexed)
                          if (item.isPlace) i + 1: item.at,
                      }),
                      const SizedBox(height: 12),
                    ],
                    if (undecided > 0) ...[
                      AppButton(
                        label: 'Swipe to vote, $undecided to go',
                        icon: CupertinoIcons.hand_draw,
                        style: AppButtonStyle.lime,
                        onTap: () => Navigator.push(
                          context,
                          CupertinoPageRoute<void>(
                              builder: (_) => SwipeScreen(id: c.id)),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    for (final (i, item) in c.items.indexed)
                      _Idea(
                        key: ValueKey(item.id),
                        item: item,
                        rank: i + 1,
                        best: i == 0 && top,
                        match: isMatch(item, c),
                        by: c.members[item.addedBy],
                        mine: item.votes.contains(state.me),
                        onVote: () {
                          Haptics.tick();
                          _tell(ref.read(sharedProvider.notifier).vote(item));
                        },
                        onOpen: () => _open(item),
                        onMore: () => _more(c, item, state.me),
                      ),
                    if (places.length > 1) ...[
                      const SizedBox(height: 16),
                      AppButton(
                        label: 'Make a trip story',
                        icon: CupertinoIcons.play_rectangle,
                        style: AppButtonStyle.soft,
                        onTap: () => Navigator.push(
                          context,
                          CupertinoPageRoute<void>(
                            builder: (_) =>
                                StoryScreen(TripStory.nearest(c.name, places)),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _open(SharedItem item) {
    if (!item.isPlace) {
      launchUrl(Uri.parse(item.url), mode: LaunchMode.externalApplication);
      return;
    }
    Navigator.push(
      context,
      CupertinoPageRoute<void>(
        builder: (_) =>
            PlaceDetailScreen(placeId: item.key, found: item.toPlace()),
      ),
    );
  }

  void _more(SharedCollection c, SharedItem item, String? me) {
    showAppSheet<void>(
      context,
      (sheet) => AppSheet(
        title: 'Idea',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(item.title,
                style: AppText.body.copyWith(color: AppColors.inkMuted)),
            const SizedBox(height: 12),
            InfoRow(
              icon: CupertinoIcons.tray_arrow_down,
              title: 'Save to my vault',
              inset: 0,
              onTap: () async {
                Navigator.pop(sheet);
                if (item.isPlace) {
                  ref.read(placesProvider.notifier).saveAll([item.toPlace()]);
                  showNotice('Saved. Find it in Nearby.');
                } else {
                  final results =
                      await ref.read(linkIntakeProvider).addFromText(item.url);
                  if (results.isEmpty || !mounted) return;
                  showNotice(describeIntake(
                    results.first,
                    collectionNameOf(
                        ProviderScope.containerOf(context, listen: false),
                        results.first.resource),
                  ));
                }
              },
            ),
            if (item.addedBy == me || c.ownerId == me)
              InfoRow(
                icon: CupertinoIcons.trash,
                title: 'Remove for everyone',
                subtitle: item.votes.isEmpty
                    ? null
                    : 'Its ${item.votes.length == 1 ? 'vote goes' : '${item.votes.length} votes go'} too',
                destructive: true,
                inset: 0,
                onTap: () {
                  Navigator.pop(sheet);
                  _tell(ref.read(sharedProvider.notifier).removeItem(item.id));
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _Idea extends StatelessWidget {
  final SharedItem item;
  final int rank;
  final bool best;
  final bool match;
  final String? by;
  final bool mine;
  final VoidCallback onVote;
  final VoidCallback onOpen;
  final VoidCallback onMore;

  const _Idea({
    super.key,
    required this.item,
    required this.rank,
    required this.best,
    required this.match,
    required this.by,
    required this.mine,
    required this.onVote,
    required this.onOpen,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final icon =
        item.isPlace ? item.toPlace().categoryVectorIcon : CupertinoIcons.link;
    return Row(
      children: [
        Expanded(
          child: Pressable(
            onTap: onOpen,
            onLongPress: onMore,
            radius: AppRadius.control,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 64,
                    height: 60,
                    child: Stack(
                      children: [
                        Positioned(
                          right: 0,
                          child: ClipRRect(
                            borderRadius:
                                BorderRadius.circular(AppRadius.thumb),
                            child: SizedBox.square(
                              dimension: 60,
                              child: NetImage(
                                url: item.imageUrl,
                                icon: icon,
                                tone: item.isPlace
                                    ? AppColors.placeTone(item.category)
                                    : AppColors.sky,
                              ),
                            ),
                          ),
                        ),
                        SizedBox.square(
                          dimension: 24,
                          child: FittedBox(child: NumberDot(rank)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.bodyStrong),
                        const SizedBox(height: 3),
                        Text(
                          [
                            if (by != null) by!,
                            if (item.fromTitle.isNotEmpty)
                              item.fromTitle
                            else if (item.address.isNotEmpty)
                              item.address,
                          ].join('  \u00b7  '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.label,
                        ),
                        if (best || match) ...[
                          const SizedBox(height: 6),
                          StatusPill(
                            label: match ? 'Everyone wants this' : 'Top pick',
                            icon: match
                                ? CupertinoIcons.heart_fill
                                : CupertinoIcons.star_fill,
                            tone: PillTone.accent,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Pressable(
          onTap: onVote,
          selected: mine,
          radius: AppRadius.pill,
          label: mine
              ? 'Take back your vote for ${item.title}, ${item.votes.length} votes'
              : 'Vote for ${item.title}, ${item.votes.length} votes',
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            constraints: const BoxConstraints(minWidth: 62, minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: mine ? AppColors.lime : AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadius.pill),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  mine
                      ? CupertinoIcons.hand_thumbsup_fill
                      : CupertinoIcons.hand_thumbsup,
                  size: 18,
                  color: AppColors.ink,
                ),
                const SizedBox(width: 6),
                Text('${item.votes.length}', style: AppText.bodyStrong),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
