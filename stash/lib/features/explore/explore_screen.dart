import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart' show Geolocator;
import '../../core/models/place.dart';
import '../../core/providers/admin_provider.dart';
import '../../core/providers/explore_provider.dart';
import '../../core/providers/places_provider.dart';
import '../../core/services/city_places.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/resource_components.dart';
import '../admin/admin_sheets.dart';
import 'city_sheet.dart';
import 'place_detail_screen.dart';

class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key});

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  String _selectedCategory = 'All';
  final _searchController = TextEditingController();
  String _searchQuery = '';
  int _price = 0;

  static const _prices = [
    'Any',
    'Free',
    '\u20b9',
    '\u20b9\u20b9',
    '\u20b9\u20b9\u20b9',
  ];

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

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<PlaceModel> _filtered(List<PlaceModel> all) {
    return all.where((p) {
      final matchCat = _selectedCategory == 'All' ||
          p.category.toLowerCase() == _selectedCategory.toLowerCase();
      final matchSearch = _searchQuery.isEmpty ||
          p.name.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          p.city.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          p.address.toLowerCase().contains(_searchQuery.toLowerCase());
      final matchPrice = _price == 0 || p.price == _prices[_price];
      return matchCat && matchPrice && matchSearch;
    }).toList();
  }

  static bool _isNear(City? city, PlaceModel p) =>
      city != null &&
      Geolocator.distanceBetween(
              city.latitude, city.longitude, p.latitude, p.longitude) <
          30000;

  @override
  Widget build(BuildContext context) {
    final explore = ref.watch(exploreProvider);
    final mine = {for (final p in ref.watch(placesProvider)) p.id: p};
    // The user's own copy knows whether a place is saved or visited.
    final filtered = _filtered([
      for (final p in [
        // Places the admins added come first, in and around this city.
        for (final p in ref.watch(appConfigProvider).places)
          if (_isNear(explore.city, p)) p,
        ...explore.places,
      ])
        (mine[p.id]?..priceLevel = p.priceLevel) ?? p,
    ]);
    final saved = mine.values.where((p) => p.isSaved).toList();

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
                  ScreenTitle(
                    title: 'Explore',
                    trailing: _CityButton(
                      city: explore.city,
                      onTap: () =>
                          showAppSheet(context, (_) => const CitySheet()),
                    ),
                  ).entrance(context),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: AppField(
                          controller: _searchController,
                          placeholder: 'Places or areas',
                          search: true,
                          fill: AppColors.surface,
                          onChanged: (v) => setState(() => _searchQuery = v),
                        ),
                      ),
                      if (ref.watch(adminProvider).isAdmin) ...[
                        const SizedBox(width: 8),
                        RoundIconButton(
                          icon: CupertinoIcons.add,
                          label: 'Add a place for everyone',
                          size: 54,
                          background: AppColors.ink,
                          foreground: Colors.white,
                          onTap: () => showAppSheet(
                              context, (_) => const AddPlaceSheet()),
                        ),
                      ],
                    ],
                  ).entrance(context, index: 1),
                  const SizedBox(height: 12),
                  SegmentedSwitch(
                    labels: _prices,
                    selected: _price,
                    onChanged: (i) => setState(() => _price = i),
                  ).entrance(context, index: 2),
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
          ).entrance(context, index: 3),
        ),
        if (explore.loading && explore.places.isEmpty)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 20, side, 0),
            sliver: const SliverToBoxAdapter(child: _Loading()),
          )
        else if (filtered.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: _emptyState(explore),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 20, side, 0),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 250,
                mainAxisSpacing: 24,
                crossAxisSpacing: 14,
                mainAxisExtent:
                    190 + MediaQuery.textScalerOf(context).scale(48),
              ),
              delegate: SliverChildBuilderDelegate(
                (context, i) => _PlaceCard(place: filtered[i]).entrance(
                  context,
                  index: i,
                  replay: (_selectedCategory, _price, filtered[i].id),
                ),
                childCount: filtered.length,
              ),
            ),
          ),
        if (saved.isNotEmpty) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 24, side, 0),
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
        if (explore.places.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(side, 28, side, 0),
              // Credit is a condition of using this data.
              child: Text(
                'Price ranges are estimates from the type of place.\n'
                'Places from \u00a9 OpenStreetMap contributors and Wikipedia.',
                style: AppText.label.copyWith(fontSize: 12),
              ),
            ),
          ),
        const SliverToBoxAdapter(
            child: SizedBox(height: AppLayout.navClearance)),
      ],
    );
  }

  Widget _emptyState(ExploreState explore) {
    if (explore.city == null) {
      return EmptyState(
        icon: CupertinoIcons.location_slash,
        title: 'Where are you?',
        message: 'Choose a city, or let Stash use your location.',
        action: AppButton(
          label: 'Choose a city',
          height: 46,
          onTap: () => showAppSheet(context, (_) => const CitySheet()),
        ),
      );
    }
    if (explore.failed) {
      return EmptyState(
        icon: CupertinoIcons.wifi_slash,
        title: 'Could not load places',
        message: 'Check your internet and try again.',
        action: AppButton(
          label: 'Try again',
          height: 46,
          onTap: () => ref.read(exploreProvider.notifier).retry(),
        ),
      );
    }
    return EmptyState(
      icon: CupertinoIcons.map,
      title: 'No places found',
      message: _price != 0
          ? 'Nothing in ${explore.city!.name} in this price range. Try another one.'
          : _searchQuery.isEmpty
              ? 'Nothing listed here in ${explore.city!.name} yet. Try another category.'
              : 'Nothing in ${explore.city!.name} matches that.',
    );
  }
}

