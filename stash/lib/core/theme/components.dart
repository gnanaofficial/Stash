import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../services/haptics.dart';
import 'app_theme.dart';

export 'reveal.dart';

/// Base for everything tappable: press scale, hover tint and focus ring.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double radius;

  /// Replaces the child's own semantics. Set it when the child is icon-only.
  final String? label;
  final bool? selected;

  /// The vibration a tap gives, if any.
  final VoidCallback? feel;

  const Pressable({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.radius = AppRadius.card,
    this.label,
    this.selected,
    this.feel,
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  bool _hover = false;
  bool _focus = false;

  void _tap() {
    widget.feel?.call();
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return FocusableActionDetector(
      enabled: widget.onTap != null,
      mouseCursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _tap();
            return null;
          },
        ),
      },
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      child: Semantics(
        button: true,
        enabled: widget.onTap != null,
        selected: widget.selected,
        label: widget.label,
        excludeSemantics: widget.label != null,
        onTap: widget.label != null && widget.onTap != null ? _tap : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap == null ? null : _tap,
          onLongPress: widget.onLongPress == null
              ? null
              : () {
                  Haptics.firm();
                  widget.onLongPress!();
                },
          onTapDown: (_) => setState(() => _down = true),
          onTapUp: (_) => setState(() => _down = false),
          onTapCancel: () => setState(() => _down = false),
          child: AnimatedScale(
            scale: _down && !still ? 0.97 : 1,
            duration: const Duration(milliseconds: 130),
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 130),
              foregroundDecoration: BoxDecoration(
                color: AppColors.ink.withValues(alpha: _hover ? 0.05 : 0),
                borderRadius: BorderRadius.circular(widget.radius),
                border: Border.all(
                  width: 2,
                  color: _focus ? AppColors.ink : Colors.transparent,
                ),
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

enum AppButtonStyle { ink, lime, soft, translucent, danger }

class AppButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final AppButtonStyle style;
  final bool loading;
  final double height;

  const AppButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.style = AppButtonStyle.ink,
    this.loading = false,
    this.height = 54,
  });

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (style) {
      AppButtonStyle.ink => (AppColors.ink, Colors.white),
      AppButtonStyle.lime => (AppColors.lime, AppColors.ink),
      AppButtonStyle.soft => (AppColors.sunken, AppColors.ink),
      AppButtonStyle.translucent => (const Color(0x73FFFFFF), AppColors.ink),
      AppButtonStyle.danger => (AppColors.dangerSoft, AppColors.danger),
    };
    return Pressable(
      onTap: loading ? null : onTap,
      feel: Haptics.tap,
      radius: AppRadius.pill,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: Center(
          widthFactor: 1,
          child: loading
              ? CupertinoActivityIndicator(color: foreground)
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: 18, color: foreground),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        label,
                        style: AppText.bodyStrong.copyWith(color: foreground),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// 44px circular icon button. [label] is what screen readers announce.
class RoundIconButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color background;
  final Color foreground;
  final int badge;
  final double size;
  final VoidCallback feel;

  const RoundIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.background = AppColors.surface,
    this.foreground = AppColors.ink,
    this.badge = 0,
    this.size = 44,
    this.feel = Haptics.tick,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      feel: feel,
      radius: AppRadius.pill,
      label: badge > 0 ? '$label, $badge waiting' : label,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration:
                BoxDecoration(color: background, shape: BoxShape.circle),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              switchInCurve: Curves.easeOutBack,
              transitionBuilder: (child, value) =>
                  ScaleTransition(scale: value, child: child),
              child: Icon(icon,
                  key: ValueKey(icon), size: size * 0.45, color: foreground),
            ),
          ),
          if (badge > 0)
            Positioned(
              top: -3,
              right: -3,
              child: Container(
                constraints: const BoxConstraints(minWidth: 20),
                height: 20,
                padding: const EdgeInsets.symmetric(horizontal: 5),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.ink,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Text(
                  badge > 99 ? '99+' : '$badge',
                  textScaler: TextScaler.noScaling,
                  style: AppText.label.copyWith(
                    fontSize: 11,
                    height: 1,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Selectable filter chip.
class AppChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;
  final Color background;

  const AppChip({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.selected = false,
    this.background = AppColors.surface,
  });

  @override
  Widget build(BuildContext context) {
    final foreground = selected ? Colors.white : AppColors.ink;
    return Pressable(
      onTap: onTap,
      feel: Haptics.tick,
      radius: AppRadius.pill,
      selected: selected,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: selected ? AppColors.ink : background,
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 15, color: foreground),
              const SizedBox(width: 7),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.label.copyWith(color: foreground),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Edge-to-edge horizontal row of chips.
class ChipRow extends StatelessWidget {
  final List<Widget> children;
  final double side;

  const ChipRow({super.key, required this.children, required this.side});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.symmetric(horizontal: side),
      child: Row(
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            child,
          ],
        ],
      ),
    );
  }
}

/// Small removable token (tags, attached location).
class RemovableTag extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback onRemove;

  const RemovableTag({
    super.key,
    required this.label,
    required this.onRemove,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(
        color: AppColors.sunken,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: AppColors.ink),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: AppText.label.copyWith(color: AppColors.ink),
            ),
          ),
          Pressable(
            onTap: onRemove,
            label: 'Remove $label',
            radius: AppRadius.pill,
            child: const Padding(
              padding: EdgeInsets.fromLTRB(8, 10, 12, 10),
              child: Icon(CupertinoIcons.xmark,
                  size: 12, color: AppColors.inkMuted),
            ),
          ),
        ],
      ),
    );
  }
}

