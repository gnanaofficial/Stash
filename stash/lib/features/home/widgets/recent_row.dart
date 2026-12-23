import 'package:flutter/material.dart';
import '../../../core/models/resource.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/resource_components.dart';
import '../../add/item_actions.dart';

class RecentItemsRow extends StatelessWidget {
  final List<ResourceModel> resources;

  const RecentItemsRow({super.key, required this.resources});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: ResourceCard.heightFor(context),
      child: ListView.separated(
        padding: EdgeInsets.symmetric(horizontal: AppLayout.side(context)),
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: resources.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, i) => ResourceCard(
          resource: resources[i],
          onLongPress: () => showItemActions(context, resources[i]),
        ).entrance(context, index: 6 + i),
      ),
    );
  }
}
