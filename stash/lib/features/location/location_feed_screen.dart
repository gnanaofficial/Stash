import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../../core/models/place.dart';
import '../../core/models/resource.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/places_provider.dart';
import '../../core/services/location_service.dart';
import '../../core/services/map_spots.dart';
import '../../core/services/nearby_alerts.dart';
import '../../core/services/prefs.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/grow_route.dart';
import '../../core/theme/resource_components.dart';
import '../add/item_actions.dart';
import '../explore/place_detail_screen.dart';
import 'nearby_alerts_sheet.dart';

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
          if (ref.read(nearbyAlertsProvider).supported &&
              !Prefs.isOn(Prefs.nearbyAlerts))
            Positioned(
              top: 10,
              right: 62,
              child: RoundIconButton(
                icon: CupertinoIcons.bell,
                label: 'Turn on nearby alerts',
                onTap: () async {
                  await showAppSheet<void>(
                      context, (_) => const NearbyAlertsSheet());
                  if (mounted) setState(() {});
                },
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
    // Places that came with one post stay together, where the nearest one is.
    final posts = {for (final r in ref.watch(resourcesProvider)) r.id: r};
    final groups = <String, List<MapSpot>>{};
    for (final s in spots) {
      final post = s.place?.fromPost;
      if (posts.containsKey(post)) (groups[post!] ??= []).add(s);
    }
    groups.removeWhere((_, of) => of.length < 2);
    final entries = <Object>{
      for (final s in spots)
        groups.containsKey(s.place?.fromPost) ? posts[s.place!.fromPost]! : s,
    }.toList();
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(side, 20, side, AppLayout.navClearance),
      physics: const BouncingScrollPhysics(),
      itemCount: entries.length,
      itemBuilder: (context, i) {
        final entry = entries[i];
        if (entry is ResourceModel) {
          return _PostGroup(
            key: ValueKey(entry.id),
            post: entry,
            spots: groups[entry.id]!,
            me: _me,
          ).entrance(context, index: 4 + i);
        }
        final spot = entry as MapSpot;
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

/// A post and the places that came with it: one save, opened by a tap.
class _PostGroup extends StatefulWidget {
  final ResourceModel post;
  final List<MapSpot> spots;
  final LatLng? me;
  const _PostGroup(
      {super.key, required this.post, required this.spots, required this.me});

  @override
  State<_PostGroup> createState() => _PostGroupState();
}

class _PostGroupState extends State<_PostGroup> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final near = widget.spots.first.distanceFrom(widget.me);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Pressable(
            onTap: () => setState(() => _open = !_open),
            radius: AppRadius.control,
            selected: _open,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  ResourceThumb(resource: widget.post),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.post.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.bodyStrong,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          [
                            '${widget.spots.length} places',
                            if (near != null) 'nearest ${distanceLabel(near)}',
                          ].join('  \u00b7  '),
                          style: AppText.label,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: const Icon(CupertinoIcons.chevron_down,
                        size: 18, color: AppColors.inkMuted),
                  ),
                ],
              ),
            ),
          ),
          if (_open)
            Padding(
              padding: const EdgeInsets.only(left: 20),
              child: Column(
                children: [
                  for (final s in widget.spots)
                    _PlaceRow(place: s.place!, named: true),
                ],
              ),
            ),
        ],
      ),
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

  /// Shows its name, when nothing above it does.
  final bool named;
  const _PlaceRow({required this.place, this.named = false});

  @override
  Widget build(BuildContext context) {
    return GrowTap(
      radius: AppRadius.thumb,
      page: (_) => PlaceDetailScreen(placeId: place.id),
      builder: (context, photo, open) => Pressable(
        onTap: open,
        radius: AppRadius.control,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              ClipRRect(
                key: photo,
                borderRadius: BorderRadius.circular(AppRadius.thumb),
                child: SizedBox.square(
                  dimension: 60,
                  child: NetImage(
                    url: place.imageUrl,
                    icon: place.categoryVectorIcon,
                    tone: AppColors.placeTone(place.category),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      named
                          ? place.name
                          : place.fromPost == null
                              ? 'Saved in Explore'
                              : 'Saved from a post',
                      style: AppText.bodyStrong,
                    ),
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
      ),
    );
  }
}
