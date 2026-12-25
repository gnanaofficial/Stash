import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import '../../core/models/resource.dart';
import '../../core/providers/admin_provider.dart';
import '../../core/providers/app_providers.dart';
import '../../core/services/haptics.dart';
import '../../core/services/phone.dart';
import '../../core/services/prefs.dart';
import '../../core/services/supabase_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/resource_components.dart';
import '../add/add_resource_sheet.dart';
import '../add/item_actions.dart';
import '../assistant/ai_assistant_screen.dart';
import '../collection/collection_screen.dart';
import '../explore/explore_screen.dart';
import '../explore/screenshot_sheet.dart';
import '../explore/surprise_sheet.dart';
import '../inbox/smart_inbox_screen.dart';
import '../location/location_feed_screen.dart';
import '../search/search_screen.dart';
import 'vault_tab.dart';
import '../profile/profile_screen.dart';
import 'widgets/collection_sheet.dart';
import 'widgets/floating_nav.dart';
import 'widgets/wallet_card.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _selectedTab = 0;

  /// Tabs are built when first opened, so Nearby only asks for the location
  /// once someone goes there.
  final _opened = {0};

  static const _items = [
    NavItem(CupertinoIcons.house_fill, 'Home'),
    NavItem(CupertinoIcons.chat_bubble_text_fill, 'Assistant'),
    NavItem(CupertinoIcons.map_fill, 'Explore'),
    NavItem(CupertinoIcons.location_fill, 'Nearby'),
    NavItem(CupertinoIcons.square_stack_3d_up_fill, 'Vault'),
  ];

  static const _chat = 1;

  void _show(int tab) {
    if (tab != _selectedTab) Haptics.tick();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _opened.add(tab);
      _selectedTab = tab;
    });
  }

  StreamSubscription<void>? _shakes;
  late final AppLifecycleListener _lifecycle;

  /// Only with Stash open, so the sensor rests the rest of the time.
  void _listen() {
    _shakes ??= ref.read(phoneProvider).shakes.listen((_) {
      if (!mounted || Prefs.isOn(Prefs.noShake)) return;
      if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
      showAppSheet<void>(context, (_) => const SurpriseSheet());
    }, onError: (Object _) {});
  }

  void _rest() {
    _shakes?.cancel();
    _shakes = null;
  }

  @override
  void initState() {
    super.initState();
    _listen();
    _lifecycle = AppLifecycleListener(onHide: _rest, onShow: _listen);
  }

  @override
  void dispose() {
    _rest();
    _lifecycle.dispose();
    noticeLift = 96;
    super.dispose();
  }

  DateTime? _askedToLeave;

  /// Back order: any tab, then Home, then a second press leaves the app.
  void _back() {
    if (_selectedTab != 0) {
      _show(0);
      return;
    }
    final now = DateTime.now();
    final asked = _askedToLeave;
    if (asked != null && now.difference(asked) < const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _askedToLeave = now;
    showNotice('Press back again to leave Stash',
        duration: const Duration(seconds: 2));
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    noticeLift = _selectedTab == _chat ? 164 : 96;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
      ),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: IndexedStack(
                  index: _selectedTab,
                  children: [
                    for (final (i, tab) in [
                      _HomeTab(onPlan: () {
                        _show(_chat);
                        ref.read(chatAskProvider.notifier).state =
                            'Plan my day';
                      }),
                      // Clears the menu, which hides while typing.
                      AiAssistantScreen(below: keyboardOpen ? 12 : 92),
                      const ExploreScreen(),
                      const LocationFeedScreen(),
                      const VaultTab(),
                    ].indexed)
                      // Animations on hidden tabs rest instead of using battery.
                      TickerMode(
                        enabled: i == _selectedTab,
                        child: TabReveal(
                          active: i == _selectedTab,
                          child: _opened.contains(i)
                              ? tab
                              : const SizedBox.shrink(),
                        ),
                      ),
                  ],
                ),
              ),
              // Content fades out underneath the menu instead of colliding
              // with it. Not over the chat, whose text box ends above it, nor
              // over whatever sits on the keyboard.
              if (!keyboardOpen && _selectedTab != _chat)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 112 + inset,
                  child: const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x00F0F1ED), AppColors.canvas],
                          stops: [0, 0.75],
                        ),
                      ),
                    ),
                  ),
                ),
              if (!keyboardOpen)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16 + inset,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: FloatingNav(
                      items: _items,
                      roundIndex: 1,
                      selected: _selectedTab,
                      onSelected: _show,
                    ),
                  ).entrance(context),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HomeTab extends ConsumerWidget {
  final VoidCallback onPlan;
  const _HomeTab({required this.onPlan});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resources = ref.watch(resourcesProvider);
    int countIn(String id) =>
        resources.where((r) => r.collectionIds.contains(id)).length;
    // Fullest first, so the cards people use are the ones they see.
    final collections = [...ref.watch(collectionsProvider)]
      ..sort((a, b) => countIn(b.id).compareTo(countIn(a.id)));
    final side = AppLayout.side(context);
    void open(Widget screen) =>
        Navigator.push(context, CupertinoPageRoute(builder: (_) => screen));

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 12, side, 0),
            sliver: SliverList.list(
              children: [
                _Greeting(
                  triage: resources
                      .where((r) => r.processingState != 'organized')
                      .length,
                  open: open,
                ).entrance(context),
                const SizedBox(height: 16),
                VaultSearchBar(onTap: () => open(const SearchScreen()))
                    .entrance(context, index: 1),
                const SizedBox(height: 12),
                const _Announcement(),
                _VaultCard(resources: resources).entrance(context, index: 2),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            sliver: SliverToBoxAdapter(
              child: ChipRow(
                side: side,
                children: [
                  AppChip(
                    label: 'Surprise me',
                    icon: CupertinoIcons.shuffle,
                    onTap: () => showAppSheet<void>(
                        context, (_) => const SurpriseSheet()),
                  ),
                  AppChip(
                    label: 'Plan my day',
                    icon: CupertinoIcons.calendar,
                    onTap: onPlan,
                  ),
                  if (ref.read(phoneProvider).supported)
                    AppChip(
                      label: 'From a screenshot',
                      icon: CupertinoIcons.camera_viewfinder,
                      onTap: () => pickScreenshot(context),
                    ),
                ],
              ).entrance(context, index: 3),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: side),
            sliver: SliverList.list(
              children: [
                SectionTitle(
                  title: 'Your collections',
                  trailing: _TextLink(
                    label: 'New',
                    icon: CupertinoIcons.add,
                    onTap: () =>
                        showAppSheet(context, (_) => const CollectionSheet()),
                  ),
                ).entrance(context, index: 3),
                const SizedBox(height: 4),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: WalletCard.heightFor(context),
              child: ListView.separated(
                padding: EdgeInsets.symmetric(horizontal: side),
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                itemCount: collections.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, i) => SizedBox(
                  width: WalletCard.width,
                  child: WalletCard(
                    collection: collections[i],
                    resources: resources
                        .where(
                            (r) => r.collectionIds.contains(collections[i].id))
                        .toList(),
                    onTap: () =>
                        open(CollectionScreen(collection: collections[i])),
                  ),
                ).entrance(context, index: 4 + i),
              ),
            ),
          ),
          if (resources.isNotEmpty)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, 24, side, 0),
              sliver: SliverToBoxAdapter(
                child: _RecentCard(
                  items: resources.take(5).toList(),
                  onSeeAll: () => open(const SearchScreen(typing: false)),
                ).entrance(context, index: 6),
              ),
            ),
          const SliverToBoxAdapter(
              child: SizedBox(height: AppLayout.navClearance)),
        ],
      ),
    );
  }
}

