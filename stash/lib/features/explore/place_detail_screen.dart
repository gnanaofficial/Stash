import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/models/place.dart';
import '../../core/providers/places_provider.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/resource_components.dart';

class PlaceDetailScreen extends ConsumerStatefulWidget {
  final String placeId;

  /// The place as found in Explore, before the user has done anything with it.
  final PlaceModel? found;

  const PlaceDetailScreen({super.key, required this.placeId, this.found});

  @override
  ConsumerState<PlaceDetailScreen> createState() => _PlaceDetailScreenState();
}

class _PlaceDetailScreenState extends ConsumerState<PlaceDetailScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.found case final found?) {
      Future.microtask(() {
        if (mounted) ref.read(placesProvider.notifier).remember(found);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final places = ref.watch(placesProvider);
    final place = places.firstWhere(
      (p) => p.id == widget.placeId,
      orElse: () => widget.found ?? defaultCuratedPlaces.first,
    );
    final allResources = ref.watch(resourcesProvider);
    final linkedResources = allResources
        .where((r) => place.linkedResourceIds.contains(r.id))
        .toList();

    final side = AppLayout.side(context, max: AppLayout.maxReading);
    final notifier = ref.read(placesProvider.notifier);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
      ),
      child: Scaffold(
        body: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: _PlaceHero(place: place)),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, 24, side, 40),
              sliver: SliverList.list(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Fact(
                        value: switch (place.category) {
                          'food' => 'Food',
                          'cafe' => 'Cafe',
                          'shopping' => 'Shopping',
                          'hotel' => 'Stay',
                          _ => 'Sight',
                        },
                        label: 'Kind',
                      ),
                      if (place.price.isNotEmpty)
                        _Fact(value: place.price, label: 'Estimated price'),
                      _Fact(value: place.city, label: 'City'),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: AppButton(
                          label: place.isSaved ? 'Saved' : 'Save place',
                          icon: place.isSaved
                              ? CupertinoIcons.heart_fill
                              : CupertinoIcons.heart,
                          style: place.isSaved
                              ? AppButtonStyle.lime
                              : AppButtonStyle.ink,
                          onTap: () => notifier.toggleSaved(place.id),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: AppButton(
                          label: place.isVisited ? 'Visited' : 'Mark visited',
                          icon: place.isVisited
                              ? CupertinoIcons.checkmark_circle_fill
                              : CupertinoIcons.checkmark_circle,
                          style: place.isVisited
                              ? AppButtonStyle.lime
                              : AppButtonStyle.soft,
                          onTap: () => notifier.markVisited(place.id),
                        ),
                      ),
                    ],
                  ),
                  if (place.notes.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    const SectionTitle(title: 'Notes'),
                    Text(
                      place.notes,
                      style: AppText.body.copyWith(color: AppColors.inkMuted),
                    ),
                  ],
                  const SizedBox(height: 20),
                  SectionTitle(
                    title: 'Linked items',
                    trailing: AppChip(
                      label: 'Link item',
                      icon: CupertinoIcons.link,
                      onTap: () => _showLinkResourceSheet(context, place),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (linkedResources.isEmpty)
                    Text(
                      'Link reels and posts about this place to keep them together.',
                      style: AppText.body.copyWith(color: AppColors.inkMuted),
                    )
                  else
                    for (final resource in linkedResources)
                      ResourceTile(
                        resource: resource,
                        subtitle: sourceLabel(resource.source),
                        trailing: RoundIconButton(
                          icon: CupertinoIcons.xmark,
                          label: 'Unlink item',
                          background: Colors.transparent,
                          foreground: AppColors.inkMuted,
                          onTap: () =>
                              notifier.unlinkResource(place.id, resource.id),
                        ),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showLinkResourceSheet(BuildContext context, PlaceModel place) {
    final allResources = ref.read(resourcesProvider);
    final notLinked = allResources
        .where((r) => !place.linkedResourceIds.contains(r.id))
        .toList();

    showAppSheet(
      context,
      (ctx) => AppSheet(
        title: 'Link an item',
        child: notLinked.isEmpty
            ? EmptyState(
                icon: CupertinoIcons.link,
                title:
                    allResources.isEmpty ? 'Nothing saved yet' : 'All linked',
                message: allResources.isEmpty
                    ? 'Save a reel or link first, then attach it here.'
                    : 'Everything you saved is already linked to this place.',
              )
            : Column(
                children: [
                  for (final r in notLinked)
                    ResourceTile(
                      resource: r,
                      subtitle: sourceLabel(r.source),
                      trailing: const Icon(CupertinoIcons.add,
                          size: 18, color: AppColors.ink),
                      onTap: () {
                        ref
                            .read(placesProvider.notifier)
                            .linkResource(place.id, r.id);
                        Navigator.pop(ctx);
                      },
                    ),
                ],
              ),
      ),
    );
  }
}

/// Full-bleed photo with the name set on it.
class _PlaceHero extends StatelessWidget {
  final PlaceModel place;
  const _PlaceHero({required this.place});

  @override
  Widget build(BuildContext context) {
    final side = AppLayout.side(context, max: AppLayout.maxReading);
    return ClipRRect(
      borderRadius:
          const BorderRadius.vertical(bottom: Radius.circular(AppRadius.panel)),
      child: SizedBox(
        height: 440,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Hero(
              tag: 'place-${place.id}',
              child: NetImage(
                url: place.imageUrl,
                icon: place.categoryVectorIcon,
                tone: const Color(0xFF39402E),
                iconSize: 64,
              ),
            ),
            // Keeps the status bar, buttons and title readable on any photo.
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x73000000),
                    Color(0x00000000),
                    Color(0x00000000),
                    Color(0xD9000000),
                  ],
                  stops: [0, 0.28, 0.45, 1],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                side,
                MediaQuery.paddingOf(context).top + 12,
                side,
                24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PageBar(
                    action: AppButton(
                      label: 'Directions',
                      icon: CupertinoIcons.arrow_up_right,
                      style: AppButtonStyle.lime,
                      height: 44,
                      onTap: () async {
                        final url = Uri.parse(
                          'https://maps.google.com/?q=${place.latitude},${place.longitude}',
                        );
                        if (await canLaunchUrl(url)) launchUrl(url);
                      },
                    ),
                  ).entrance(context, index: 7),
                  const Spacer(),
                  Semantics(
                    header: true,
                    child: Text(
                      place.name,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.display.copyWith(color: Colors.white),
                    ),
                  ).entrance(context, index: 7),
                  const SizedBox(height: 10),
                  Text(
                    place.address,
                    style:
                        AppText.body.copyWith(color: const Color(0xE6FFFFFF)),
                  ).entrance(context, index: 8),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  final String value;
  final String label;
  const _Fact({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.title.copyWith(fontSize: 26),
          ),
          const SizedBox(height: 2),
          Text(label, style: AppText.label),
        ],
      ),
    );
  }
}
