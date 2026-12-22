import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../add/add_resource_sheet.dart';
import '../assistant/ai_assistant_screen.dart';
import '../collection/collection_screen.dart';
import '../explore/explore_screen.dart';
import '../inbox/smart_inbox_screen.dart';
import '../location/location_feed_screen.dart';
import '../search/search_screen.dart';
import '../settings/settings_screen.dart';
import 'widgets/collection_card.dart';
import 'widgets/collection_sheet.dart';
import 'widgets/floating_nav.dart';
import 'widgets/recent_row.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedTab = 0;

  /// Tabs are built when first opened, so Nearby only asks for the location
  /// once someone goes there.
  final _opened = {0};

  static const _items = [
    NavItem(CupertinoIcons.square_stack_3d_up_fill, 'Vault'),
    NavItem(CupertinoIcons.search, 'Search'),
    NavItem(CupertinoIcons.location_fill, 'Nearby'),
    NavItem(CupertinoIcons.map_fill, 'Explore'),
  ];

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
      ),
      child: Scaffold(
        body: Stack(
          children: [
            Positioned.fill(
              child: IndexedStack(
                index: _selectedTab,
                children: [
                  for (final (i, tab) in const [
                    _HomeTab(),
                    SearchScreen(),
                    LocationFeedScreen(),
                    ExploreScreen(),
                  ].indexed)
                    _opened.contains(i) ? tab : const SizedBox.shrink(),
                ],
              ),
            ),
            // Content fades out underneath the nav instead of colliding with it.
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
                    searchIndex: 1,
                    selected: _selectedTab,
                    onSelected: (i) => setState(() {
                      _opened.add(i);
                      _selectedTab = i;
                    }),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HomeTab extends ConsumerStatefulWidget {
  const _HomeTab();

  @override
  ConsumerState<_HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends ConsumerState<_HomeTab> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        _buildContent(context),
        // Once the green header is gone, keeps text from sliding under the
        // clock.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: MediaQuery.paddingOf(context).top,
          child: ListenableBuilder(
            listenable: _scroll,
            builder: (_, __) => ColoredBox(
              color: _scroll.hasClients && _scroll.offset > 240
                  ? AppColors.canvas
                  : AppColors.lime,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildContent(BuildContext context) {
    final collections = ref.watch(collectionsProvider);
    final resources = ref.watch(resourcesProvider);
    final recent = ref.read(resourcesProvider.notifier).recent;
    final side = AppLayout.side(context);

    return CustomScrollView(
      controller: _scroll,
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: _VaultHero(
            saved: resources.length,
            collections: collections.length,
            triage:
                resources.where((r) => r.processingState != 'organized').length,
          ),
        ),
        if (recent.isNotEmpty) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 32, side, 14),
            sliver: const SliverToBoxAdapter(
              child: SectionTitle(title: 'Recently added'),
            ),
          ),
          SliverToBoxAdapter(child: RecentItemsRow(resources: recent)),
        ],
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 32, side, 8),
          sliver: const SliverToBoxAdapter(
            child: SectionTitle(title: 'Collections'),
          ),
        ),
        if (collections.isEmpty)
          const SliverToBoxAdapter(
            child: EmptyState(
              icon: CupertinoIcons.folder,
              title: 'No collections yet',
              message: 'Create one to start sorting what you save.',
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: side),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 250,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                mainAxisExtent: CollectionCard.heightFor(context),
              ),
              delegate: SliverChildBuilderDelegate(
                (context, i) {
                  final col = collections[i];
                  return CollectionCard(
                    collection: col,
                    resources: resources
                        .where((r) => r.collectionIds.contains(col.id))
                        .toList(),
                    onTap: () => Navigator.push(
                      context,
                      CupertinoPageRoute(
                        builder: (_) => CollectionScreen(collection: col),
                      ),
                    ),
                  ).entrance(context, index: i);
                },
                childCount: collections.length,
              ),
            ),
          ),
        const SliverToBoxAdapter(
            child: SizedBox(height: AppLayout.navClearance)),
      ],
    );
  }
}

class _VaultHero extends StatelessWidget {
  final int saved;
  final int collections;
  final int triage;

  const _VaultHero({
    required this.saved,
    required this.collections,
    required this.triage,
  });

  @override
  Widget build(BuildContext context) {
    final side = AppLayout.side(context);
    void open(Widget screen) =>
        Navigator.push(context, CupertinoPageRoute(builder: (_) => screen));

    return Container(
      padding: EdgeInsets.fromLTRB(
        side,
        MediaQuery.paddingOf(context).top + 12,
        side,
        20,
      ),
      decoration: const BoxDecoration(
        color: AppColors.lime,
        borderRadius:
            BorderRadius.vertical(bottom: Radius.circular(AppRadius.panel)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child:
                    Text('Stash', style: AppText.title.copyWith(fontSize: 24)),
              ),
              RoundIconButton(
                icon: CupertinoIcons.chat_bubble_text,
                label: 'Assistant',
                background: const Color(0x73FFFFFF),
                onTap: () => open(const AiAssistantScreen()),
              ),
              const SizedBox(width: 8),
              RoundIconButton(
                icon: CupertinoIcons.tray,
                label: 'Inbox',
                badge: triage,
                background: const Color(0x73FFFFFF),
                onTap: () => open(const SmartInboxScreen()),
              ),
              const SizedBox(width: 8),
              RoundIconButton(
                icon: CupertinoIcons.gear,
                label: 'Settings',
                background: const Color(0x73FFFFFF),
                onTap: () => open(const SettingsScreen()),
              ),
            ],
          ),
          const SizedBox(height: 44),
          Semantics(
            header: true,
            child: Text.rich(
              TextSpan(
                text: saved == 0 ? 'Nothing saved\n' : '$saved saved\n',
                children: [
                  TextSpan(
                    text: saved == 0
                        ? 'just yet'
                        : 'in $collections ${collections == 1 ? 'collection' : 'collections'}',
                    style:
                        TextStyle(color: AppColors.ink.withValues(alpha: 0.6)),
                  ),
                ],
              ),
              style: AppText.display,
            ),
          ),
          const SizedBox(height: 28),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: 'Save item',
                    icon: CupertinoIcons.add,
                    onTap: () =>
                        showAppSheet(context, (_) => const AddResourceSheet()),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AppButton(
                    label: 'New collection',
                    icon: CupertinoIcons.folder_badge_plus,
                    style: AppButtonStyle.translucent,
                    onTap: () =>
                        showAppSheet(context, (_) => const CollectionSheet()),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
