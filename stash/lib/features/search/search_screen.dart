import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/resource.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/resource_components.dart';
import '../add/item_actions.dart';

class SearchScreen extends ConsumerStatefulWidget {
  /// Off when opened to browse, so the keyboard stays down.
  final bool typing;
  const SearchScreen({super.key, this.typing = true});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  String _sourceFilter = 'all';
  String _stateFilter = 'all';
  String? _selectedTag;

  final _sources = ['all', 'instagram', 'youtube', 'github', 'pdf', 'web'];
  final _states = ['all', 'needs_review', 'organized'];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<ResourceModel> _filterResults(List<ResourceModel> all) {
    var list = all;
    if (_query.trim().isNotEmpty) {
      final tokens = _query.toLowerCase().trim().split(RegExp(r'\s+'));
      list = list.where((r) {
        final searchable =
            '${r.title} ${r.description} ${r.url} ${r.notes} ${r.locationName ?? ''} ${r.tags.join(' ')}'
                .toLowerCase();
        return tokens.every((token) => searchable.contains(token));
      }).toList();
    }
    if (_sourceFilter != 'all') {
      list = list
          .where((r) => r.source.toLowerCase() == _sourceFilter.toLowerCase())
          .toList();
    }
    if (_stateFilter != 'all') {
      list = list.where((r) => r.processingState == _stateFilter).toList();
    }
    if (_selectedTag != null) {
      list = list.where((r) => r.tags.contains(_selectedTag)).toList();
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final allResources = ref.watch(resourcesProvider);
    final results = _filterResults(allResources);

    final allTags = <String>{};
    for (final r in allResources) {
      allTags.addAll(r.tags);
    }
    final sortedTags = allTags.toList()..sort();

    final side = AppLayout.side(context, max: AppLayout.maxReading);
    final filtering = _sourceFilter != 'all' ||
        _stateFilter != 'all' ||
        _selectedTag != null ||
        _query.isNotEmpty;

    return Scaffold(
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverSafeArea(
            bottom: false,
            sliver: SliverPadding(
              padding: EdgeInsets.fromLTRB(side, 12, side, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  children: [
                    PageBar(
                      title:
                          '${results.length} ${results.length == 1 ? 'item' : 'items'}',
                    ),
                    const SizedBox(height: 16),
                    AppField(
                      autofocus: widget.typing,
                      controller: _searchController,
                      placeholder: 'Titles, links, tags or notes',
                      search: true,
                      fill: AppColors.surface,
                      onChanged: (val) => setState(() => _query = val),
                    ),
                    const SizedBox(height: 12),
                    SegmentedSwitch(
                      labels: const ['All', 'Needs review', 'Organized'],
                      selected: _states.indexOf(_stateFilter),
                      onChanged: (i) =>
                          setState(() => _stateFilter = _states[i]),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.only(top: 12),
            sliver: SliverToBoxAdapter(
              child: ChipRow(
                side: side,
                children: [
                  for (final src in _sources)
                    AppChip(
                      label: src == 'all' ? 'All sources' : sourceLabel(src),
                      selected: src == _sourceFilter,
                      onTap: () => setState(() => _sourceFilter = src),
                    ),
                ],
              ),
            ),
          ),
          if (sortedTags.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.only(top: 8),
              sliver: SliverToBoxAdapter(
                child: ChipRow(
                  side: side,
                  children: [
                    for (final tag in sortedTags)
                      AppChip(
                        label: '#$tag',
                        selected: _selectedTag == tag,
                        onTap: () => setState(() {
                          _selectedTag = _selectedTag == tag ? null : tag;
                        }),
                      ),
                  ],
                ),
              ),
            ),
          if (results.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 40),
                child: EmptyState(
                  icon: CupertinoIcons.search,
                  title: filtering ? 'No matches' : 'Nothing to search yet',
                  message: filtering
                      ? 'Try a different keyword or clear the filters.'
                      : 'Items you save will show up here.',
                  action: filtering
                      ? AppButton(
                          label: 'Clear filters',
                          style: AppButtonStyle.soft,
                          height: 46,
                          onTap: () {
                            _searchController.clear();
                            setState(() {
                              _query = '';
                              _sourceFilter = 'all';
                              _stateFilter = 'all';
                              _selectedTag = null;
                            });
                          },
                        )
                      : null,
                ),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, 16, side, 40),
              sliver: SliverList.separated(
                itemCount: results.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  final r = results[i];
                  return ResourceTile(
                    resource: r,
                    trailing: ItemMenuButton(item: r),
                    meta: [
                      if (r.processingState != 'organized')
                        processingPill(r.processingState),
                      for (final t in r.tags.take(3)) StatusPill(label: '#$t'),
                    ],
                  ).entrance(context, index: i, replay: r.id);
                },
              ),
            ),
        ],
      ),
    );
  }
}
