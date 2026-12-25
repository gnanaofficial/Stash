import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/providers/places_provider.dart';
import '../../core/services/day_plan.dart';
import '../../core/services/haptics.dart';
import '../../core/services/map_spots.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/places_map.dart';
import '../browser/browser_screen.dart';
import '../explore/place_detail_screen.dart';
import '../story/story_painter.dart';
import '../story/story_screen.dart';

/// Opens what was saved at [spot].
void openSpot(BuildContext context, MapSpot spot) {
  final place = spot.place;
  if (place == null) {
    openResource(context, spot.items.first);
    return;
  }
  Navigator.push(
    context,
    CupertinoPageRoute<void>(
        builder: (_) => PlaceDetailScreen(placeId: place.id, found: place)),
  );
}

/// A day out: the route on a map, then each stop with its time.
class PlanCard extends ConsumerWidget {
  final DayPlan plan;
  const PlanCard(this.plan, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stops = plan.visits;
    final saved = {
      for (final p in ref.watch(placesProvider))
        if (p.isSaved) p.id
    };
    final fresh = [
      for (final s in stops)
        if (s.spot.place case final p? when !saved.contains(p.id)) p,
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.panel),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 14),
            child:
                Text(plan.title, style: AppText.title.copyWith(fontSize: 24)),
          ),
          PlacesMap(
            route: true,
            pins: {for (final (i, s) in stops.indexed) i + 1: s.spot.at},
          ),
          const SizedBox(height: 10),
          for (final stop in plan.stops)
            if (stop.meal != null)
              _row(
                mark: Container(
                  width: 32,
                  height: 32,
                  decoration: const BoxDecoration(
                    color: AppColors.sunken,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.restaurant,
                      size: 16, color: AppColors.ink),
                ),
                title: stop.name,
                details: [stop.time, 'See what is open'],
                icon: CupertinoIcons.arrow_up_right,
                onTap: () => launchUrl(stop.mealSearch,
                    mode: LaunchMode.externalApplication),
              )
            else
              _row(
                mark: NumberDot(stops.indexOf(stop) + 1),
                title: stop.name,
                details: [
                  stop.time,
                  if (stops.indexOf(stop) case final i when i > 0)
                    distanceLabel(stop.spot.distanceFrom(stops[i - 1].spot.at)!)
                        .replaceFirst('away', 'further'),
                  if (fresh.contains(stop.spot.place)) 'New',
                ],
                icon: CupertinoIcons.chevron_right,
                onTap: () => openSpot(context, stop.spot),
              ),
          const SizedBox(height: 10),
          AppButton(
            label: stops.length == 1 ? 'Directions' : 'Open the route',
            icon: CupertinoIcons.arrow_up_right,
            style: AppButtonStyle.lime,
            onTap: () =>
                launchUrl(plan.route, mode: LaunchMode.externalApplication),
          ),
          if (stops.length > 1) ...[
            const SizedBox(height: 8),
            AppButton(
              label: 'Make a story of it',
              icon: CupertinoIcons.play_rectangle,
              style: AppButtonStyle.soft,
              onTap: () => Navigator.push(
                context,
                CupertinoPageRoute<void>(
                  builder: (_) => StoryScreen(TripStory(plan.title, [
                    for (final s in stops) StoryStop(s.name, s.spot.at),
                  ])),
                ),
              ),
            ),
          ],
          if (fresh.isNotEmpty) ...[
            const SizedBox(height: 8),
            AppButton(
              label: fresh.length == 1
                  ? 'Save the new place'
                  : 'Save the ${fresh.length} new places',
              icon: CupertinoIcons.heart,
              style: AppButtonStyle.soft,
              onTap: () {
                ref.read(placesProvider.notifier).saveAll(fresh);
                Haptics.success();
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _row({
    required Widget mark,
    required String title,
    required List<String> details,
    required IconData icon,
    required VoidCallback onTap,
  }) =>
      Pressable(
        radius: AppRadius.control,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              mark,
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyStrong,
                    ),
                    const SizedBox(height: 2),
                    Text(details.join('  \u00b7  '), style: AppText.label),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(icon, size: 16, color: AppColors.inkFaint),
            ],
          ),
        ),
      );
}
