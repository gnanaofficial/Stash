import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/shared_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../add/add_resource_sheet.dart';
import '../collection/collection_screen.dart';
import '../search/search_screen.dart';
import '../shared/shared_screen.dart';
import '../shared/shared_sheets.dart';
import 'widgets/collection_card.dart';
import 'widgets/collection_sheet.dart';
import 'widgets/recent_row.dart';

/// Everything saved, as folders.
class VaultTab extends ConsumerStatefulWidget {
  const VaultTab({super.key});

  @override
  ConsumerState<VaultTab> createState() => _VaultTabState();
}

class _VaultTabState extends ConsumerState<VaultTab> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // A friend may have changed something meanwhile.
    Future.microtask(ref.read(sharedProvider.notifier).refresh);
  }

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
          ).dropDown(context),
        ),
        if (recent.isNotEmpty) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 20, side, 4),
            sliver: SliverToBoxAdapter(
              child: const SectionTitle(title: 'Recently added')
                  .entrance(context, index: 5),
            ),
          ),
          SliverToBoxAdapter(child: RecentItemsRow(resources: recent)),
        ],
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 20, side, 4),
          sliver: SliverToBoxAdapter(
            child: const _WithFriends().entrance(context, index: 6),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 20, side, 0),
          sliver: SliverToBoxAdapter(
            child: const SectionTitle(title: 'Collections')
                .entrance(context, index: 7),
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
                  ).entrance(context, index: 7 + i);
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

/// Collections shared with friends, or how to start one.
class _WithFriends extends ConsumerWidget {
  const _WithFriends();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(sharedProvider).all;
    void start() =>
        showAppSheet<void>(context, (_) => const StartSharedSheet());
    const chevron =
        Icon(CupertinoIcons.chevron_right, size: 16, color: AppColors.inkFaint);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle(title: 'With friends'),
        const SizedBox(height: 4),
        RowGroup(
          children: [
            for (final c in all)
              Pressable(
                radius: 0,
                onTap: () => Navigator.push(
                  context,
                  CupertinoPageRoute<void>(
                      builder: (_) => SharedScreen(id: c.id)),
                ),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(c.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.bodyStrong),
                            const SizedBox(height: 2),
                            Text(sharedSummary(c), style: AppText.label),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Faces(c.members.values),
                      const SizedBox(width: 10),
                      chevron,
                    ],
                  ),
                ),
              ),
            InfoRow(
              icon: CupertinoIcons.person_2,
              title: 'Share with friends',
              subtitle: all.isEmpty
                  ? 'Plan a trip together: everyone adds and votes'
                  : 'Start another, or join with a code',
              trailing: chevron,
              onTap: start,
            ),
          ],
        ),
      ],
    );
  }
}

class _VaultHero extends StatelessWidget {
  final int saved;
  final int collections;

  const _VaultHero({
    required this.saved,
    required this.collections,
  });

  @override
  Widget build(BuildContext context) {
    final side = AppLayout.side(context);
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
          const ScreenTitle(title: 'Vault').entrance(context, index: 2),
          const SizedBox(height: 16),
          VaultSearchBar(
            onTap: () => Navigator.push(
              context,
              CupertinoPageRoute<void>(builder: (_) => const SearchScreen()),
            ),
          ).entrance(context, index: 3),
          const SizedBox(height: 28),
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
          ).entrance(context, index: 4),
          const SizedBox(height: 24),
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
          ).entrance(context, index: 5),
        ],
      ),
    );
  }
}

/// Looks like a field but opens the search page, where the filters are.
class VaultSearchBar extends StatelessWidget {
  final VoidCallback onTap;
  const VaultSearchBar({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      radius: AppRadius.control,
      label: 'Search your vault',
      child: Container(
        // Exactly as tall as a real AppField.
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16.5),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.control),
        ),
        child: Row(
          children: [
            const Icon(CupertinoIcons.search,
                size: 18, color: AppColors.inkMuted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Search your vault',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.body.copyWith(color: AppColors.inkMuted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
