import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/models/collection.dart';
import '../../../core/models/resource.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/resource_components.dart';

/// A folder in the collection's colour. The newest saved items (up to three)
/// peek out of the top, so a full folder looks different from an empty one.
class CollectionCard extends StatelessWidget {
  final CollectionModel collection;
  final List<ResourceModel> resources;
  final VoidCallback onTap;

  const CollectionCard({
    super.key,
    required this.collection,
    required this.resources,
    required this.onTap,
  });

  static double heightFor(BuildContext context) =>
      136 + MediaQuery.textScalerOf(context).scale(48);

  @override
  Widget build(BuildContext context) {
    final count = resources.length;
    return Pressable(
      onTap: onTap,
      child: Stack(
        children: [
          Positioned.fill(
            child: FolderBack(
              tone: AppColors.tone(collection.colorIndex),
              sheets: resources.take(3).toList(),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            top: 72,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              decoration: BoxDecoration(
                color: AppColors.tone(collection.colorIndex),
                borderRadius: BorderRadius.circular(AppRadius.card),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(collectionIcon(collection),
                      size: 20, color: AppColors.ink),
                  const Spacer(),
                  Text(
                    collection.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodyStrong.copyWith(fontSize: 16),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    count == 0
                        ? 'Empty'
                        : '$count ${count == 1 ? 'item' : 'items'}',
                    style: AppText.label.copyWith(
                      color: AppColors.ink.withValues(alpha: 0.72),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Back panel of a folder with sheets standing in it. The caller draws the
/// front panel over the lower part.
class FolderBack extends StatelessWidget {
  final Color tone;
  final List<ResourceModel> sheets;

  const FolderBack({super.key, required this.tone, this.sheets = const []});

  // Newest first: it sits to the right, clear of the folder tab.
  static const _tilt = [0.07, -0.06, -0.01];
  static const _shift = [0.62, -0.4, 0.12];
  static const _top = [14.0, 10.0, 2.0];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final sheetWidth = math.min(box.maxWidth * 0.52, 120.0);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              top: 28,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color.lerp(tone, AppColors.ink, 0.2),
                  borderRadius: const BorderRadius.only(
                    topRight: Radius.circular(AppRadius.card),
                    bottomLeft: Radius.circular(AppRadius.card),
                    bottomRight: Radius.circular(AppRadius.card),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 16,
              left: 0,
              child: Container(
                width: box.maxWidth * 0.42,
                height: 40,
                decoration: BoxDecoration(
                  color: Color.lerp(tone, AppColors.ink, 0.2),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(16),
                  ),
                ),
              ),
            ),
            for (final (i, sheet) in sheets.indexed.toList().reversed)
              Positioned(
                top: _top[i],
                left: (box.maxWidth - sheetWidth) / 2 * (1 + _shift[i]),
                child: Transform.rotate(
                  angle: _tilt[i],
                  child: Container(
                    width: sheetWidth,
                    height: 92,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(11),
                      child: NetImage(
                        url: sheet.thumbnailUrl,
                        icon: sheet.sourceVectorIcon,
                        tone: AppColors.sourceTone(sheet.source),
                        iconSize: 20,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
