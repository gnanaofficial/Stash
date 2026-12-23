import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart' show Geolocator;
import 'package:latlong2/latlong.dart';
import '../../core/models/place.dart';
import '../../core/models/resource.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/places_provider.dart';
import '../../core/services/location_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/resource_components.dart';
import '../add/item_actions.dart';
import '../explore/place_detail_screen.dart';

/// One point on the map with everything saved there.
class MapSpot {
  final String name;
  final LatLng at;
  final List<ResourceModel> items = [];
  final PlaceModel? place;

  MapSpot(this.name, this.at, {this.place});

  int get count => items.length + (place == null ? 0 : 1);

  /// In metres, or null when the phone's position is unknown.
  double? distanceFrom(LatLng? me) => me == null
      ? null
      : Geolocator.distanceBetween(
          me.latitude, me.longitude, at.latitude, at.longitude);
}

/// Groups what is saved within about 100 metres of each other.
List<MapSpot> buildSpots(List<ResourceModel> items, List<PlaceModel> places) {
  String key(double lat, double lng) =>
      '${lat.toStringAsFixed(3)},${lng.toStringAsFixed(3)}';
  final spots = <String, MapSpot>{
    for (final p in places)
      if (p.isSaved)
        key(p.latitude, p.longitude):
            MapSpot(p.name, LatLng(p.latitude, p.longitude), place: p),
  };
  for (final r in items) {
    final (lat, lng) = (r.latitude, r.longitude);
    if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) {
      continue;
    }
    spots
        .putIfAbsent(key(lat, lng),
            () => MapSpot(r.locationName ?? 'Saved place', LatLng(lat, lng)))
        .items
        .add(r);
  }
  return spots.values.toList();
}

String distanceLabel(double metres) => metres < 950
    ? '${(metres / 50).ceil() * 50} m away'
    : metres < 9950
        ? '${(metres / 1000).toStringAsFixed(1)} km away'
        : '${(metres / 1000).round()} km away';

class LocationFeedScreen extends ConsumerStatefulWidget {
  const LocationFeedScreen({super.key});

  @override
  ConsumerState<LocationFeedScreen> createState() => _LocationFeedScreenState();
}

class _LocationFeedScreenState extends ConsumerState<LocationFeedScreen> {
  static const _india = LatLng(21.5, 79);

  final _map = MapController();
  final _searchController = TextEditingController();
  String _query = '';
  LatLng? _me;
  bool _locating = false;
  LatLng? _selected;

  @override
  void initState() {
    super.initState();
    _locate(move: false);
  }

