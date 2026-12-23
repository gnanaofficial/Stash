import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/resource_components.dart';
import '../add/add_resource_sheet.dart';
import '../add/item_actions.dart';

class SmartInboxScreen extends ConsumerStatefulWidget {
  const SmartInboxScreen({super.key});

  @override
  ConsumerState<SmartInboxScreen> createState() => _SmartInboxScreenState();
}

class _SmartInboxScreenState extends ConsumerState<SmartInboxScreen> {
  String _selectedFilter = 'all'; // 'all', 'needs_review', 'pending'

  @override
  Widget build(BuildContext context) {
    final allResources = ref.watch(resourcesProvider);
    final collections = ref.watch(collectionsProvider);

    final inboxItems = allResources
        .where((r) =>
            r.processingState != 'organized' &&
            (_selectedFilter == 'all' || r.processingState == _selectedFilter))
        .toList();
    final waiting =
        allResources.where((r) => r.processingState != 'organized').length;

    final side = AppLayout.side(context, max: AppLayout.maxReading);
    const filters = ['all', 'needs_review', 'pending'];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(side, 12, side, 16),
              child: Column(
                children: [
                  PageBar(
                    title: 'Inbox',
                    action: RoundIconButton(
                      icon: CupertinoIcons.add,
                      label: 'Save item',
                      background: AppColors.ink,
                      foreground: Colors.white,
                      onTap: () => showAppSheet(
                          context, (_) => const AddResourceSheet()),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SegmentedSwitch(
                    labels: ['All $waiting', 'Needs review', 'Not checked'],
                    selected: filters.indexOf(_selectedFilter),
                    onChanged: (i) =>
                        setState(() => _selectedFilter = filters[i]),
                  ),
                ],
              ),
            ),
            Expanded(
              child: inboxItems.isEmpty
                  ? const EmptyState(
                      icon: CupertinoIcons.checkmark_alt,
                      title: 'All sorted',
                      message: 'Links that need a second look will land here.',
                    )
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(side, 0, side, 40),
                      physics: const BouncingScrollPhysics(),
                      itemCount: inboxItems.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        final item = inboxItems[i];
                        final col = collections.isNotEmpty
                            ? collections.firstWhere(
                                (c) => c.id == item.collectionId,
                                orElse: () => collections.first,
                              )
                            : null;
                        return ResourceTile(
                          resource: item,
                          subtitle: [
                            sourceLabel(item.source),
                            if (col != null) col.name,
                          ].join('  ·  '),
                          meta: [
                            processingPill(item.processingState),
                            if (item.locationName?.isNotEmpty ?? false)
                              StatusPill(
                                label: item.locationName!,
                                icon: CupertinoIcons.location_solid,
                              ),
                          ],
                          trailing: ItemMenuButton(item: item),
                        ).entrance(context,
                            index: i, replay: (_selectedFilter, item.id));
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
