import 'dart:async';
import 'dart:math';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Material, MaterialType;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/explore_provider.dart';
import '../../core/providers/places_provider.dart';
import '../../core/services/city_places.dart';
import '../../core/services/day_plan.dart';
import '../../core/services/haptics.dart';
import '../../core/services/map_spots.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/resource_components.dart';
import '../assistant/plan_card.dart' show openSpot;

/// Saved places to choose from: the closest circle that holds any, without
/// those already visited while there are others.
List<MapSpot> surprisePool(List<MapSpot> spots, LatLng? me) {
  final open = spots.where(canVisit).toList();
  final fresh = open.where((s) => s.place?.isVisited != true).toList();
  final pool = fresh.isEmpty ? open : fresh;
  if (me == null) return pool;
  for (final reach in const [5000, 15000, 40000]) {
    final near = pool.where((s) => s.distanceFrom(me)! < reach).toList();
    if (near.isNotEmpty) return near;
  }
  return const [];
}

/// Picks one place, after a short drum roll of names.
class SurpriseSheet extends ConsumerStatefulWidget {
  const SurpriseSheet({super.key});

  @override
  ConsumerState<SurpriseSheet> createState() => _SurpriseSheetState();
}

class _SurpriseSheetState extends ConsumerState<SurpriseSheet> {
  final _random = Random();
  List<MapSpot>? _pool;
  LatLng? _me;
  MapSpot? _shown;
  bool _rolling = true;
  Timer? _roll;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _roll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    Future<(double, double)?> locate() async => ref.read(locateProvider)();
    final at = await locate()
        .timeout(const Duration(seconds: 8), onTimeout: () => null);
    if (!mounted) return;
    _me = at == null ? null : LatLng(at.$1, at.$2);
    final spots =
        buildSpots(ref.read(resourcesProvider), ref.read(placesProvider));
    var pool = surprisePool(spots, _me);
    if (pool.isEmpty && at != null) {
      // Nothing saved around here: a well-known sight is a surprise too.
      try {
        pool = suggestions(
            await ref
                .read(cityStoreProvider)
                .sights(City('', '', at.$1, at.$2)),
            spots);
      } catch (_) {} // offline
    }
    // Far from everything: still better than nothing.
    if (pool.isEmpty) pool = surprisePool(spots, null);
    if (!mounted) return;
    setState(() => _pool = pool);
    if (pool.isNotEmpty) _spin();
  }

  void _spin() {
    final pool = _pool!;
    final last = _rolling ? null : _shown;
    final choices =
        pool.length > 1 ? pool.where((s) => s != last).toList() : pool;
    final winner = choices[_random.nextInt(choices.length)];
    var left =
        MediaQuery.disableAnimationsOf(context) || pool.length == 1 ? 0 : 12;
    void step() {
      if (!mounted) return;
      if (left == 0) {
        Haptics.success();
        setState(() {
          _shown = winner;
          _rolling = false;
        });
        return;
      }
      Haptics.tick();
      setState(() => _shown = pool[_random.nextInt(pool.length)]);
      left--;
      // Slower and slower, like a wheel running out.
      _roll = Timer(Duration(milliseconds: 60 + (12 - left) * 14), step);
    }

    setState(() => _rolling = true);
    step();
  }

  @override
  Widget build(BuildContext context) {
    final pool = _pool;
    final spot = _shown;
    if (pool != null && pool.isEmpty) {
      return const AppSheet(
        title: 'Surprise me',
        child: EmptyState(
          icon: CupertinoIcons.shuffle,
          title: 'Nothing to pick from yet',
          message:
              'Save a few places first, or allow location so Stash can look around you.',
        ),
      );
    }
    final away = spot?.distanceFrom(_me);
    final name = spot?.name.split(',').first ?? 'Looking around you';
    final tone = spot?.place == null
        ? AppColors.sky
        : AppColors.placeTone(spot!.place!.category);
    return AppSheet(
      title: _rolling ? 'Let me think' : 'Go here!',
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              clipBehavior: Clip.antiAlias,
              height: 230,
              decoration: BoxDecoration(
                color: tone,
                borderRadius: BorderRadius.circular(AppRadius.panel),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (!_rolling &&
                      (spot?.place?.imageUrl ?? '').isNotEmpty) ...[
                    NetImage(
                      url: spot!.place!.imageUrl,
                      icon: spot.place!.categoryVectorIcon,
                      tone: tone,
                    ),
                    const ColoredBox(color: Color(0x73000000)),
                  ],
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.bottomLeft,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 300),
                              child: Text(
                                name,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.display.copyWith(
                                    color: _onPhoto ? AppColors.surface : null),
                              ),
                            ),
                          ),
                        ),
                        if (!_rolling && spot != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            [
                              if (away != null) distanceLabel(away),
                              if (spot.place?.isSaved == false)
                                'New to you'
                              else
                                'You saved this',
                            ].join('  \u00b7  '),
                            style: AppText.body.copyWith(
                                color: _onPhoto ? AppColors.surface : null),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            AppButton(
              label: 'Take me there',
              icon: CupertinoIcons.arrow_up_right,
              style: AppButtonStyle.lime,
              loading: _rolling,
              onTap: _rolling
                  ? null
                  : () => launchUrl(
                        Uri.https('www.google.com', '/maps/dir/', {
                          'api': '1',
                          'destination': spot!.place?.mapsQuery ??
                              '${spot.at.latitude},${spot.at.longitude}',
                        }),
                        mode: LaunchMode.externalApplication,
                      ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: 'Another',
                    icon: CupertinoIcons.shuffle,
                    style: AppButtonStyle.soft,
                    onTap: _rolling || pool!.length < 2 ? null : _spin,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AppButton(
                    label: 'Details',
                    style: AppButtonStyle.soft,
                    onTap: _rolling ? null : () => openSpot(context, spot!),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  bool get _onPhoto => !_rolling && (_shown?.place?.imageUrl ?? '').isNotEmpty;
}