/// Two-or-more-way switch with a sliding thumb.
class SegmentedSwitch extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;
  final Color background;

  const SegmentedSwitch({
    super.key,
    required this.labels,
    required this.selected,
    required this.onChanged,
    this.background = AppColors.sunken,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment(
              labels.length == 1 ? 0 : -1 + 2 * selected / (labels.length - 1),
              0,
            ),
            child: FractionallySizedBox(
              widthFactor: 1 / labels.length,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.ink,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final (i, label) in labels.indexed)
                Expanded(
                  child: Pressable(
                    onTap: () => onChanged(i),
                    feel: i == selected ? null : Haptics.tick,
                    radius: AppRadius.pill,
                    selected: i == selected,
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 180),
                        style: AppText.bodyStrong.copyWith(
                          fontSize: 14,
                          color:
                              i == selected ? Colors.white : AppColors.inkMuted,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(label, maxLines: 1),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Text input. Use [AppColors.surface] on the canvas and
/// [AppColors.canvas] inside white sheets.
class AppField extends StatefulWidget {
  final TextEditingController controller;
  final String placeholder;
  final IconData? icon;
  final Color fill;
  final bool obscure;
  final bool search;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Iterable<String>? autofillHints;
  final bool autofocus;

  /// Grows with the text up to this many lines.
  final int maxLines;

  const AppField({
    super.key,
    required this.controller,
    required this.placeholder,
    this.icon,
    this.fill = AppColors.canvas,
    this.obscure = false,
    this.search = false,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.autofillHints,
    this.autofocus = false,
    this.maxLines = 1,
  });

  @override
  State<AppField> createState() => _AppFieldState();
}

class _AppFieldState extends State<AppField> {
  final _focus = FocusNode();
  late bool _hidden = widget.obscure;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final icon = widget.search ? CupertinoIcons.search : widget.icon;
    return CupertinoTextField(
      controller: widget.controller,
      focusNode: _focus,
      placeholder: widget.placeholder,
      placeholderStyle: AppText.body.copyWith(color: AppColors.inkMuted),
      style: AppText.body,
      cursorColor: AppColors.ink,
      obscureText: _hidden,
      minLines: 1,
      maxLines: widget.maxLines,
      // A plain keyboard keeps its Send key even when the text wraps.
      keyboardType: widget.keyboardType ??
          (widget.maxLines > 1 ? TextInputType.text : null),
      textInputAction: widget.textInputAction,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      autofillHints: widget.autofillHints,
      autofocus: widget.autofocus,
      autocorrect: !widget.obscure && widget.autofillHints == null,
      enableSuggestions: !widget.obscure,
      padding: EdgeInsets.fromLTRB(icon == null ? 18 : 10, 15, 14, 15),
      prefix: icon == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(left: 18),
              child: Icon(icon, size: 18, color: AppColors.inkMuted),
            ),
      suffix: widget.obscure
          ? Pressable(
              onTap: () => setState(() => _hidden = !_hidden),
              label: _hidden ? 'Show password' : 'Hide password',
              radius: AppRadius.pill,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Icon(
                  _hidden ? CupertinoIcons.eye : CupertinoIcons.eye_slash,
                  size: 18,
                  color: AppColors.inkMuted,
                ),
              ),
            )
          : null,
      clearButtonMode: widget.search
          ? OverlayVisibilityMode.editing
          : OverlayVisibilityMode.never,
      decoration: BoxDecoration(
        color: widget.fill,
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(
          width: 1.5,
          color: _focus.hasFocus ? AppColors.ink : Colors.transparent,
        ),
      ),
    );
  }
}

/// Large title used at the top of each tab.
class ScreenTitle extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const ScreenTitle({super.key, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              // Shrinks rather than wrapping, which would push the page down.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  title,
                  maxLines: 1,
                  style: AppText.title.copyWith(fontSize: 36),
                ),
              ),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
        ],
      ),
    );
  }
}

