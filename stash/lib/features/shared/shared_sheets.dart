import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/models/place.dart';
import '../../core/models/resource.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/places_provider.dart';
import '../../core/providers/shared_provider.dart';
import '../../core/services/haptics.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../../core/theme/resource_components.dart';
import '../add/item_actions.dart';
import '../auth/auth_screen.dart';
import 'shared_screen.dart';

void inviteTo(SharedCollection c) =>
    SharePlus.instance.share(ShareParams(text: c.invite));

/// Everything to add when [item] is chosen: the places that came with it, or
/// else the link itself.
List<Map<String, Object?>> rowsOf(ResourceModel item, List<PlaceModel> places) {
  final inside = places.where((p) => p.fromPost == item.id);
  return inside.isEmpty
      ? [rowOfLink(item)]
      : [for (final p in inside) rowOfPlace(p, from: item.title)];
}

/// Starts a new shared collection, or joins one with a friend's code.
class StartSharedSheet extends ConsumerStatefulWidget {
  /// Added to the new collection straight away.
  final List<Map<String, Object?>> first;
  const StartSharedSheet({super.key, this.first = const []});

  @override
  ConsumerState<StartSharedSheet> createState() => _StartSharedSheetState();
}

class _StartSharedSheetState extends ConsumerState<StartSharedSheet> {
  final _text = TextEditingController();
  int _tab = 0;
  bool _busy = false;
  String? _problem;

  bool get _joining => _tab == 1;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final typed = _text.text.trim();
    final code = _joining ? codeIn(typed) : null;
    if (typed.isEmpty || _joining && code == null) {
      setState(() => _problem = _joining
          ? 'The code has 8 letters and numbers, like ABCD-2345.'
          : 'Give it a name first.');
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    final shared = ref.read(sharedProvider.notifier);
    final (answer, id) =
        _joining ? await shared.join(code!) : await shared.create(typed);
    if (id != null && widget.first.isNotEmpty) {
      await shared.add(id, widget.first);
    }
    if (!mounted) return;
    if (id == null) {
      Haptics.error();
      setState(() {
        _busy = false;
        _problem = sharedProblem(answer);
      });
      return;
    }
    Haptics.success();
    final navigator = Navigator.of(context)..pop();
    navigator
        .push(CupertinoPageRoute<void>(builder: (_) => SharedScreen(id: id)));
  }

  @override
  Widget build(BuildContext context) {
    final muted = AppText.body.copyWith(color: AppColors.inkMuted);
    if (ref.watch(sharedProvider).me == null) {
      return AppSheet(
        title: 'Plan it together',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Sharing needs an account, so your friends can see who added '
              'and voted for what.',
              style: muted,
            ),
            const SizedBox(height: 20),
            AppButton(
              label: 'Sign in or create an account',
              onTap: () {
                final navigator = Navigator.of(context)..pop();
                navigator.push(CupertinoPageRoute<void>(
                    builder: (_) => const AuthScreen()));
              },
            ),
          ],
        ),
      );
    }
    return AppSheet(
      title: 'Plan it together',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedSwitch(
            labels: const ['New', 'Join'],
            selected: _tab,
            background: AppColors.canvas,
            onChanged: (i) => setState(() {
              _tab = i;
              _problem = null;
              _text.clear();
            }),
          ),
          const SizedBox(height: 16),
          AppField(
            key: ValueKey(_tab),
            controller: _text,
            placeholder: _joining ? 'Code from your friend' : 'Goa trip',
            fill: AppColors.canvas,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _go(),
          ),
          const SizedBox(height: 12),
          Text(
            _problem ??
                (_joining
                    ? 'You can paste the whole invitation.'
                    : 'Invite friends next. Everyone can add places and vote, '
                        'and sees the name on your profile.'),
            style: _problem == null
                ? AppText.label
                : AppText.bodyStrong.copyWith(color: AppColors.danger),
          ),
          const SizedBox(height: 20),
          AppButton(
            label: _joining ? 'Join' : 'Create',
            loading: _busy,
            onTap: _busy ? null : _go,
          ),
        ],
      ),
    );
  }
}

/// Chooses which shared collection [item] goes into.
class ShareItemSheet extends ConsumerWidget {
  final ResourceModel item;
  const ShareItemSheet(this.item, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(sharedProvider).all;
    final rows = rowsOf(item, ref.watch(placesProvider));
    return AppSheet(
      title: rows.length > 1 ? 'Add ${rows.length} places to' : 'Add to',
      child: Column(
        children: [
          for (final c in all)
            InfoRow(
              icon: CupertinoIcons.person_2_fill,
              title: c.name,
              subtitle: sharedSummary(c),
              inset: 0,
              onTap: () async {
                Navigator.pop(context);
                final answer =
                    await ref.read(sharedProvider.notifier).add(c.id, rows);
                showNotice(answer == SharedAnswer.ok
                    ? 'Added to ${c.name}'
                    : sharedProblem(answer));
              },
            ),
          InfoRow(
            icon: CupertinoIcons.add,
            title: 'New shared collection',
            inset: 0,
            onTap: () {
              final navigator = Navigator.of(context)..pop();
              showAppSheet<void>(
                  navigator.context, (_) => StartSharedSheet(first: rows));
            },
          ),
        ],
      ),
    );
  }
}

