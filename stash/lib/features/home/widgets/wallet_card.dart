import 'package:flutter/cupertino.dart';
import '../../../core/models/collection.dart';
import '../../../core/models/resource.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/resource_components.dart';

/// A collection drawn like a bank card: its colour, its name as a woven
/// pattern, and the newest saves in the corner.
class WalletCard extends StatelessWidget {
  final CollectionModel collection;
  final List<ResourceModel> resources;
  final VoidCallback onTap;

  const WalletCard({
    super.key,
    required this.collection,
    required this.resources,
    required this.onTap,
  });

  static const double width = 292;

  static double heightFor(BuildContext context) =>
      122 + MediaQuery.textScalerOf(context).scale(52);

  @override
  Widget build(BuildContext context) {
    final count = resources.length;
    final tone = AppColors.tone(collection.colorIndex);
    final faces = resources.take(3).toList();
    return Pressable(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: ColoredBox(
          color: tone,
          child: Stack(
            children: [
              Positioned.fill(child: WovenWord(word: collection.name)),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(collectionIcon(collection),
                            size: 26, color: AppColors.ink),
                        const Spacer(),
                        for (final (i, item) in faces.indexed)
                          Align(
                            widthFactor: i == faces.length - 1 ? 1 : 0.68,
                            child: _Face(item: item),
                          ),
                      ],
                    ),
                    const Spacer(),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                count == 0
                                    ? 'Empty'
                                    : '$count ${count == 1 ? 'item' : 'items'}',
                                style: AppText.label.copyWith(
                                  color: AppColors.ink.withValues(alpha: 0.72),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                collection.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.heading,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          width: 44,
                          height: 44,
                          decoration: const BoxDecoration(
                            color: AppColors.surface,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(CupertinoIcons.arrow_right,
                              size: 18, color: AppColors.ink),
                        ),
                      ],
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

class _Face extends StatelessWidget {
  final ResourceModel item;
  const _Face({required this.item});

  @override
  Widget build(BuildContext context) => Container(
        width: 44,
        height: 44,
        padding: const EdgeInsets.all(2.5),
        decoration: const BoxDecoration(
            color: AppColors.surface, shape: BoxShape.circle),
        child: ClipOval(
          child: NetImage(
            url: item.thumbnailUrl,
            icon: item.sourceVectorIcon,
            tone: AppColors.sourceTone(item.source),
            iconSize: 16,
          ),
        ),
      );
}

/// A word repeated at a slant, barely darker than the card behind it.
class WovenWord extends StatelessWidget {
  final String word;
  const WovenWord({super.key, required this.word});

  @override
  Widget build(BuildContext context) {
    final line = List.filled(12, word.toUpperCase()).join('  ');
    return ExcludeSemantics(
      child: OverflowBox(
        maxWidth: double.infinity,
        maxHeight: double.infinity,
        child: Transform.rotate(
          angle: -0.2,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 9; i++)
                Transform.translate(
                  offset: Offset(i.isEven ? 0 : 46, 0),
                  child: Text(
                    line,
                    maxLines: 1,
                    softWrap: false,
                    textScaler: TextScaler.noScaling,
                    style: AppText.title.copyWith(
                      color: AppColors.ink.withValues(alpha: 0.055),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
