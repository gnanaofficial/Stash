import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/models/place.dart';
import '../../core/models/resource.dart';
import '../../core/providers/explore_provider.dart';
import '../../core/providers/places_provider.dart';
import '../../core/services/city_places.dart';
import '../../core/services/haptics.dart';
import '../../core/services/nearby_alerts.dart';
import '../../core/services/place_finder.dart';
import '../../core/services/prefs.dart';
import '../../core/services/reel_places.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/places_map.dart';
import '../add/item_actions.dart';
import '../location/nearby_alerts_sheet.dart';
import 'place_detail_screen.dart';

/// Opens the places named in [item], or saved with it. Does nothing when there
/// are none.
bool showPostPlaces(BuildContext context, ResourceModel item) {
  final saved = ProviderScope.containerOf(context, listen: false)
      .read(placesProvider)
      .where((p) => p.fromPost == item.id);
  // The words may have been edited since the places were saved.
  final listed = placesInPost(item) ??
      [for (final p in saved) ListedPlace(p.name, p.city)];
  if (listed.isEmpty) return false;
  showAppSheet<void>(context, (_) => PostPlacesSheet(item, listed));
  return true;
}

/// Every place a post lists, put on a map one by one and ready to save.
class PostPlacesSheet extends ConsumerStatefulWidget {
  /// The post they came from; null for a screenshot.
  final ResourceModel? item;
  final List<ListedPlace> listed;
  const PostPlacesSheet(this.item, this.listed, {super.key});

  @override
  ConsumerState<PostPlacesSheet> createState() => _PostPlacesSheetState();
}

class _PostPlacesSheetState extends ConsumerState<PostPlacesSheet> {
  /// What each lookup gave, in order. Null when the map does not have it.
  final _found = <PlaceModel?>[];
  final _skipped = <int>{};
  final _cities = <String, City?>{};
  bool _failed = false;

  bool get _busy => !_failed && _found.length < widget.listed.length;

  @override
  void initState() {
    super.initState();
    _look();
  }