  @override
  void dispose() {
    _map.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _locate({required bool move}) async {
    setState(() => _locating = true);
    final position = await currentPosition();
    if (!mounted) return;
    setState(() {
      _locating = false;
      if (position != null) {
        _me = LatLng(position.latitude, position.longitude);
      }
    });
    if (!move) return;
    if (_me == null) {
      showNotice('Turn on location for Stash to see where you are.');
    } else {
      setState(() => _selected = null);
      _map.move(_me!, 13);
    }
  }

  void _select(MapSpot spot) {
    final again = _selected == spot.at;
    setState(() => _selected = again ? null : spot.at);
    if (!again) {
      _map.move(spot.at, _map.camera.zoom < 13 ? 13 : _map.camera.zoom);
    }
  }

  @override
  Widget build(BuildContext context) {
    final side = AppLayout.side(context);
    final query = _query.trim().toLowerCase();
    final spots = buildSpots(
      ref.watch(resourcesProvider),
      ref.watch(placesProvider),
    )
        .where((s) =>
            query.isEmpty ||
            s.name.toLowerCase().contains(query) ||
            (s.place?.address.toLowerCase().contains(query) ?? false) ||
            s.items.any((r) => r.title.toLowerCase().contains(query)))
        .toList()
      ..sort((a, b) => _me == null
          ? a.name.compareTo(b.name)
          : a.distanceFrom(_me)!.compareTo(b.distanceFrom(_me)!));
    final listed = spots.any((s) => s.at == _selected)
        ? spots.where((s) => s.at == _selected).toList()
        : spots;
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;

    return SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, box) => Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(side, 12, side, 12),
              child: Column(
                children: [
                  ScreenTitle(
                    title: 'Nearby',
                    trailing: Text(
                      '${spots.length} ${spots.length == 1 ? 'place' : 'places'}',
                      style: AppText.label,
                    ),
                  ).entrance(context),
                  const SizedBox(height: 16),
                  AppField(
                    controller: _searchController,
                    placeholder: 'City, area or name',
                    search: true,
                    fill: AppColors.surface,
                    onChanged: (v) => setState(() {
                      _query = v;
                      _selected = null;
                    }),
                  ).entrance(context, index: 1),
                ],
              ),
            ),
            // The keyboard leaves too little room for both.
            if (!typing)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: side),
                child: SizedBox(
                  height: (box.maxHeight * 0.4).clamp(180, 420),
                  child: _buildMap(spots),
                ),
              ).entrance(context, index: 2),
            Expanded(child: _buildList(listed, side)),
          ],
        ),
      ),
    );
  }

  Widget _buildMap(List<MapSpot> spots) {
    final points = [for (final s in spots) s.at];
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              backgroundColor: AppColors.sunken,
              initialCenter: points.firstOrNull ?? _india,
              initialZoom: points.isEmpty ? 4 : 11,
              initialCameraFit: points.length > 1
                  ? CameraFit.coordinates(
                      coordinates: points,
                      padding: const EdgeInsets.all(48),
                      maxZoom: 14,
                    )
                  : null,
              minZoom: 2,
              maxZoom: 18,
              onTap: (_, __) => setState(() => _selected = null),
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.stash.stash',
                errorTileCallback: (_, __, ___) {},
              ),
              MarkerLayer(
                markers: [
                  if (_me != null)
                    Marker(
                      point: _me!,
                      width: 24,
                      height: 24,
                      child: Semantics(
                        label: 'You are here',
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFF1F6FEB),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 4),
                          ),
                        ),
                      ),
                    ),
                  // The chosen pin is drawn last so nothing covers it.
                  for (final spot in [
                    ...spots.where((s) => s.at != _selected),
                    ...spots.where((s) => s.at == _selected),
                  ])
                    Marker(
                      point: spot.at,
                      width: 48,
                      height: 48,
                      child: _Pin(
                        spot: spot,
                        selected: spot.at == _selected,
                        onTap: () => _select(spot),
                      ),
                    ),
                ],
              ),
              // Credit is a condition of using OpenStreetMap.
              Align(
                alignment: Alignment.bottomRight,
                child: Container(
                  color: const Color(0xB3FFFFFF),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(
                    '\u00a9 OpenStreetMap',
                    textScaler: TextScaler.noScaling,
                    style: AppText.label.copyWith(fontSize: 11),
                  ),
                ),
              ),
            ],
          ),
          Positioned(
            top: 10,
            right: 10,
            child: _locating
                ? Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(
                      color: AppColors.surface,
                      shape: BoxShape.circle,
                    ),
                    child:
                        const CupertinoActivityIndicator(color: AppColors.ink),
                  )
                : RoundIconButton(
                    icon: CupertinoIcons.location_fill,
                    label: 'Show where I am',
                    onTap: () => _locate(move: true),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildList(List<MapSpot> spots, double side) {
    if (spots.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 96),
        child: EmptyState(
          icon: CupertinoIcons.location,
          title: _query.isEmpty ? 'No places yet' : 'No matches',
          message: _query.isEmpty
              ? 'Save a food or travel reel and Stash puts it on the map when it says where it is.'
              : 'Nothing you saved is in that area.',
        ),
      );
    }
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(side, 20, side, AppLayout.navClearance),
      physics: const BouncingScrollPhysics(),
      itemCount: spots.length,
      itemBuilder: (context, i) {
        final spot = spots[i];
        final distance = spot.distanceFrom(_me);
        return Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Pressable(
                onTap: () => _select(spot),
                radius: AppRadius.control,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          spot.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.heading,
                        ),
                      ),
                      if (distance != null) ...[
                        const SizedBox(width: 12),
                        Text(distanceLabel(distance), style: AppText.label),
                      ],
                    ],
                  ),
                ),
              ),
              if (spot.place case final place?) _PlaceRow(place: place),
              for (final r in spot.items)
                ResourceTile(
                  resource: r,
                  subtitle: sourceLabel(r.source),
                  trailing: ItemMenuButton(item: r),
                ),
            ],
          ),
        ).entrance(context, index: 4 + i);
      },
    );
  }
}

class _Pin extends StatelessWidget {
  final MapSpot spot;
  final bool selected;
  final VoidCallback onTap;
  const _Pin({required this.spot, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final icon =
        spot.place?.categoryVectorIcon ?? spot.items.first.sourceVectorIcon;
    return Pressable(
      onTap: onTap,
      radius: AppRadius.pill,
      selected: selected,
      label: '${spot.name}, ${spot.count} saved',
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: selected ? 46 : 38,
          height: selected ? 46 : 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? AppColors.lime : AppColors.ink,
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? AppColors.ink : Colors.white,
              width: 2.5,
            ),
          ),
          child: spot.count > 1
              ? Text(
                  '${spot.count}',
                  textScaler: TextScaler.noScaling,
                  style: AppText.bodyStrong.copyWith(
                    color: selected ? AppColors.ink : Colors.white,
                  ),
                )
              : Icon(icon,
                  size: 17, color: selected ? AppColors.ink : Colors.white),
        ),
      ),
    );
  }
}

class _PlaceRow extends StatelessWidget {
  final PlaceModel place;
  const _PlaceRow({required this.place});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: () => Navigator.push(
        context,
        CupertinoPageRoute<void>(
            builder: (_) => PlaceDetailScreen(placeId: place.id)),
      ),
      radius: AppRadius.control,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.thumb),
              child: SizedBox.square(
                dimension: 60,
                child: NetImage(
                  url: place.imageUrl,
                  icon: place.categoryVectorIcon,
                  tone: AppColors.mint,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Saved in Explore', style: AppText.bodyStrong),
                  const SizedBox(height: 3),
                  Text(
                    place.address,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.label,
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
