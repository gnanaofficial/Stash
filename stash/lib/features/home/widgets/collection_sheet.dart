import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../core/models/collection.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/resource_components.dart';

class CollectionSheet extends ConsumerStatefulWidget {
  /// Set to edit a collection instead of creating one.
  final CollectionModel? existing;
  final VoidCallback? onDeleted;

  const CollectionSheet({super.key, this.existing, this.onDeleted});

  @override
  ConsumerState<CollectionSheet> createState() => _CollectionSheetState();
}

class _CollectionSheetState extends ConsumerState<CollectionSheet> {
  late final _nameController =
      TextEditingController(text: widget.existing?.name);
  late final _descController =
      TextEditingController(text: widget.existing?.description);
  late int _selectedIconIndex = widget.existing == null
      ? 0
      : collectionIcons.indexOf(collectionIcon(widget.existing!));
  late int _colorIndex =
      (widget.existing?.colorIndex ?? 0) % AppColors.tones.length;
  bool _confirmDelete = false;

  static const _toneNames = ['Lilac', 'Coral', 'Sky', 'Mint', 'Pink', 'Amber'];

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  void _save() {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;

    final col = CollectionModel(
      id: widget.existing?.id ?? const Uuid().v4(),
      name: name,
      emoji: 'icon_$_selectedIconIndex',
      colorIndex: _colorIndex,
      description: _descController.text.trim(),
      createdAt: widget.existing?.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
      tags: widget.existing?.tags,
    );

    ref.read(collectionsProvider.notifier).addCollection(col);
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    if (!_confirmDelete) {
      setState(() => _confirmDelete = true);
      return;
    }
    Navigator.pop(context);
    widget.onDeleted?.call();
    await ref
        .read(collectionsProvider.notifier)
        .deleteCollection(widget.existing!.id);
  }

  @override
  Widget build(BuildContext context) {
    final tone = AppColors.tone(_colorIndex);
    return AppSheet(
      title: widget.existing == null ? 'New collection' : 'Edit collection',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppField(
            controller: _nameController,
            placeholder: 'Name, e.g. Dev tools',
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 10),
          AppField(
            controller: _descController,
            placeholder: 'Description (optional)',
          ),
          const SizedBox(height: 24),
          Text('Color', style: AppText.label),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final (i, color) in AppColors.tones.indexed)
                Pressable(
                  onTap: () => setState(() => _colorIndex = i),
                  label: _toneNames[i],
                  selected: i == _colorIndex,
                  radius: AppRadius.pill,
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration:
                        BoxDecoration(color: color, shape: BoxShape.circle),
                    child: i == _colorIndex
                        ? const Icon(CupertinoIcons.checkmark_alt,
                            size: 20, color: AppColors.ink)
                        : null,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 24),
          Text('Icon', style: AppText.label),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final (i, icon) in collectionIcons.indexed)
                Pressable(
                  onTap: () => setState(() => _selectedIconIndex = i),
                  label: 'Icon ${i + 1}',
                  selected: i == _selectedIconIndex,
                  radius: 16,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: i == _selectedIconIndex ? tone : AppColors.canvas,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(icon, size: 20, color: AppColors.ink),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 28),
          AppButton(
            label:
                widget.existing == null ? 'Create collection' : 'Save changes',
            onTap: _save,
          ),
          if (widget.existing != null) ...[
            const SizedBox(height: 10),
            AppButton(
              label:
                  _confirmDelete ? 'Tap again to delete' : 'Delete collection',
              icon: CupertinoIcons.trash,
              style: AppButtonStyle.danger,
              onTap: _delete,
            ),
            if (_confirmDelete)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'Your saved items are kept. Anything only in here moves to Unsorted.',
                  textAlign: TextAlign.center,
                  style: AppText.label,
                ),
              ),
          ],
        ],
      ),
    );
  }
}