class _CityButton extends StatelessWidget {
  final City? city;
  final VoidCallback onTap;
  const _CityButton({required this.city, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final name = city?.name ?? 'Choose city';
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 190),
      child: Pressable(
        onTap: onTap,
        radius: AppRadius.pill,
        label: 'City: $name. Change',
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: AppColors.lime,
            borderRadius: BorderRadius.circular(AppRadius.pill),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                city?.auto ?? false
                    ? CupertinoIcons.location_fill
                    : CupertinoIcons.placemark_fill,
                size: 14,
                color: AppColors.ink,
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyStrong.copyWith(fontSize: 14),
                ),
              ),
              const SizedBox(width: 6),
              const Icon(CupertinoIcons.chevron_down,
                  size: 13, color: AppColors.ink),
            ],
          ),
        ),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return _tiles();
    return _tiles()
        .animate(onPlay: (c) => c.repeat(reverse: true))
        .fade(begin: 1, end: 0.45, duration: 800.ms, curve: Curves.easeInOut);
  }

  Widget _tiles() {
    return Semantics(
      label: 'Finding places',
      child: Column(
        children: [
          for (var row = 0; row < 2; row++)
            Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: Row(
                children: [
                  for (var i = 0; i < 2; i++) ...[
                    if (i > 0) const SizedBox(width: 14),
                    Expanded(
                      child: Container(
                        height: 200,
                        decoration: BoxDecoration(
                          color: AppColors.sunken,
                          borderRadius: BorderRadius.circular(AppRadius.card),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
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
      CupertinoPageRoute(
          builder: (_) => PlaceDetailScreen(placeId: place.id, found: place)),
    );

class _PlaceLine extends StatelessWidget {
  final PlaceModel place;
  const _PlaceLine({required this.place});

  @override
  Widget build(BuildContext context) => Text(
        [
          if (place.isVisited) 'Visited',
          if (place.price.isNotEmpty) place.price,
          place.address,
        ].join('  \u00b7  '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppText.label,
      );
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
                  // Grows into the photo at the top of the place's page.
                  child: Hero(
                    tag: 'place-${place.id}',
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
                ),
                const SizedBox(height: 10),
                Text(
                  place.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyStrong,
                ),
                const SizedBox(height: 3),
                _PlaceLine(place: place),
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
            onTap: () {
              ref.read(placesProvider.notifier)
                ..remember(place)
                ..toggleSaved(place.id);
            },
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
                  _PlaceLine(place: place),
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