String greetingAt(int hour) => switch (hour) {
      >= 5 && < 12 => 'Good morning',
      >= 12 && < 17 => 'Good afternoon',
      _ => 'Good evening',
    };

String savedAgo(DateTime saved, DateTime now) {
  final days = DateTime(now.year, now.month, now.day)
      .difference(DateTime(saved.year, saved.month, saved.day))
      .inDays;
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return switch (days) {
    <= 0 => 'Today',
    1 => 'Yesterday',
    < 7 => '$days days ago',
    _ => '${saved.day} ${months[saved.month - 1]}',
  };
}

class _Greeting extends StatelessWidget {
  final int triage;
  final void Function(Widget) open;
  const _Greeting({required this.triage, required this.open});

  @override
  Widget build(BuildContext context) {
    final name = SupabaseService.instance.displayName;
    final hello = greetingAt(DateTime.now().hour);
    // As tall as the titles on the other tabs, so nothing jumps between them.
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    name == null ? hello : '$hello, $name',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.heading,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  triage == 0
                      ? 'Everything is sorted'
                      : '$triage ${triage == 1 ? 'link needs' : 'links need'} a look',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.label,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          RoundIconButton(
            icon: CupertinoIcons.bell,
            label: 'Inbox',
            badge: triage,
            onTap: () => open(const SmartInboxScreen()),
          ),
          const SizedBox(width: 8),
          RoundIconButton(
            icon: CupertinoIcons.person,
            label: 'Profile',
            onTap: () => open(const ProfileScreen()),
          ),
        ],
      ),
    );
  }
}

