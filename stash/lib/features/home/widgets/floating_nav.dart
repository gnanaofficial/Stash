import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';

class NavItem {
  final IconData icon;
  final String label;
  const NavItem(this.icon, this.label);
}

/// Dark capsule whose active tab expands to show its name, with one tab
/// detached as its own circle.
class FloatingNav extends StatelessWidget {
  final List<NavItem> items;
  final int roundIndex;
  final int selected;
  final ValueChanged<int> onSelected;

  const FloatingNav({
    super.key,
    required this.items,
    required this.roundIndex,
    required this.selected,
    required this.onSelected,
  });

  static const double _height = 64;

  @override
  Widget build(BuildContext context) {
    final roundSelected = selected == roundIndex;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            height: _height,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: AppColors.ink,
              borderRadius: BorderRadius.circular(AppRadius.pill),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, item) in items.indexed)
                  if (i != roundIndex)
                    _NavTab(
                      item: item,
                      selected: i == selected,
                      onTap: () => onSelected(i),
                    ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Pressable(
            onTap: () => onSelected(roundIndex),
            label: items[roundIndex].label,
            selected: roundSelected,
            radius: AppRadius.pill,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: _height,
              height: _height,
              decoration: BoxDecoration(
                color: roundSelected ? AppColors.lime : AppColors.ink,
                shape: BoxShape.circle,
              ),
              child: Icon(
                items[roundIndex].icon,
                size: 22,
                color: roundSelected ? AppColors.ink : Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavTab extends StatelessWidget {
  final NavItem item;
  final bool selected;
  final VoidCallback onTap;

  const _NavTab({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.ink : Colors.white;
    return Pressable(
      onTap: onTap,
      label: item.label,
      selected: selected,
      radius: AppRadius.pill,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        height: 52,
        padding: EdgeInsets.symmetric(horizontal: selected ? 20 : 17),
        decoration: BoxDecoration(
          color: selected ? AppColors.lime : AppColors.ink,
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(item.icon, size: 21, color: color),
              if (selected) ...[
                const SizedBox(width: 8),
                Text(item.label,
                    style: AppText.bodyStrong.copyWith(color: color)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
