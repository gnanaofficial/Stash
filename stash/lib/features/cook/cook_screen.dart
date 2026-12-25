import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/services/haptics.dart';
import '../../core/services/phone.dart';
import '../../core/services/recipe.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';

String clock(Duration left) {
  String two(int n) => n.toString().padLeft(2, '0');
  final minutes = '${two(left.inMinutes % 60)}:${two(left.inSeconds % 60)}';
  return left.inHours > 0 ? '${left.inHours}:$minutes' : minutes;
}

/// A recipe one big step at a time, readable from across the kitchen. The
/// screen stays on, and timers keep running while other steps are open.
class CookScreen extends ConsumerStatefulWidget {
  final String title;
  final Recipe recipe;
  const CookScreen({super.key, required this.title, required this.recipe});

  @override
  ConsumerState<CookScreen> createState() => _CookScreenState();
}

class _CookScreenState extends ConsumerState<CookScreen> {
  final _pages = PageController();
  final _ready = <int>{};
  int _page = 0;

  /// When each running timer ends, by step.
  final _ends = <int, DateTime>{};
  final _done = <int>{};
  Timer? _tick;
  late final Phone _phone = ref.read(phoneProvider);

  bool get _hasList => widget.recipe.ingredients.isNotEmpty;
  int get _first => _hasList ? 1 : 0;
  int get _count => widget.recipe.steps.length + _first;

  @override
  void initState() {
    super.initState();
    _phone.keepAwake(true);
  }

  @override
  void dispose() {
    _phone.keepAwake(false);
    _tick?.cancel();
    _pages.dispose();
    super.dispose();
  }

  void _toggle(int step, Duration time) {
    Haptics.tap();
    setState(() {
      _done.remove(step);
      if (_ends.remove(step) == null) _ends[step] = DateTime.now().add(time);
    });
    _tick ??= Timer.periodic(const Duration(milliseconds: 500), (_) {
      final now = DateTime.now();
      final over = [
        for (final MapEntry(key: s, value: end) in _ends.entries)
          if (!end.isAfter(now)) s,
      ];
      for (final s in over) {
        _ends.remove(s);
        _done.add(s);
        _phone.ding();
        Haptics.success();
      }
      if (_ends.isEmpty) {
        _tick?.cancel();
        _tick = null;
      }
      if (mounted) setState(() {});
    });
  }

  void _go(int page) => MediaQuery.disableAnimationsOf(context)
      ? _pages.jumpToPage(page)
      : _pages.animateToPage(page,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    final side = AppLayout.side(context, max: AppLayout.maxReading);
    final last = _page == _count - 1;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(side, 12, side, 14),
              child: PageBar(
                title: _page < _first
                    ? 'Ingredients'
                    : 'Step ${_page - _first + 1} of ${widget.recipe.steps.length}',
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: TweenAnimationBuilder(
                  tween: Tween(end: (_page + 1) / _count),
                  duration: const Duration(milliseconds: 260),
                  builder: (_, value, __) => LinearProgressIndicator(
                    value: value,
                    minHeight: 6,
                    color: AppColors.ink,
                    backgroundColor: AppColors.sunken,
                  ),
                ),
              ),
            ),
            // A timer left running on another step stays in sight.
            for (final MapEntry(key: step, value: end) in _ends.entries)
              if (step != _page - _first)
                Padding(
                  padding: EdgeInsets.fromLTRB(side, 12, side, 0),
                  child: Pressable(
                    radius: AppRadius.pill,
                    onTap: () => _go(step + _first),
                    child: StatusPill(
                      label:
                          'Step ${step + 1}: ${clock(end.difference(DateTime.now()))}',
                      icon: CupertinoIcons.timer,
                      tone: PillTone.accent,
                    ),
                  ),
                ),
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: (i) {
                  Haptics.tick();
                  setState(() => _page = i);
                },
                children: [
                  if (_hasList) _ingredientsPage(side),
                  for (final (i, step) in widget.recipe.steps.indexed)
                    _stepPage(i, step, side),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(side, 8, side, 16),
              child: Row(
                children: [
                  if (_page > 0) ...[
                    RoundIconButton(
                      icon: CupertinoIcons.arrow_left,
                      label: 'Step before',
                      size: 54,
                      onTap: () => _go(_page - 1),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: AppButton(
                      label: last
                          ? 'Done, enjoy!'
                          : _page < _first
                              ? 'Start cooking'
                              : 'Next step',
                      style: last ? AppButtonStyle.lime : AppButtonStyle.ink,
                      onTap: () =>
                          last ? Navigator.pop(context) : _go(_page + 1),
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

  Widget _ingredientsPage(double side) => ListView(
        padding: EdgeInsets.fromLTRB(side, 20, side, 20),
        children: [
          Text(
            widget.title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: AppText.title,
          ),
          const SizedBox(height: 12),
          for (final (i, item) in widget.recipe.ingredients.indexed)
            Pressable(
              radius: AppRadius.control,
              selected: _ready.contains(i),
              onTap: () => setState(
                  () => _ready.contains(i) ? _ready.remove(i) : _ready.add(i)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    Icon(
                      _ready.contains(i)
                          ? CupertinoIcons.checkmark_circle_fill
                          : CupertinoIcons.circle,
                      size: 26,
                      color: _ready.contains(i)
                          ? AppColors.ink
                          : AppColors.inkFaint,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        item,
                        style: AppText.heading.copyWith(
                          color: _ready.contains(i) ? AppColors.inkMuted : null,
                          decoration: _ready.contains(i)
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );

  Widget _stepPage(int i, RecipeStep step, double side) {
    final end = _ends[i];
    return Padding(
      padding: EdgeInsets.fromLTRB(side, 20, side, 12),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.tone(i),
          borderRadius: BorderRadius.circular(AppRadius.panel),
        ),
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight - 48),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    step.text,
                    style: AppText.display.copyWith(
                      fontSize: step.text.length > 160
                          ? 22
                          : step.text.length > 80
                              ? 28
                              : 34,
                      height: 1.2,
                    ),
                  ),
                  if (step.timer case final time?) ...[
                    const SizedBox(height: 24),
                    AppButton(
                      label: end != null
                          ? '${clock(end.difference(DateTime.now()))}, tap to stop'
                          : _done.contains(i)
                              ? 'Time is up! Start again'
                              : 'Start ${clock(time)} timer',
                      icon: CupertinoIcons.timer,
                      style: end != null
                          ? AppButtonStyle.ink
                          : AppButtonStyle.translucent,
                      onTap: () => _toggle(i, time),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
