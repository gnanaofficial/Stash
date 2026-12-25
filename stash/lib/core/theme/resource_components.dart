import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/collection.dart';
import '../models/place.dart';
import '../models/resource.dart';
import '../providers/places_provider.dart';
import '../services/recipe.dart';
import '../services/reel_places.dart';
import '../../features/browser/browser_screen.dart';
import '../../features/cook/cook_screen.dart';
import '../../features/explore/post_places_sheet.dart';
import 'app_theme.dart';
import 'components.dart';

/// Icons offered when creating a collection, stored as `icon_<index>`.
const collectionIcons = <IconData>[
  CupertinoIcons.folder_fill,
  CupertinoIcons.chevron_left_slash_chevron_right,
  CupertinoIcons.compass_fill,
  CupertinoIcons.paintbrush_fill,
  CupertinoIcons.doc_text_fill,
  CupertinoIcons.film_fill,
  CupertinoIcons.bookmark_fill,
  CupertinoIcons.star_fill,
  CupertinoIcons.shield_fill,
  CupertinoIcons.bolt_fill,
  CupertinoIcons.play_rectangle_fill,
  CupertinoIcons.camera_fill,
];

IconData collectionIcon(CollectionModel collection) {
  if (collection.emoji.startsWith('icon_')) {
    final i = int.tryParse(collection.emoji.substring(5)) ?? 0;
    return collectionIcons[i.clamp(0, collectionIcons.length - 1)];
  }
  final name = collection.name.toLowerCase();
  bool has(List<String> words) => words.any(name.contains);
  if (has(['git', 'dev', 'code'])) return collectionIcons[1];
  if (has(['food', 'spot', 'place', 'cafe'])) return collectionIcons[2];
  if (has(['design', 'ui', 'inspo', 'art'])) return collectionIcons[3];
  if (has(['learn', 'doc', 'tutorial', 'book'])) return collectionIcons[4];
  return collectionIcons[0];
}

/// Network image that fades in over a coloured tile with a fallback icon.
class NetImage extends StatelessWidget {
  final String url;
  final IconData icon;
  final Color tone;
  final double iconSize;

  const NetImage({
    super.key,
    required this.url,
    required this.icon,
    required this.tone,
    this.iconSize = 22,
  });

  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: tone,
      child: Center(child: Icon(icon, size: iconSize, color: AppColors.ink)),
    );
    if (url.isEmpty) return SizedBox.expand(child: fallback);
    return SizedBox.expand(
      child: CachedNetworkImage(
        imageUrl: url,
        fit: BoxFit.cover,
        fadeInDuration: const Duration(milliseconds: 260),
        placeholder: (_, __) => ColoredBox(color: tone),
        errorWidget: (_, __, ___) => fallback,
      ),
    );
  }
}

class ResourceThumb extends StatelessWidget {
  final ResourceModel resource;
  final double size;

  const ResourceThumb({super.key, required this.resource, this.size = 60});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.thumb),
      child: SizedBox.square(
        dimension: size,
        child: NetImage(
          url: resource.thumbnailUrl,
          icon: resource.sourceVectorIcon,
          tone: AppColors.sourceTone(resource.source),
          iconSize: size * 0.36,
        ),
      ),
    );
  }
}

/// The one list row for a saved item, used on every screen that lists them.
class ResourceTile extends StatelessWidget {
  final ResourceModel resource;
  final String? subtitle;
  final List<Widget> meta;
  final Widget? trailing;
  final VoidCallback? onTap;

  const ResourceTile({
    super.key,
    required this.resource,
    this.subtitle,
    this.meta = const [],
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Pressable(
            onTap: onTap ?? () => openResource(context, resource),
            radius: AppRadius.control,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  ResourceThumb(resource: resource),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          resource.title.isNotEmpty
                              ? resource.title
                              : resource.url,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.bodyStrong,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitle ??
                              (resource.notes.isNotEmpty
                                  ? resource.notes
                                  : resource.url),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.label,
                        ),
                        if (meta.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(spacing: 6, runSpacing: 6, children: meta),
                        ],
                        PostPlacesPill(resource),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    );
  }
}

/// How many places were saved with a post, or else are named in it.
int postPlaces(ResourceModel item, List<PlaceModel> all) {
  final saved = all.where((p) => p.fromPost == item.id).length;
  return saved > 0 ? saved : placesInPost(item)?.length ?? 0;
}

void openRecipe(BuildContext context, ResourceModel item, Recipe recipe) =>
    Navigator.push(
      context,
      CupertinoPageRoute<void>(
          builder: (_) => CookScreen(title: item.title, recipe: recipe)),
    );

/// The places or recipe inside a saved post, one tap away. Nothing for other
/// items.
class PostPlacesPill extends ConsumerWidget {
  final ResourceModel item;
  const PostPlacesPill(this.item, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final places = ref.watch(placesProvider);
    final count = postPlaces(item, places);
    if (count == 0) {
      final recipe = recipeIn(item);
      return recipe == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Pressable(
                radius: AppRadius.pill,
                onTap: () => openRecipe(context, item, recipe),
                child: const StatusPill(
                  label: 'Cook this',
                  icon: CupertinoIcons.flame_fill,
                  tone: PillTone.accent,
                ),
              ),
            );
    }
    final saved = places.any((p) => p.fromPost == item.id);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Pressable(
        radius: AppRadius.pill,
        label: 'Show its $count places',
        onTap: () => showPostPlaces(context, item),
        child: StatusPill(
          label: count == 1 ? '1 place' : '$count places',
          icon: saved ? CupertinoIcons.location_solid : CupertinoIcons.location,
          tone: saved ? PillTone.accent : PillTone.neutral,
        ),
      ),
    );
  }
}

/// Image-led card used in horizontal rows.
class ResourceCard extends StatelessWidget {
  final ResourceModel resource;
  final double width;
  final VoidCallback? onLongPress;

  const ResourceCard({
    super.key,
    required this.resource,
    this.width = 184,
    this.onLongPress,
  });

  /// Row height that fits the image plus two title lines at any text size.
  static double heightFor(BuildContext context) =>
      124 + 10 + MediaQuery.textScalerOf(context).scale(15) * 1.3 * 2 + 4;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: () => openResource(context, resource),
      onLongPress: onLongPress,
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.card),
              child: SizedBox(
                height: 124,
                child: NetImage(
                  url: resource.thumbnailUrl,
                  icon: resource.sourceVectorIcon,
                  tone: AppColors.sourceTone(resource.source),
                  iconSize: 30,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              resource.title.isNotEmpty ? resource.title : resource.url,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.bodyStrong,
            ),
          ],
        ),
      ),
    );
  }
}

StatusPill processingPill(String state) => switch (state) {
      'pending' =>
        const StatusPill(label: 'Not checked yet', tone: PillTone.warning),
      'processing' => const StatusPill(label: 'Processing'),
      'needs_review' =>
        const StatusPill(label: 'Needs review', tone: PillTone.warning),
      _ => const StatusPill(label: 'Organized', tone: PillTone.positive),
    };

String sourceLabel(String source) => switch (source.toLowerCase()) {
      'instagram' => 'Instagram',
      'youtube' => 'YouTube',
      'github' => 'GitHub',
      'pdf' => 'PDF',
      'x' || 'twitter' => 'X',
      'reddit' => 'Reddit',
      'all' => 'All',
      _ => 'Web',
    };