/// Picks from the person's own vault. A post brings all its places at once.
class AddToSharedSheet extends ConsumerStatefulWidget {
  final String id;
  const AddToSharedSheet(this.id, {super.key});

  @override
  ConsumerState<AddToSharedSheet> createState() => _AddToSharedSheetState();
}

class _AddToSharedSheetState extends ConsumerState<AddToSharedSheet> {
  final _search = TextEditingController();
  final _chosen = <String, List<Map<String, Object?>>>{};
  bool _busy = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    setState(() => _busy = true);
    // Two posts can name the same place.
    final rows = {
      for (final r in _chosen.values.expand((r) => r)) r['key']: r,
    }.values.toList();
    final answer = await ref.read(sharedProvider.notifier).add(widget.id, rows);
    if (!mounted) return;
    if (answer != SharedAnswer.ok) {
      Haptics.error();
      setState(() => _busy = false);
      showNotice(sharedProblem(answer));
      return;
    }
    Haptics.success();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final places = ref.watch(placesProvider).where((p) => p.isSaved).toList();
    final posts = ref.watch(resourcesProvider);
    final there = {
      for (final c in ref.watch(sharedProvider).all)
        if (c.id == widget.id)
          for (final i in c.items) i.key
    };
    final known = {for (final r in posts) r.id};
    final query = _search.text.trim().toLowerCase();
    final options = [
      for (final p in places)
        if (!known.contains(p.fromPost))
          (
            id: p.id,
            title: p.name,
            details:
                [p.address, p.city].where((s) => s.isNotEmpty).firstOrNull ??
                    '',
            image: p.imageUrl,
            icon: p.categoryVectorIcon,
            tone: AppColors.placeTone(p.category),
            rows: [rowOfPlace(p)],
          ),
      for (final r in posts)
        if (rowsOf(r, places) case final rows)
          (
            id: r.id,
            title: r.title.isEmpty ? r.url : r.title,
            details: rows.first['latitude'] == null
                ? sourceLabel(r.source)
                : rows.length == 1
                    ? '1 place'
                    : '${rows.length} places',
            image: r.thumbnailUrl,
            icon: r.sourceVectorIcon,
            tone: AppColors.sourceTone(r.source),
            rows: rows,
          ),
    ]
        .where((o) => '${o.title} ${o.details}'.toLowerCase().contains(query))
        .where((o) => !o.rows.every((r) => there.contains(r['key'])))
        .toList();
    final count = _chosen.values.fold(0, (n, r) => n + r.length);

    return AppSheet(
      title: 'Add from your vault',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppField(
            controller: _search,
            placeholder: 'Search your vault',
            search: true,
            fill: AppColors.canvas,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          if (options.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Text(
                query.isEmpty
                    ? 'Everything you saved is here already. Save places in Explore or share a reel to Stash first.'
                    : 'Nothing you saved matches that.',
                textAlign: TextAlign.center,
                style: AppText.body.copyWith(color: AppColors.inkMuted),
              ),
            ),
          // ponytail: the first 40, search finds the rest
          for (final o in options.take(40))
            Pressable(
              radius: AppRadius.control,
              selected: _chosen.containsKey(o.id),
              onTap: () => setState(() =>
                  _chosen.remove(o.id) == null ? _chosen[o.id] = o.rows : null),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.thumb),
                      child: SizedBox.square(
                        dimension: 48,
                        child:
                            NetImage(url: o.image, icon: o.icon, tone: o.tone),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(o.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.bodyStrong),
                          const SizedBox(height: 2),
                          Text(o.details,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.label),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Icon(
                      _chosen.containsKey(o.id)
                          ? CupertinoIcons.checkmark_circle_fill
                          : CupertinoIcons.circle,
                      size: 24,
                      color: _chosen.containsKey(o.id)
                          ? AppColors.ink
                          : AppColors.inkFaint,
                    ),
                  ],
                ),
              ),
            ),
          if (options.length > 40)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('Search to find ${options.length - 40} more.',
                  textAlign: TextAlign.center, style: AppText.label),
            ),
          const SizedBox(height: 14),
          AppButton(
            label: count == 0 ? 'Choose what to add' : 'Add $count',
            loading: _busy,
            style: count == 0 ? AppButtonStyle.soft : AppButtonStyle.ink,
            onTap: count == 0 || _busy ? null : _add,
          ),
        ],
      ),
    );
  }
}

