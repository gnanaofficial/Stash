import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Uint8List;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/models/resource.dart';
import '../../core/providers/admin_provider.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/places_provider.dart';
import '../../core/services/biometric_service.dart';
import '../../core/services/haptics.dart';
import '../../core/services/nearby_alerts.dart';
import '../../core/services/phone.dart';
import '../../core/services/prefs.dart';
import '../../core/services/supabase_service.dart';
import '../../core/services/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../add/item_actions.dart';
import '../admin/admin_screen.dart';
import '../auth/auth_screen.dart';
import '../auth/lock_screen.dart';
import '../auth/new_password_sheet.dart';
import 'name_sheet.dart';
import '../location/nearby_alerts_sheet.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  static const _chevron =
      Icon(CupertinoIcons.chevron_right, size: 16, color: AppColors.inkFaint);

  int _unsaved = 0;
  Box<dynamic> get _app => Hive.box<dynamic>('app');

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(syncProvider);
    final admin = ref.watch(adminProvider);
    final user = SupabaseService.instance.currentUser;
    final items = ref.watch(resourcesProvider);
    // Older items were stored before every reel link was recognised.
    final reels = items
        .where((r) =>
            r.type == ResourceType.reel ||
            ResourceModel.detectType(r.url) == ResourceType.reel)
        .length;
    final places = ref.watch(placesProvider).where((p) => p.isSaved).length;
    final side = AppLayout.side(context, max: AppLayout.maxReading);

    final email = user?.email ?? '';
    final name = SupabaseService.instance.displayName ?? 'Guest';

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(side, 12, side, 48),
          children: [
            const PageBar(title: 'Profile'),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppColors.lime,
                borderRadius: BorderRadius.circular(AppRadius.panel),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: AppColors.ink,
                      shape: BoxShape.circle,
                    ),
                    child: user == null
                        ? const Icon(CupertinoIcons.person_fill,
                            size: 32, color: AppColors.lime)
                        : Text(
                            name.characters.first.toUpperCase(),
                            textScaler: TextScaler.noScaling,
                            style: AppText.title.copyWith(
                              color: AppColors.lime,
                            ),
                          ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.title,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    user == null ? 'Your vault is only on this phone' : email,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body.copyWith(
                      color: AppColors.ink.withValues(alpha: 0.75),
                    ),
                  ),
                  const SizedBox(height: 28),
                  Row(
                    children: [
                      _Count(items.length, 'Saved'),
                      _Count(reels, 'Reels'),
                      _Count(places, 'Places'),
                    ],
                  ),
                ],
              ),
            ),
            if (user == null) ...[
              const SizedBox(height: 20),
              AppButton(
                label: 'Sign in or create an account',
                onTap: _signOut,
              ),
              const SizedBox(height: 12),
              Text(
                'An account backs up your vault and brings it to a new phone.',
                textAlign: TextAlign.center,
                style: AppText.label,
              ),
            ],
            if (admin.isAdmin) ...[
              const SizedBox(height: 20),
              RowGroup(
                children: [
                  InfoRow(
                    icon: CupertinoIcons.lock_shield,
                    title: 'Admin',
                    subtitle: admin.needsMe == 0
                        ? 'Add places and change settings for everyone'
                        : '${admin.needsMe} ${admin.needsMe == 1 ? 'change needs' : 'changes need'} your answer',
                    trailing: _chevron,
                    onTap: () => Navigator.push(
                      context,
                      CupertinoPageRoute<void>(
                          builder: (_) => const AdminScreen()),
                    ),
                  ),
                ],
              ).entrance(context, index: 1),
            ],
            if (user != null) ...[
              const SizedBox(height: 20),
              const SectionTitle(title: 'Account').entrance(context, index: 2),
              RowGroup(
                children: [
                  InfoRow(
                    icon: CupertinoIcons.person,
                    title: 'Your name',
                    subtitle: name,
                    trailing: _chevron,
                    onTap: () async {
                      await showAppSheet<void>(
                          context, (_) => const NameSheet());
                      if (mounted) setState(() {});
                    },
                  ),
                  InfoRow(
                    icon: CupertinoIcons.lock,
                    title: 'Change password',
                    trailing: _chevron,
                    onTap: () =>
                        showAppSheet(context, (_) => const NewPasswordSheet()),
                  ),
                  InfoRow(
                    icon: CupertinoIcons.arrow_2_circlepath,
                    title: 'Cloud backup',
                    subtitle: _syncStatus(true),
                    trailing: sync.running
                        ? const CupertinoActivityIndicator(color: AppColors.ink)
                        : null,
                    onTap: sync.running ? null : _syncNow,
                  ),
                ],
              ).entrance(context, index: 2),
            ],
            const SizedBox(height: 20),
            const SectionTitle(title: 'Settings').entrance(context, index: 3),
            RowGroup(
              children: [
                InfoRow(
                  icon: Icons.fingerprint,
                  title: 'Unlock with fingerprint',
                  subtitle:
                      'Or your face or phone PIN, each time you open Stash',
                  trailing: CupertinoSwitch(
                    value: Prefs.isOn(Prefs.fingerprint),
                    activeTrackColor: AppColors.ink,
                    onChanged: _setFingerprint,
                  ),
                ),
                if (ref.read(nearbyAlertsProvider).supported)
                  InfoRow(
                    icon: CupertinoIcons.bell,
                    title: 'Nearby alerts',
                    subtitle: 'Buzz when I\'m close to a place I saved',
                    trailing: CupertinoSwitch(
                      value: Prefs.isOn(Prefs.nearbyAlerts),
                      activeTrackColor: AppColors.ink,
                      onChanged: (on) async {
                        on
                            ? await showAppSheet<void>(
                                context, (_) => const NearbyAlertsSheet())
                            : await ref.read(nearbyAlertsProvider).turnOff();
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                _switch(
                  icon: CupertinoIcons.square_pencil,
                  title: 'Ask before saving',
                  subtitle: 'Check a shared link yourself before it is saved',
                  setting: Prefs.askFirst,
                ),
                _switch(
                  icon: CupertinoIcons.arrow_up_right_square,
                  title: 'Open links outside Stash',
                  subtitle: 'Use the phone\'s browser or the link\'s own app',
                  setting: Prefs.openOutside,
                ),
                if (user != null)
                  _switch(
                    icon: CupertinoIcons.chat_bubble_text,
                    title: 'Smart answers',
                    subtitle:
                        'Sends your question and the titles, tags and notes of related items to Groq',
                    setting: 'aiAllowed',
                  ),
                _switch(
                  icon: CupertinoIcons.sparkles,
                  title: 'Less movement',
                  subtitle: 'Turn animations off',
                  setting: Prefs.lessMotion,
                ),
                _switch(
                  icon: CupertinoIcons.waveform,
                  title: 'Vibration',
                  subtitle: 'Small taps you can feel',
                  setting: Haptics.offKey,
                  onByDefault: true,
                ),
                if (ref.read(phoneProvider).supported)
                  _switch(
                    icon: CupertinoIcons.shuffle,
                    title: 'Shake for a surprise',
                    subtitle: 'Shake the phone and Stash picks a place to go',
                    setting: Prefs.noShake,
                    onByDefault: true,
                  ),
              ],
            ).entrance(context, index: 3),
            const SizedBox(height: 20),
            const SectionTitle(title: 'Your data').entrance(context, index: 4),
            RowGroup(
              children: [
                InfoRow(
                  icon: CupertinoIcons.square_arrow_up,
                  title: 'Export my links',
                  subtitle: 'A file that opens in Excel or Google Sheets',
                  trailing: _chevron,
                  onTap: items.isEmpty ? null : _export,
                ),
                if (user != null)
                  InfoRow(
                    icon: CupertinoIcons.square_arrow_left,
                    title: _unsaved > 0
                        ? 'Tap again to sign out anyway'
                        : 'Sign out',
                    subtitle: _unsaved > 0
                        ? '$_unsaved changes are not backed up and would be lost.'
                        : null,
                    destructive: true,
                    onTap: _signOut,
                  ),
              ],
            ).entrance(context, index: 4),
          ],
        ),
      ),
    );
  }

  Widget _switch({
    required IconData icon,
    required String title,
    required String subtitle,
    required String setting,
    bool onByDefault = false, // stored as "off" when it is
  }) =>
      InfoRow(
        icon: icon,
        title: title,
        subtitle: subtitle,
        trailing: CupertinoSwitch(
          value: Prefs.isOn(setting) != onByDefault,
          activeTrackColor: AppColors.ink,
          onChanged: (on) async {
            await Prefs.set(setting, on != onByDefault);
            Haptics.tick();
            if (mounted) setState(() {});
          },
        ),
      );

  Future<void> _setFingerprint(bool on) async {
    final phone = ref.read(biometricProvider);
    if (!await phone.available()) {
      showNotice(
          'Set up a fingerprint or PIN in your phone\'s settings first.');
      return;
    }
    if (on) {
      await turnOnFingerprint(phone);
    } else if (await phone.unlock('Confirm it is you to turn this off') ==
        Unlock.ok) {
      await Prefs.set(Prefs.fingerprint, false);
    }
    if (mounted) setState(() {});
  }

  Future<void> _export() async {
    final csv =
        exportCsv(ref.read(resourcesProvider), ref.read(collectionsProvider));
    try {
      await SharePlus.instance.share(ShareParams(
        files: [
          XFile.fromData(Uint8List.fromList(csvBytes(csv)),
              mimeType: 'text/csv'),
        ],
        fileNameOverrides: ['stash-links.csv'],
      ));
    } catch (_) {
      showNotice('Could not make the file. Please try again.');
    }
  }

  String _syncStatus(bool signedIn) {
    if (!SupabaseService.instance.isInitialized) return 'Not set up yet';
    if (!signedIn) return 'Sign in to back up your vault';
    final sync = ref.read(syncProvider);
    if (sync.running) return 'Syncing';
    final waiting = ref.read(syncProvider.notifier).pendingCount;
    if (sync.failed) {
      return waiting > 0
          ? 'Could not sync. $waiting changes waiting.'
          : 'Could not sync. Tap to try again.';
    }
    final last = sync.lastSynced;
    if (last == null) return 'Tap to sync';
    final minutes = DateTime.now().difference(last).inMinutes;
    return minutes < 1
        ? 'Up to date'
        : minutes < 60
            ? 'Synced $minutes min ago'
            : 'Synced ${last.day}/${last.month}, ${TimeOfDay.fromDateTime(last).format(context)}';
  }

  Future<void> _syncNow() async {
    final ok = await ref.read(syncProvider.notifier).sync();
    showNotice(ok
        ? 'Everything is backed up'
        : 'Could not sync. Check your internet.');
  }

  Future<void> _signOut() async {
    if (SupabaseService.instance.isAuthenticated) {
      final waiting =
          await ref.read(syncProvider.notifier).leave(force: _unsaved > 0);
      if (!mounted) return;
      if (waiting > 0) {
        setState(() => _unsaved = waiting);
        return;
      }
      await SupabaseService.instance.signOut();
      await _app.delete('guest');
      await _app.delete('shared');
      // The next account on this phone chooses for itself.
      await _app.delete(Prefs.fingerprint);
      if (!mounted) return;
    } else {
      // A guest is only looking: back must return here, not close the app.
      await Navigator.push(
        context,
        CupertinoPageRoute<void>(builder: (_) => const AuthScreen()),
      );
      return;
    }
    Navigator.pushAndRemoveUntil(
      context,
      CupertinoPageRoute(builder: (_) => const AuthScreen()),
      (route) => false,
    );
  }
}

class _Count extends StatelessWidget {
  final int value;
  final String label;
  const _Count(this.value, this.label);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('$value', style: AppText.title),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.label.copyWith(
              color: AppColors.ink.withValues(alpha: 0.75),
            ),
          ),
        ],
      ),
    );
  }
}
