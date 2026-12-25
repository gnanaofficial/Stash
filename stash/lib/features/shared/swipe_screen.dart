import 'dart:math';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import '../../core/providers/shared_provider.dart';
import '../../core/services/haptics.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/resource_components.dart';
import '../add/item_actions.dart';

/// Ideas said no to. Kept on this phone only: friends see votes, not refusals.
Set<String> passedIn(String collection) => {
      ...(Hive.box<dynamic>('app').get('passed/$collection') as List? ??
              const [])
          .cast<String>(),
    };

/// What [me] has not answered yet.
List<SharedItem> toDecide(SharedCollection c, String? me) {
  final passed = passedIn(c.id);
  return c.items
      .where((i) => !i.votes.contains(me) && !passed.contains(i.id))
      .toList();
}

/// Everybody in the group wants it.
bool isMatch(SharedItem item, SharedCollection c) =>
    c.members.length > 1 && c.members.keys.every(item.votes.contains);

/// One idea at a time: right for yes, left for no.
class SwipeScreen extends ConsumerStatefulWidget {
  final String id;
  const SwipeScreen({super.key, required this.id});

  @override
  ConsumerState<SwipeScreen> createState() => _SwipeScreenState();
}

class _SwipeScreenState extends ConsumerState<SwipeScreen>
    with SingleTickerProviderStateMixin {
  late final _move = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 260));
  Offset _drag = Offset.zero;
  Offset _from = Offset.zero;
  Offset _to = Offset.zero;
  SharedItem? _match;

  /// Answered here, so a slow server does not bring a card back.
  final _answered = <String>{};

  @override
  void initState() {
    super.initState();
    _move.addListener(() => setState(() => _drag =
        Offset.lerp(_from, _to, Curves.easeOutCubic.transform(_move.value))!));
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  Future<void> _slide(Offset to) async {
    _from = _drag;
    _to = to;
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _drag = to);
      return;
    }
    await _move.forward(from: 0).orCancel.catchError((_) {});
  }

  bool _busy = false;

  Future<void> _answer(SharedCollection c, SharedItem item, bool yes) async {
    if (_busy) return;
    _busy = true;
    yes ? Haptics.tap() : Haptics.tick();
    final width = MediaQuery.sizeOf(context).width;
    await _slide(Offset(yes ? width * 1.3 : -width * 1.3, _drag.dy));
    if (!mounted) return;
    _busy = false;
    setState(() {
      _answered.add(item.id);
      _drag = Offset.zero;
    });
    if (!yes) {
      await Hive.box<dynamic>('app')
          .put('passed/${c.id}', [...passedIn(c.id), item.id]);
      return;
    }
    final last = c.members.length > 1 &&
        c.members.keys.every((m) => item.votes.contains(m) || m == _me);
    if (last) {
      Haptics.success();
      setState(() => _match = item);
    }
    final answer = await ref.read(sharedProvider.notifier).vote(item);
    if (answer != SharedAnswer.ok && mounted) {
      showNotice(sharedProblem(answer));
      setState(() {
        _answered.remove(item.id);
        _match = null;
      });
    }
  }

  String? get _me => ref.read(sharedProvider).me;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(sharedProvider);
    final c = state.all.where((c) => c.id == widget.id).firstOrNull;
    final side = AppLayout.side(context, max: AppLayout.maxReading);
    final left = c == null
        ? const <SharedItem>[]
        : toDecide(c, state.me)
            .where((i) => !_answered.contains(i.id))
            .toList();
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      body: Stack(
        children: [
          SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(side, 12, side, 20),
              child: Column(
                children: [
                  PageBar(
                      title: left.isEmpty ? c?.name : '${left.length} to go'),
                  const SizedBox(height: 16),
                  if (left.isEmpty)
                    Expanded(
                      child: EmptyState(
                        icon: CupertinoIcons.hand_thumbsup,
                        title: 'You voted on everything',
                        message:
                            'See what your friends want, or go through the ones you skipped again.',
                        action: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppButton(
                              label: 'See the results',
                              onTap: () => Navigator.pop(context),
                            ),
                            if (c != null && passedIn(c.id).isNotEmpty) ...[
                              const SizedBox(height: 10),
                              AppButton(
                                label: 'Show skipped again',
                                style: AppButtonStyle.soft,
                                onTap: () async {
                                  final skipped = passedIn(c.id);
                                  await Hive.box<dynamic>('app')
                                      .delete('passed/${c.id}');
                                  if (mounted) {
                                    setState(
                                        () => _answered.removeAll(skipped));
                                  }
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  else ...[
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // The next one waits underneath.
                          if (left.length > 1)
                            Transform.scale(
                              scale: 0.93 +
                                  0.07 *
                                      min(1.0, _drag.dx.abs() / (width * 0.6)),
                              child: _VoteCard(left[1], c!),
                            ),
                          GestureDetector(
                            onPanStart: (_) => _move.stop(),
                            onPanUpdate: (d) =>
                                setState(() => _drag += d.delta),
                            onPanEnd: (d) {
                              final speed = d.velocity.pixelsPerSecond.dx;
                              final far = _drag.dx.abs() > width * 0.28 ||
                                  speed.abs() > 700 &&
                                      speed.sign == _drag.dx.sign;
                              far
                                  ? _answer(c, left.first, _drag.dx > 0)
                                  : _slide(Offset.zero);
                            },
                            child: Transform.translate(
                              offset: _drag,
                              child: Transform.rotate(
                                angle: _drag.dx / width * 0.25,
                                child: _VoteCard(left.first, c!,
                                    pull: _drag.dx / (width * 0.28)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        RoundIconButton(
                          icon: CupertinoIcons.xmark,
                          label: 'Not this one',
                          size: 68,
                          onTap: () => _answer(c, left.first, false),
                        ),
                        const SizedBox(width: 24),
                        RoundIconButton(
                          icon: CupertinoIcons.hand_thumbsup_fill,
                          label: 'I want this',
                          size: 68,
                          background: AppColors.lime,
                          onTap: () => _answer(c, left.first, true),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_match case final item?)
            Positioned.fill(
              child: _Match(
                item: item,
                people: c?.members.length ?? 0,
                onClose: () => setState(() => _match = null),
              ),
            ),
        ],
      ),
    );
  }
}

class _VoteCard extends StatelessWidget {
  final SharedItem item;
  final SharedCollection group;

  /// How far it is pulled: 1 is a yes, -1 a no.
  final double pull;
  const _VoteCard(this.item, this.group, {this.pull = 0});

  @override
  Widget build(BuildContext context) {
    final photo = item.imageUrl.isNotEmpty;
    final tone =
        item.isPlace ? AppColors.placeTone(item.category) : AppColors.sky;
    final color = photo ? Colors.white : AppColors.ink;
    final by = group.members[item.addedBy];
    final icon =
        item.isPlace ? item.toPlace().categoryVectorIcon : CupertinoIcons.link;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: tone,
        borderRadius: BorderRadius.circular(AppRadius.panel),
      ),
      // Keeps two cards of one colour apart.
      foregroundDecoration: BoxDecoration(
        border: Border.all(color: AppColors.surface, width: 4),
        borderRadius: BorderRadius.circular(AppRadius.panel),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (photo) NetImage(url: item.imageUrl, icon: icon, tone: tone),
          if (photo)
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00000000), Color(0xD9000000)],
                  stops: [0.4, 1],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (pull.abs() > 0.15)
                  Align(
                    alignment:
                        pull > 0 ? Alignment.topLeft : Alignment.topRight,
                    child: Opacity(
                      opacity: min(1, pull.abs()),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 8),
                        decoration: BoxDecoration(
                          color: pull > 0 ? AppColors.lime : AppColors.ink,
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                        ),
                        child: Text(
                          pull > 0 ? 'Yes!' : 'No',
                          style: AppText.heading.copyWith(
                              color: pull > 0 ? AppColors.ink : Colors.white),
                        ),
                      ),
                    ),
                  ),
                if (!photo && pull.abs() <= 0.15)
                  Icon(icon, size: 56, color: AppColors.ink),
                const Spacer(),
                Flexible(
                  flex: 2,
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: Text(
                      item.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.display.copyWith(color: color),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  [
                    if (item.address.isNotEmpty) item.address,
                    if (by != null) 'from $by',
                    if (item.votes.isNotEmpty)
                      '${item.votes.length} ${item.votes.length == 1 ? 'wants' : 'want'} it',
                  ].join('  \u00b7  '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body.copyWith(color: color),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Everyone wants the same place.
class _Match extends StatelessWidget {
  final SharedItem item;
  final int people;
  final VoidCallback onClose;
  const _Match(
      {required this.item, required this.people, required this.onClose});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.lime,
      child: Stack(
        children: [
          if (!MediaQuery.disableAnimationsOf(context))
            Positioned.fill(
              child: TweenAnimationBuilder(
                tween: Tween(begin: 0.0, end: 1.0),
                duration: const Duration(milliseconds: 2200),
                builder: (_, t, __) => CustomPaint(painter: _Confetti(t)),
              ),
            ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(28),
                child: Column(
                  children: [
                    TweenAnimationBuilder(
                      tween: Tween(begin: 0.6, end: 1.0),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 520),
                      curve: Curves.elasticOut,
                      builder: (_, size, child) =>
                          Transform.scale(scale: size, child: child),
                      child: Text(
                        'It\'s a match!',
                        textAlign: TextAlign.center,
                        style: AppText.display.copyWith(fontSize: 48),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      people == 2
                          ? 'You both want ${item.title}.'
                          : 'All $people of you want ${item.title}.',
                      textAlign: TextAlign.center,
                      style: AppText.heading,
                    ),
                    const SizedBox(height: 32),
                    AppButton(label: 'Keep going', onTap: onClose),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Confetti extends CustomPainter {
  final double t;
  const _Confetti(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final random = Random(7); // the same shower every time
    for (var i = 0; i < 46; i++) {
      final x = random.nextDouble() * size.width;
      final speed = 0.7 + random.nextDouble() * 0.8;
      final y =
          -40 + t * speed * (size.height + 120) - random.nextDouble() * 80;
      final paint = Paint()
        ..color = (i.isEven ? AppColors.ink : AppColors.tone(i))
            .withValues(alpha: 1 - t * t);
      canvas
        ..save()
        ..translate(x + sin(t * 6 + i) * 14, y)
        ..rotate(t * 8 * speed + i)
        ..drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: Offset.zero, width: 10, height: 16),
                const Radius.circular(3)),
            paint)
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_Confetti old) => old.t != t;
}
