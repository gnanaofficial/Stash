import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/models/resource.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/places_provider.dart';
import '../../core/providers/shared_provider.dart';
import '../../core/services/haptics.dart';
import '../../core/services/link_intake.dart';
import '../../core/services/recipe.dart';
import '../../core/services/reel_places.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/resource_components.dart' show openRecipe;
import '../browser/browser_screen.dart';
import '../explore/post_places_sheet.dart';
import '../shared/shared_sheets.dart';
import 'add_resource_sheet.dart';

/// Shared by snackbars raised from outside a screen, such as a share.
final messengerKey = GlobalKey<ScaffoldMessengerState>();

/// How far notices sit above the bottom: over the menu, and in the chat over
/// the text box too. Set by the page that has them.
double noticeLift = 96;

/// Snackbar with up to two actions, raised clear of the floating nav.
void showNotice(
  String message, {
  List<(String, VoidCallback)> actions = const [],
  Duration duration = const Duration(seconds: 6),
}) {
  final messenger = messengerKey.currentState;
  if (messenger == null) return;
  // Also drops queued ones, so a fast answer replaces "Checking link".
  messenger.clearSnackBars();
  messenger.showSnackBar(SnackBar(
    duration: duration,
    margin: EdgeInsets.fromLTRB(16, 0, 16, noticeLift),
    padding: const EdgeInsets.fromLTRB(20, 6, 8, 6),
    content: Row(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(message, maxLines: 4, overflow: TextOverflow.ellipsis),
          ),
        ),
        for (final (label, run) in actions)
          Pressable(
            feel: Haptics.tap,
            onTap: () {
              messenger.hideCurrentSnackBar();
              run();
            },
            radius: AppRadius.pill,
            label: label,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                label,
                style: AppText.bodyStrong.copyWith(color: AppColors.lime),
              ),
            ),
          ),
      ],
    ),
  ));
}

void deleteWithUndo(BuildContext context, ResourceModel item) {
  // The container outlives the screen, so Undo still works after leaving it.
  final container = ProviderScope.containerOf(context, listen: false);
  final count =
      container.read(placesProvider).where((p) => p.fromPost == item.id).length;
  final places =
      container.read(resourcesProvider.notifier).deleteResource(item.id);
  Haptics.firm();
  showNotice(
      count == 0
          ? 'Deleted'
          : 'Deleted with its $count ${count == 1 ? 'place' : 'places'}',
      actions: [
        (
          'Undo',
          () async {
            final gone = await places;
            container.read(placesProvider.notifier).putBack(gone);
            await container.read(resourcesProvider.notifier).addResource(item);
          }
        ),
      ]);
}

/// One sentence describing what happened to a sent link.
String describeIntake(IntakeResult result, String collectionName) =>
    switch (result.outcome) {
      IntakeOutcome.saved => 'Saved to $collectionName',
      IntakeOutcome.savedUnconfirmed => result.resource?.source == 'instagram'
          ? 'Saved to $collectionName. Instagram did not say what it is about, so add a few words.'
          : 'Saved to $collectionName. The site would not let me confirm the link.',
      IntakeOutcome.savedOffline =>
        'Saved. I could not check it yet and will try again.',
      IntakeOutcome.duplicate => 'Already saved in $collectionName',
      IntakeOutcome.broken => result.reason,
    };

String collectionNameOf(ProviderContainer container, ResourceModel? item) =>
    container
        .read(collectionsProvider)
        .where((c) => c.id == item?.collectionId)
        .firstOrNull
        ?.name ??
    'your vault';

class ItemMenuButton extends StatelessWidget {
  final ResourceModel item;
  const ItemMenuButton({super.key, required this.item});

  @override
  Widget build(BuildContext context) => Transform.translate(
        // The dots, not the empty circle around them, end on the page edge.
        offset: const Offset(12, 0),
        child: RoundIconButton(
          icon: CupertinoIcons.ellipsis,
          label: 'More actions',
          background: Colors.transparent,
          onTap: () => showItemActions(context, item),
        ),
      );
}

void showItemActions(BuildContext context, ResourceModel item,
    {bool inBrowser = false}) {
  final notifier = ProviderScope.containerOf(context, listen: false)
      .read(resourcesProvider.notifier);
  showAppSheet(context, (sheet) {
    Widget row(IconData icon, String title, VoidCallback run,
            {bool destructive = false}) =>
        InfoRow(
          icon: icon,
          title: title,
          inset: 0,
          destructive: destructive,
          onTap: () {
            Navigator.pop(sheet);
            run();
          },
        );
    return AppSheet(
      title: 'Item',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            item.title.isNotEmpty ? item.title : item.url,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.body.copyWith(color: AppColors.inkMuted),
          ),
          const SizedBox(height: 12),
          if (item.processingState != 'organized')
            row(CupertinoIcons.checkmark_alt, 'Looks good, mark as sorted', () {
              item.processingState = 'organized';
              notifier.addResource(item);
            }),
          row(CupertinoIcons.person_2, 'Share with friends', () {
            final shared = ProviderScope.containerOf(context, listen: false)
                .read(sharedProvider);
            showAppSheet<void>(
              context,
              (_) => shared.me == null
                  ? const StartSharedSheet()
                  : ShareItemSheet(item),
            );
          }),
          if (recipeIn(item) case final recipe?)
            row(CupertinoIcons.flame, 'Cook this',
                () => openRecipe(context, item, recipe)),
          if (placesInPost(item) case final listed?)
            row(CupertinoIcons.map, 'Show its ${listed.length} places',
                () => showPostPlaces(context, item)),
          if (!inBrowser)
            row(CupertinoIcons.arrow_up_right, 'Open',
                () => openResource(context, item)),
          row(
            CupertinoIcons.pencil,
            'Edit',
            () =>
                showAppSheet(context, (_) => AddResourceSheet(existing: item)),
          ),
          row(
            item.isFavorite ? CupertinoIcons.heart_slash : CupertinoIcons.heart,
            item.isFavorite ? 'Remove favorite' : 'Mark as favorite',
            () => notifier.toggleFavorite(item.id),
          ),
          row(CupertinoIcons.share, 'Send the link',
              () => SharePlus.instance.share(ShareParams(text: item.url))),
          row(CupertinoIcons.trash, 'Delete', () {
            deleteWithUndo(context, item);
            if (inBrowser) Navigator.pop(context);
          }, destructive: true),
        ],
      ),
    );
  });
}