/// Top bar of pushed screens: back button, optional title, optional action.
class PageBar extends StatelessWidget {
  final String? title;
  final Widget? action;
  final Color buttonColor;

  const PageBar({
    super.key,
    this.title,
    this.action,
    this.buttonColor = AppColors.surface,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        RoundIconButton(
          icon: CupertinoIcons.arrow_left,
          label: 'Back',
          background: buttonColor,
          onTap: () => Navigator.pop(context),
        ),
        Expanded(
          child: title == null
              ? const SizedBox.shrink()
              : Semantics(
                  header: true,
                  child: Text(
                    title!,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.heading.copyWith(fontSize: 17),
                  ),
                ),
        ),
        action ?? const SizedBox(width: 44),
      ],
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const SectionTitle({super.key, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    // Same height with or without an action, so sections space evenly.
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: AppText.heading),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

enum PillTone { neutral, positive, warning, accent }

/// Non-interactive status label.
class StatusPill extends StatelessWidget {
  final String label;
  final IconData? icon;
  final PillTone tone;

  const StatusPill({
    super.key,
    required this.label,
    this.icon,
    this.tone = PillTone.neutral,
  });

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (tone) {
      PillTone.neutral => (AppColors.sunken, AppColors.ink),
      PillTone.positive => (AppColors.positiveSoft, AppColors.positive),
      PillTone.warning => (AppColors.warningSoft, AppColors.warning),
      PillTone.accent => (AppColors.lime, AppColors.ink),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: foreground),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.label.copyWith(fontSize: 12, color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: const BoxDecoration(
                color: AppColors.sunken,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 28, color: AppColors.ink),
            ),
            const SizedBox(height: 20),
            Text(title, textAlign: TextAlign.center, style: AppText.heading),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: AppText.body.copyWith(color: AppColors.inkMuted),
              ),
            ),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

/// White rounded group of rows with hairline separators.
class RowGroup extends StatelessWidget {
  final List<Widget> children;

  const RowGroup({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: ColoredBox(
        color: AppColors.surface,
        child: Column(
          children: [
            for (final (i, child) in children.indexed) ...[
              if (i > 0)
                const Divider(
                  height: 1,
                  thickness: 1,
                  indent: 72,
                  color: AppColors.hairline,
                ),
              child,
            ],
          ],
        ),
      ),
    );
  }
}

class InfoRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive;

  /// Space at the sides. Zero in sheets, where rows line up with the title.
  final double inset;

  const InfoRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.destructive = false,
    this.inset = 16,
  });

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: EdgeInsets.symmetric(horizontal: inset, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: destructive ? AppColors.dangerSoft : AppColors.canvas,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              size: 18,
              color: destructive ? AppColors.danger : AppColors.ink,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppText.bodyStrong.copyWith(
                    color: destructive ? AppColors.danger : AppColors.ink,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: AppText.label),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
        ],
      ),
    );
    return onTap == null ? row : Pressable(onTap: onTap, radius: 0, child: row);
  }
}

/// Opens [builder] as a bottom sheet, centred and width-limited when wide.
Future<T?> showAppSheet<T>(BuildContext context, WidgetBuilder builder) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    elevation: 0,
    backgroundColor: Colors.transparent,
    barrierColor: AppColors.ink.withValues(alpha: 0.45),
    constraints: const BoxConstraints(maxWidth: 640),
    sheetAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      reverseDuration: Duration(milliseconds: 260),
      reverseCurve: Curves.easeInCubic,
    ),
    builder: builder,
  );
}

class AppSheet extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final Widget child;

  const AppSheet({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.panel)),
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppLayout.gutter,
          10,
          AppLayout.gutter,
          20 + media.viewInsets.bottom + media.viewPadding.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.sunken,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(title,
                        style: AppText.title.copyWith(fontSize: 26)),
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 12), trailing!],
              ],
            ),
            const SizedBox(height: 20),
            child,
          ],
        ),
      ),
    );
  }
}