  Future<void> _look() async {
    final post = '${widget.item?.title} ${widget.item?.description}';
    try {
      while (_found.length < widget.listed.length) {
        final next = widget.listed[_found.length];
        // Saved with this post already: no need to look it up again.
        final mine = ref
            .read(placesProvider)
            .where((p) =>
                widget.item != null &&
                p.fromPost == widget.item!.id &&
                sameName(next.name, p.name))
            .firstOrNull;
        if (mine != null) {
          _found.add(mine);
          if (_found.length == widget.listed.length) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) setState(() {});
            });
          }
          continue;
        }
        if (!_cities.containsKey(next.region)) {
          _cities[next.region] = await ref.read(findCityProvider)(next.region);
        }
        final city = _cities[next.region];
        final own = guessKind(next.name);
        final place = city == null
            ? null
            : await ref.read(cityPlacesProvider).named(
                  next.name,
                  city,
                  area: next.area,
                  kind: own == 'experience' ? guessKind(post) : own,
                  // A state is much wider than a city.
                  within: cityIn(next.region) == null ? 400000 : 150000,
                );
        if (!mounted) return;
        setState(() => _found.add(place));
        if (place != null) Haptics.tick();
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _save(List<PlaceModel> chosen) {
    ref.read(placesProvider.notifier).saveAll(chosen, widget.item?.id);
    Haptics.success();
    final app = Navigator.of(context, rootNavigator: true);
    showNotice(
      'Saved ${chosen.length == 1 ? '1 place' : '${chosen.length} places'}. Find them in Nearby.',
      actions: [
        if (ref.read(nearbyAlertsProvider).supported &&
            Prefs.neverAsked(Prefs.nearbyAlerts))
          (
            'Alert me',
            () => showAppSheet<void>(
                app.context, (_) => const NearbyAlertsSheet())
          ),
      ],
    );
    app.pop();
  }

  @override
  Widget build(BuildContext context) {
    final saved = {
      for (final p in ref.watch(placesProvider))
        if (p.isSaved) p.id
    };
    final chosen = [
      for (final (i, p) in _found.indexed)
        if (p != null && !_skipped.contains(i) && !saved.contains(p.id)) p,
    ];
    final onMap = _found.nonNulls.length;
    return AppSheet(
      title: [
        widget.listed.length == 1
            ? '1 place'
            : '${widget.listed.length} places',
        if (widget.item != null) 'in this post',
      ].join(' '),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlacesMap(pins: {
            for (final (i, p) in _found.indexed)
              if (p != null) i + 1: LatLng(p.latitude, p.longitude),
          }),
          const SizedBox(height: 12),
          for (final (i, listed) in widget.listed.indexed)
            _row(i, listed, saved),
          const SizedBox(height: 16),
          if (_failed) ...[
            Text(
              'Could not reach the map. Check your internet.',
              textAlign: TextAlign.center,
              style: AppText.label,
            ),
            const SizedBox(height: 12),
            AppButton(
              label: 'Try again',
              style: AppButtonStyle.soft,
              onTap: () {
                setState(() => _failed = false);
                _look();
              },
            ),
            const SizedBox(height: 10),
          ],
          if (chosen.isNotEmpty || _busy)
            AppButton(
              label: _busy
                  ? 'Finding them'
                  : 'Save ${chosen.length == 1 ? '1 place' : '${chosen.length} places'}',
              icon: CupertinoIcons.heart_fill,
              loading: _busy,
              onTap: _busy ? null : () => _save(chosen),
            )
          else if (!_failed)
            Text(
              onMap == 0
                  ? 'The map does not have these. Tap one to search for it in Google Maps.'
                  : saved.containsAll(_found.nonNulls.map((p) => p.id))
                      ? 'Saved already. Tap one to open it.'
                      : 'Choose the places you want to save.',
              textAlign: TextAlign.center,
              style: AppText.label,
            ),
        ],
      ),
    );
  }

  Widget _row(int i, ListedPlace listed, Set<String> saved) {
    final looked = i < _found.length;
    final place = looked ? _found[i] : null;
    final mine = saved.contains(place?.id);
    final on = place != null && !mine && !_skipped.contains(i);
    return Pressable(
      radius: AppRadius.control,
      selected: on || mine,
      onTap: !looked
          ? null
          : () {
              if (mine) {
                Navigator.push(
                  context,
                  CupertinoPageRoute<void>(
                      builder: (_) => PlaceDetailScreen(placeId: place!.id)),
                );
                return;
              }
              if (place == null) {
                launchUrl(
                  Uri.https('www.google.com', '/maps/search/', {
                    'api': '1',
                    'query': [listed.name, listed.area, listed.region]
                        .where((s) => s.isNotEmpty)
                        .join(', '),
                  }),
                  mode: LaunchMode.externalApplication,
                );
                return;
              }
              setState(() => on ? _skipped.add(i) : _skipped.remove(i));
            },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            NumberDot(i + 1, faded: place == null),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(listed.name, style: AppText.bodyStrong),
                  const SizedBox(height: 2),
                  Text(
                    switch (place) {
                      null when !looked => 'Finding it',
                      null => 'Not on the map. Tap to search Google Maps',
                      PlaceModel(isRough: true) =>
                        'Somewhere in ${place.address}',
                      _ => place.address,
                    },
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.label,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (!looked && !_failed && i == _found.length)
              const CupertinoActivityIndicator(radius: 9, color: AppColors.ink)
            else if (mine)
              Text('Saved', style: AppText.label)
            else if (place != null)
              Icon(
                on
                    ? CupertinoIcons.checkmark_circle_fill
                    : CupertinoIcons.circle,
                size: 24,
                color: on ? AppColors.ink : AppColors.inkFaint,
              )
            else if (looked)
              const Icon(CupertinoIcons.arrow_up_right,
                  size: 18, color: AppColors.inkMuted),
          ],
        ),
      ),
    );
  }
}