/// A message from the admins, until this person closes it.
class _Announcement extends ConsumerStatefulWidget {
  const _Announcement();

  @override
  ConsumerState<_Announcement> createState() => _AnnouncementState();
}

class _AnnouncementState extends ConsumerState<_Announcement> {
  @override
  Widget build(BuildContext context) {
    final text = ref.watch(appConfigProvider.select((c) => c.announcement));
    final app = Hive.box<dynamic>('app');
    final show = text.isNotEmpty && app.get('closedAnnouncement') != text;
    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: !show
          ? const SizedBox(width: double.infinity)
          : Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.fromLTRB(18, 8, 6, 8),
              decoration: BoxDecoration(
                color: AppColors.ink,
                borderRadius: BorderRadius.circular(AppRadius.card),
              ),
              child: Row(
                children: [
                  const Icon(CupertinoIcons.speaker_2_fill,
                      size: 18, color: AppColors.lime),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(text,
                        style: AppText.body.copyWith(color: Colors.white)),
                  ),
                  RoundIconButton(
                    icon: CupertinoIcons.xmark,
                    label: 'Close announcement',
                    background: Colors.transparent,
                    foreground: Colors.white,
                    onTap: () async {
                      await app.put('closedAnnouncement', text);
                      if (mounted) setState(() {});
                    },
                  ),
                ],
              ),
            ),
    ).entrance(context, index: 2);
  }
}

/// The big number, how it grew this week, and the one main action.
class _VaultCard extends StatelessWidget {
  final List<ResourceModel> resources;
  const _VaultCard({required this.resources});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final weekAgo = now.subtract(const Duration(days: 7));
    final fresh = resources.where((r) => r.createdAt.isAfter(weekAgo)).length;
    final still = MediaQuery.disableAnimationsOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: ColoredBox(
        color: AppColors.lime,
        child: Stack(
          children: [
            const Positioned.fill(child: WovenWord(word: 'Stash')),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Saved in your vault',
                      style: AppText.label.copyWith(
                          color: AppColors.ink.withValues(alpha: 0.75))),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(
                        child: TweenAnimationBuilder<double>(
                          tween:
                              Tween(begin: 0, end: resources.length.toDouble()),
                          duration: still
                              ? Duration.zero
                              : const Duration(milliseconds: 700),
                          curve: Curves.easeOutCubic,
                          builder: (_, value, __) => FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '${value.round()}',
                              maxLines: 1,
                              semanticsLabel: '${resources.length} saved',
                              style: AppText.display.copyWith(fontSize: 56),
                            ),
                          ),
                        ),
                      ),
                      if (fresh > 0) ...[
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                          ),
                          child: Text(
                            '+$fresh this week',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.bodyStrong.copyWith(fontSize: 14),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: AppButton(
                      label: 'Save a link',
                      icon: CupertinoIcons.add,
                      onTap: () => showAppSheet(
                          context, (_) => const AddResourceSheet()),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecentCard extends StatelessWidget {
  final List<ResourceModel> items;
  final VoidCallback onSeeAll;
  const _RecentCard({required this.items, required this.onSeeAll});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Column(
        children: [
          SectionTitle(
            title: 'Recently saved',
            trailing: _TextLink(label: 'See all', onTap: onSeeAll),
          ),
          for (final r in items)
            ResourceTile(
              resource: r,
              subtitle:
                  '${sourceLabel(r.source)}  \u00b7  ${savedAgo(r.createdAt, now)}',
              trailing: ItemMenuButton(item: r),
            ),
        ],
      ),
    );
  }
}

class _TextLink extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback onTap;
  const _TextLink({required this.label, this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        radius: AppRadius.pill,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          // Flush right, so the words end on the page edge.
          padding: const EdgeInsets.only(left: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: AppColors.ink),
                const SizedBox(width: 5),
              ],
              Text(label, style: AppText.bodyStrong.copyWith(fontSize: 14)),
            ],
          ),
        ),
      );
}
