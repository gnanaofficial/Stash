import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/collection.dart';
import '../../core/providers/app_providers.dart';
import '../../core/services/auto_file.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/resource_components.dart';
import '../add/add_resource_sheet.dart';
import '../add/item_actions.dart';
import '../home/widgets/collection_sheet.dart';

class CollectionScreen extends ConsumerWidget {
  final CollectionModel collection;

  const CollectionScreen({super.key, required this.collection});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final collection = ref
            .watch(collectionsProvider)
            .where((c) => c.id == this.collection.id)
            .firstOrNull ??
        this.collection;
    final resources = ref
        .watch(resourcesProvider)
        .where((r) => r.collectionIds.contains(collection.id))
        .toList();
    final side = AppLayout.side(context, max: AppLayout.maxReading);
    void add() => showAppSheet(
          context,
          (_) => AddResourceSheet(preselectedCollectionId: collection.id),
        );

    return Scaffold(
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Container(
              padding: EdgeInsets.fromLTRB(
                side,
                MediaQuery.paddingOf(context).top + 12,
                side,
                24,
              ),
              decoration: BoxDecoration(
                color: AppColors.tone(collection.colorIndex),
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(AppRadius.panel),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PageBar(
                    buttonColor: const Color(0x73FFFFFF),
                    action: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (collection.id != unsortedId) ...[
                          RoundIconButton(
                            icon: CupertinoIcons.pencil,
                            label: 'Edit collection',
                            background: const Color(0x73FFFFFF),
                            onTap: () => showAppSheet(
                              context,
                              (_) => CollectionSheet(
                                existing: collection,
                                onDeleted: () => Navigator.pop(context),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        RoundIconButton(
                          icon: CupertinoIcons.add,
                          label: 'Save item here',
                          background: AppColors.ink,
                          foreground: Colors.white,
                          onTap: add,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 44),
                  Icon(collectionIcon(collection),
                      size: 28, color: AppColors.ink),
                  const SizedBox(height: 14),
                  Semantics(
                    header: true,
                    child: Text(collection.name, style: AppText.display),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    [
                      '${resources.length} ${resources.length == 1 ? 'item' : 'items'}',
                      if (collection.description.isNotEmpty)
                        collection.description,
                    ].join('  ·  '),
                    style: AppText.body.copyWith(
                      color: AppColors.ink.withValues(alpha: 0.75),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (resources.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: collectionIcon(collection),
                title: 'Nothing here yet',
                message:
                    'Share a reel, video or link to Stash, or paste one in.',
                action:
                    AppButton(label: 'Save an item', height: 46, onTap: add),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, 16, side, 40),
              sliver: SliverList.separated(
                itemCount: resources.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  final r = resources[i];
                  return ResourceTile(
                    resource: r,
                    meta: [
                      if (r.isFavorite)
                        const StatusPill(
                          label: 'Favorite',
                          icon: CupertinoIcons.heart_fill,
                        ),
                      if (r.locationName?.isNotEmpty ?? false)
                        StatusPill(
                          label: r.locationName!,
                          icon: CupertinoIcons.location_solid,
                        ),
                    ],
                    trailing: ItemMenuButton(item: r),
                  ).entrance(context, index: i + 2, replay: r.id);
                },
              ),
            ),
        ],
      ),
    );
  }
}
