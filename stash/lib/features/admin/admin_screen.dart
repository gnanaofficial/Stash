import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Scaffold;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/admin_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../add/item_actions.dart';
import 'admin_sheets.dart';

/// Only reachable by admins. Hiding it is for tidiness: the server refuses
/// everyone else anyway.
class AdminScreen extends ConsumerStatefulWidget {
  const AdminScreen({super.key});

  @override
  ConsumerState<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends ConsumerState<AdminScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(_refresh);
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    await Future.wait([
      ref.read(adminProvider.notifier).refresh(),
      ref.read(appConfigProvider.notifier).refresh(),
    ]);
  }

  void _add() => showAppSheet(
        context,
        (sheet) {
          void open(Widget next) {
            Navigator.pop(sheet);
            showAppSheet(context, (_) => next);
          }

          return AppSheet(
            title: 'Add for everyone',
            child: Column(
              children: [
                InfoRow(
                  icon: CupertinoIcons.placemark,
                  title: 'A place',
                  subtitle: 'Shown in Explore near that city',
                  inset: 0,
                  onTap: () => open(const AddPlaceSheet()),
                ),
                InfoRow(
                  icon: CupertinoIcons.speaker_2,
                  title: 'An announcement',
                  subtitle: 'Shown at the top of Home',
                  inset: 0,
                  onTap: () =>
                      open(const SettingSheet.announcement(initial: '')),
                ),
              ],
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final admin = ref.watch(adminProvider);
    final config = ref.watch(appConfigProvider);
    final side = AppLayout.side(context, max: AppLayout.maxReading);
    var row = 0;
    Widget next(Widget child) => child.entrance(context, index: row++);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics()),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, 12, side, 0),
              sliver: SliverToBoxAdapter(
                child: PageBar(
                  title: 'Admin',
                  action: RoundIconButton(
                    icon: CupertinoIcons.add,
                    label: 'Add for everyone',
                    background: AppColors.ink,
                    foreground: AppColors.surface,
                    onTap: _add,
                  ),
                ),
              ),
            ),
            CupertinoSliverRefreshControl(onRefresh: _refresh),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, 12, side, 48),
              sliver: SliverList.list(
                children: [
                  next(const SectionTitle(title: 'Waiting for approval')),
                  if (admin.waiting.isEmpty)
                    next(Text(
                      'Nothing is waiting. A change applies when every admin '
                      'accepts it, or when someone enters the secret code.',
                      style: AppText.body.copyWith(color: AppColors.inkMuted),
                    ))
                  else
                    for (final change in admin.waiting)
                      Padding(
                        key: ValueKey(change.id),
                        padding: const EdgeInsets.only(bottom: 12),
                        child: next(_ChangeCard(change: change, admin: admin)),
                      ),
                  SizedBox(height: admin.waiting.isEmpty ? 20 : 8),
                  next(const SectionTitle(title: 'Settings for everyone')),
                  next(RowGroup(
                    children: [
                      InfoRow(
                        icon: CupertinoIcons.speaker_2,
                        title: 'Announcement',
                        subtitle: config.announcement.isEmpty
                            ? 'None'
                            : config.announcement,
                        onTap: () => showAppSheet(
                          context,
                          (_) => SettingSheet.announcement(
                              initial: config.announcement),
                        ),
                      ),
                      InfoRow(
                        icon: CupertinoIcons.chat_bubble_text,
                        title: 'AI answers',
                        subtitle: config.smartAnswers ? 'On' : 'Off',
                        // The switch moves only once the change is accepted.
                        trailing: CupertinoSwitch(
                          value: config.smartAnswers,
                          activeTrackColor: AppColors.ink,
                          onChanged: (on) => proposeChange(context, 'setting',
                              {'key': 'smart_answers', 'value': on}),
                        ),
                      ),
                      InfoRow(
                        icon: CupertinoIcons.number,
                        title: 'AI questions a day',
                        subtitle: '${config.aiDailyLimit} for each person',
                        onTap: () => showAppSheet(
                          context,
                          (_) => SettingSheet.aiLimit(
                              initial: '${config.aiDailyLimit}'),
                        ),
                      ),
                    ],
                  )),
                  const SizedBox(height: 20),
                  next(SectionTitle(
                    title: 'Places you added',
                    trailing: AppChip(
                      label: 'Add place',
                      icon: CupertinoIcons.add,
                      onTap: () =>
                          showAppSheet(context, (_) => const AddPlaceSheet()),
                    ),
                  )),
                  const SizedBox(height: 4),
                  if (config.places.isEmpty)
                    next(Text(
                      'None yet. Places you add show first in Explore.',
                      style: AppText.body.copyWith(color: AppColors.inkMuted),
                    ))
                  else
                    next(RowGroup(
                      children: [
                        for (final place in config.places)
                          InfoRow(
                            icon: place.categoryVectorIcon,
                            title: place.name,
                            subtitle: place.address,
                            trailing: RoundIconButton(
                              icon: CupertinoIcons.trash,
                              label: 'Remove ${place.name}',
                              background: AppColors.canvas,
                              onTap: () =>
                                  proposeChange(context, 'remove_place', {
                                'id': place.id.replaceFirst('stash_', ''),
                                'name': place.name,
                              }),
                            ),
                          ),
                      ],
                    )),
                  const SizedBox(height: 20),
                  next(SectionTitle(
                    title: 'Admins',
                    trailing:
                        Text('${admin.admins.length}', style: AppText.label),
                  )),
                  next(RowGroup(
                    children: [
                      for (final MapEntry(key: id, value: name)
                          in admin.admins.entries)
                        InfoRow(
                          icon: CupertinoIcons.person,
                          title: name,
                          subtitle: id == admin.me ? 'You' : null,
                        ),
                    ],
                  )),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChangeCard extends ConsumerStatefulWidget {
  final AdminChange change;
  final AdminState admin;
  const _ChangeCard({required this.change, required this.admin});

  @override
  ConsumerState<_ChangeCard> createState() => _ChangeCardState();
}

class _ChangeCardState extends ConsumerState<_ChangeCard> {
  bool _busy = false;

  Future<void> _decide(
      Future<AdminResult> Function(AdminNotifier) work, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    final result = await work(ref.read(adminProvider.notifier));
    showNotice(switch (result) {
      AdminResult.applied => 'Changed for everyone',
      AdminResult.gone => 'This change was already decided',
      AdminResult.failed => 'Could not reach the server. Try again.',
      _ => done,
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final change = widget.change;
    final admins = widget.admin.admins;
    final accepted = change.acceptedBy.where(admins.containsKey).length;
    final mine = change.acceptedBy.contains(widget.admin.me);
    final alone = admins.length < 2;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(change.summary, style: AppText.heading.copyWith(fontSize: 17)),
          const SizedBox(height: 6),
          Text(
            'Asked by ${admins[change.createdBy] ?? 'a former admin'}',
            style: AppText.label,
          ),
          const SizedBox(height: 14),
          // One segment for each admin who has to accept.
          Row(
            children: [
              for (var i = 0; i < admins.length; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    height: 6,
                    decoration: BoxDecoration(
                      color: i < accepted ? AppColors.lime : AppColors.sunken,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Text(
            alone
                ? 'You are the only admin, so this needs the secret code.'
                : '$accepted of ${admins.length} admins accepted',
            style: AppText.label,
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              if (!mine) ...[
                Expanded(
                  child: AppButton(
                    label: 'Accept',
                    height: 46,
                    loading: _busy,
                    onTap: () => _decide((n) => n.accept(change.id),
                        'Accepted. Waiting for the others.'),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: AppButton(
                  label: 'Use code',
                  height: 46,
                  style: mine ? AppButtonStyle.ink : AppButtonStyle.soft,
                  onTap: () => showAppSheet(
                      context, (_) => CodeSheet(changeId: change.id)),
                ),
              ),
              const SizedBox(width: 8),
              RoundIconButton(
                icon: CupertinoIcons.xmark,
                label: 'Reject this change',
                size: 46,
                background: AppColors.dangerSoft,
                foreground: AppColors.danger,
                onTap: () =>
                    _decide((n) => n.reject(change.id), 'Change rejected'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
