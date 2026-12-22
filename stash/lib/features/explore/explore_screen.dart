import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/place.dart';
import '../../core/providers/places_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/resource_components.dart';
import 'place_detail_screen.dart';

class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key});

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  String _selectedCategory = 'All';
  String _selectedPrice = 'All';
  final _searchController = TextEditingController();
  String _searchQuery = '';

  final _categories = [
    'All',
    'Food',
    'Cafe',
    'Shopping',
    'Experience',
    'Hotel'
  ];
  final Map<String, IconData> _categoryIcons = {
    'All': CupertinoIcons.globe,
    'Food': Icons.restaurant,
    'Cafe': Icons.local_cafe,
    'Shopping': CupertinoIcons.bag_fill,
    'Experience': CupertinoIcons.ticket_fill,
    'Hotel': CupertinoIcons.bed_double_fill,
  };
  final _prices = ['All', '\$', '\$\$', '\$\$\$'];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<PlaceModel> _filtered(List<PlaceModel> all) {
    return all.where((p) {
      final matchCat = _selectedCategory == 'All' ||
          p.category.toLowerCase() == _selectedCategory.toLowerCase();
      final matchPrice =
          _selectedPrice == 'All' || p.priceLevel == _selectedPrice;
      final matchSearch = _searchQuery.isEmpty ||
          p.name.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          p.city.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          p.address.toLowerCase().contains(_searchQuery.toLowerCase());
      return matchCat && matchPrice && matchSearch;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final places = ref.watch(placesProvider);
    final filtered = _filtered(places);
    final saved = places.where((p) => p.isSaved).toList();

    final side = AppLayout.side(context);

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverSafeArea(
          bottom: false,
          sliver: SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 12, side, 12),
            sliver: SliverToBoxAdapter(
              child: Column(
                children: [
                  const ScreenTitle(
                    title: 'Explore',
                    trailing: StatusPill(
                      label: 'Bengaluru',
                      icon: CupertinoIcons.location_fill,
                      tone: PillTone.accent,
                    ),
                  ),
                  const SizedBox(height: 16),
                  AppField(
                    controller: _searchController,
                    placeholder: 'Places or areas',
                    search: true,
                    fill: AppColors.surface,
                    onChanged: (v) => setState(() => _searchQuery = v),
                  ),
                  const SizedBox(height: 12),
                  SegmentedSwitch(
                    labels: const ['Any price', '\$', '\$\$', '\$\$\$'],
                    selected: _prices.indexOf(_selectedPrice),
                    onChanged: (i) =>
                        setState(() => _selectedPrice = _prices[i]),
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: ChipRow(
            side: side,
            children: [
              for (final cat in _categories)
                AppChip(
                  label: cat,
                  icon: _categoryIcons[cat],
                  selected: _selectedCategory == cat,
                  onTap: () => setState(() => _selectedCategory = cat),
                ),
            ],
          ),
        ),
        if (filtered.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: EmptyState(
                icon: CupertinoIcons.map,
                title: 'No places found',
                message: 'Try another category, price or area.',
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 24, side, 0),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 250,
                mainAxisSpacing: 24,
                crossAxisSpacing: 14,
                mainAxisExtent:
                    190 + MediaQuery.textScalerOf(context).scale(48),
              ),
              delegate: SliverChildBuilderDelegate(
                (context, i) => _PlaceCard(place: filtered[i]),
                childCount: filtered.length,
              ),
            ),
          ),
        if (saved.isNotEmpty) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 36, side, 8),
            sliver: SliverToBoxAdapter(
              child: SectionTitle(
                title: 'Saved places',
                trailing: Text('${saved.length}', style: AppText.label),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: side),
            sliver: SliverList.builder(
              itemCount: saved.length,
              itemBuilder: (_, i) => _SavedPlaceTile(place: saved[i]),
            ),
          ),
        ],
        const SliverToBoxAdapter(
            child: SizedBox(height: AppLayout.navClearance)),
      ],
    );
  }
}

Color _placeTone(PlaceModel place) => switch (place.category.toLowerCase()) {
      'cafe' => AppColors.amber,
      'food' => AppColors.coral,
      'shopping' => AppColors.pink,
      'hotel' => AppColors.sky,
      _ => AppColors.mint,
    };

void _openPlace(BuildContext context, PlaceModel place) => Navigator.push(
      context,
      CupertinoPageRoute(builder: (_) => PlaceDetailScreen(placeId: place.id)),
    );

class _RatingLine extends StatelessWidget {
  final PlaceModel place;
  const _RatingLine({required this.place});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(CupertinoIcons.star_fill, size: 12, color: AppColors.ink),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            [
              place.rating.toStringAsFixed(1),
              place.priceLevel,
              if (place.isVisited) 'Visited',
            ].join('  ·  '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.label,
          ),
        ),
      ],
    );
  }
}

class _PlaceCard extends ConsumerWidget {
  final PlaceModel place;
  const _PlaceCard({required this.place});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Stack(
      children: [
        Positioned.fill(
          child: Pressable(
            onTap: () => _openPlace(context, place),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.card),
                    child: NetImage(
                      url: place.imageUrl,
                      icon: place.categoryVectorIcon,
                      tone: _placeTone(place),
                      iconSize: 34,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  place.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyStrong,
                ),
                const SizedBox(height: 3),
                _RatingLine(place: place),
              ],
            ),
          ),
        ),
        Positioned(
          top: 8,
          right: 8,
          child: RoundIconButton(
            icon: place.isSaved
                ? CupertinoIcons.heart_fill
                : CupertinoIcons.heart,
            label:
                place.isSaved ? 'Unsave ${place.name}' : 'Save ${place.name}',
            foreground: place.isSaved ? AppColors.danger : AppColors.ink,
            onTap: () =>
                ref.read(placesProvider.notifier).toggleSaved(place.id),
          ),
        ),
      ],
    );
  }
}

class _SavedPlaceTile extends StatelessWidget {
  final PlaceModel place;
  const _SavedPlaceTile({required this.place});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: () => _openPlace(context, place),
      radius: AppRadius.control,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.thumb),
              child: SizedBox.square(
                dimension: 60,
                child: NetImage(
                  url: place.imageUrl,
                  icon: place.categoryVectorIcon,
                  tone: _placeTone(place),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    place.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodyStrong,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    place.address,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.label,
                  ),
                  const SizedBox(height: 4),
                  _RatingLine(place: place),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(CupertinoIcons.chevron_right,
                color: AppColors.inkFaint, size: 16),
          ],
        ),
      ),
    );
  }
}