/// Who is in it, the invite code, and leaving.
class PeopleSheet extends ConsumerStatefulWidget {
  final String id;
  const PeopleSheet(this.id, {super.key});

  @override
  ConsumerState<PeopleSheet> createState() => _PeopleSheetState();
}

class _PeopleSheetState extends ConsumerState<PeopleSheet> {
  late final _name = TextEditingController();
  bool _renaming = false;

  /// Asked for once already, so the next tap means it.
  String? _sure;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _do(Future<SharedAnswer> work, {bool close = false}) async {
    final navigator = Navigator.of(context);
    final answer = await work;
    if (answer != SharedAnswer.ok) {
      showNotice(sharedProblem(answer));
    } else if (close && mounted) {
      navigator.pop();
    }
    if (mounted) setState(() => _sure = null);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(sharedProvider);
    final c = state.all.where((c) => c.id == widget.id).firstOrNull;
    if (c == null) {
      return const AppSheet(
          title: 'People', child: Text('This collection is gone.'));
    }
    final shared = ref.read(sharedProvider.notifier);
    final owner = c.ownerId == state.me;
    return AppSheet(
      title: c.name,
      trailing: owner
          ? RoundIconButton(
              icon: _renaming ? CupertinoIcons.xmark : CupertinoIcons.pencil,
              label: 'Rename',
              background: AppColors.canvas,
              onTap: () => setState(() {
                _renaming = !_renaming;
                _name.text = c.name;
              }),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_renaming) ...[
            AppField(
                controller: _name, placeholder: 'Name', fill: AppColors.canvas),
            const SizedBox(height: 10),
            AppButton(
              label: 'Save name',
              onTap: () async {
                final name = _name.text.trim();
                if (name.isEmpty) return;
                await _do(
                    shared.rename(c.id, name.characters.take(60).toString()));
                if (mounted) setState(() => _renaming = false);
              },
            ),
            const SizedBox(height: 16),
          ],
          Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 10, 14),
            decoration: BoxDecoration(
              color: AppColors.lime,
              borderRadius: BorderRadius.circular(AppRadius.card),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Invite code',
                          style: AppText.label.copyWith(color: AppColors.ink)),
                      const SizedBox(height: 2),
                      FittedBox(child: Text(c.niceCode, style: AppText.title)),
                    ],
                  ),
                ),
                RoundIconButton(
                  icon: CupertinoIcons.doc_on_doc,
                  label: 'Copy the code',
                  background: const Color(0x73FFFFFF),
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: c.niceCode));
                    showNotice('Code copied');
                  },
                ),
                const SizedBox(width: 8),
                RoundIconButton(
                  icon: CupertinoIcons.share,
                  label: 'Send the invitation',
                  background: AppColors.ink,
                  foreground: Colors.white,
                  onTap: () => inviteTo(c),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          for (final MapEntry(key: id, value: name) in c.members.entries)
            InfoRow(
              icon: CupertinoIcons.person_fill,
              title: id == state.me ? '$name (you)' : name,
              subtitle: id == c.ownerId
                  ? 'Started it'
                  : _sure == id
                      ? 'Tap again. The invite code will change too.'
                      : null,
              inset: 0,
              trailing: owner && id != state.me
                  ? RoundIconButton(
                      icon: CupertinoIcons.xmark,
                      label: 'Remove $name',
                      background: _sure == id
                          ? AppColors.dangerSoft
                          : Colors.transparent,
                      foreground:
                          _sure == id ? AppColors.danger : AppColors.inkMuted,
                      onTap: () => _sure == id
                          ? _do(shared.removeMember(c.id, id))
                          : setState(() => _sure = id),
                    )
                  : null,
            ),
          const SizedBox(height: 6),
          InfoRow(
            icon:
                owner ? CupertinoIcons.trash : CupertinoIcons.square_arrow_left,
            title: _sure == 'end'
                ? 'Tap again to be sure'
                : owner
                    ? 'Delete for everyone'
                    : 'Leave',
            subtitle: _sure != 'end'
                ? null
                : owner
                    ? 'Its places and votes are gone for good.'
                    : 'Your votes are removed. What you added stays.',
            destructive: true,
            inset: 0,
            onTap: () => _sure == 'end'
                ? _do(
                    owner
                        ? shared.delete(c.id)
                        : shared.removeMember(c.id, state.me!),
                    close: true)
                : setState(() => _sure = 'end'),
          ),
        ],
      ),
    );
  }
}
