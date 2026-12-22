import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import '../../core/services/cloudflare_r2_service.dart';
import '../../core/services/supabase_service.dart';
import '../../core/services/sync_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../add/item_actions.dart';
import '../auth/auth_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  static const _chevron =
      Icon(CupertinoIcons.chevron_right, size: 16, color: AppColors.inkFaint);

  int _unsaved = 0;
  Box<dynamic> get _app => Hive.box<dynamic>('app');

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(syncProvider);
    final supabase = SupabaseService.instance;
    final r2 = CloudflareR2Service.instance;
    final user = supabase.currentUser;
    final side = AppLayout.side(context, max: AppLayout.maxReading);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(side, 12, side, 48),
          children: [
            const PageBar(title: 'Settings'),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.lime,
                borderRadius: BorderRadius.circular(AppRadius.card),
              ),
              child: Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: AppColors.ink,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      user?.email?.substring(0, 1).toUpperCase() ?? 'G',
                      style: AppText.heading.copyWith(color: AppColors.lime),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user?.email ?? 'Guest',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.heading,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          user != null
                              ? 'Backed up to your account'
                              : 'Saved on this device only',
                          style: AppText.label.copyWith(
                            color: AppColors.ink.withValues(alpha: 0.75),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            _title('Storage'),
            RowGroup(
              children: [
                InfoRow(
                  icon: CupertinoIcons.cloud_upload,
                  title: 'Cloudflare R2',
                  subtitle: r2.isConfigured ? 'Connected' : 'Local simulation',
                  trailing: _chevron,
                  onTap: _showR2ConfigSheet,
                ),
                InfoRow(
                  icon: CupertinoIcons.arrow_2_circlepath,
                  title: 'Cloud backup',
                  subtitle: _syncStatus(user != null),
                  trailing: sync.running
                      ? const CupertinoActivityIndicator(color: AppColors.ink)
                      : null,
                  onTap: user == null || sync.running ? null : _syncNow,
                ),
              ],
            ),
            if (user != null) ...[
              _title('Assistant'),
              RowGroup(
                children: [
                  InfoRow(
                    icon: CupertinoIcons.chat_bubble_text,
                    title: 'Smart answers',
                    subtitle:
                        'Sends your question and the titles, tags and notes of related items to Groq.',
                    trailing: CupertinoSwitch(
                      value: _app.get('aiAllowed') == true,
                      activeTrackColor: AppColors.ink,
                      onChanged: (on) async {
                        await _app.put('aiAllowed', on);
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                ],
              ),
            ],
            _title('Security'),
            const RowGroup(
              children: [
                InfoRow(
                  icon: CupertinoIcons.lock_shield,
                  title: 'Row level security',
                  subtitle: 'Users cannot read each other\'s data.',
                ),
                InfoRow(
                  icon: CupertinoIcons.eye_slash,
                  title: 'No secrets in the app',
                  subtitle:
                      'No service-role key or private secret is embedded.',
                ),
                InfoRow(
                  icon: CupertinoIcons.doc,
                  title: 'Document storage',
                  subtitle: 'PDFs are stored in Cloudflare R2.',
                ),
                InfoRow(
                  icon: CupertinoIcons.chat_bubble_text,
                  title: 'Assistant limits',
                  subtitle:
                      'It can only suggest changes. You confirm each one.',
                ),
              ],
            ),
            _title('Account'),
            RowGroup(
              children: [
                InfoRow(
                  icon: CupertinoIcons.square_arrow_left,
                  title: user == null
                      ? 'Sign in or create an account'
                      : _unsaved > 0
                          ? 'Tap again to sign out anyway'
                          : 'Sign out',
                  subtitle: _unsaved > 0
                      ? '$_unsaved changes are not backed up and would be lost.'
                      : null,
                  destructive: user != null,
                  onTap: _signOut,
                ),
              ],
            ),
            const SizedBox(height: 32),
            Text(
              'Stash 1.0.0',
              textAlign: TextAlign.center,
              style: AppText.label,
            ),
          ],
        ),
      ),
    );
  }

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 32, 4, 12),
        child: SectionTitle(title: text),
      );

  void _showR2ConfigSheet() {
    final accountIdController = TextEditingController();
    final bucketController = TextEditingController();
    final domainController = TextEditingController();

    showAppSheet(
      context,
      (ctx) => _ConfigSheet(
        title: 'Cloudflare R2',
        message:
            'Add your bucket details to switch from local simulation to cloud storage.',
        fields: [
          (accountIdController, 'Account ID'),
          (bucketController, 'Bucket name'),
          (domainController, 'Public domain (https://pub-...)'),
        ],
        action: 'Save',
        onSubmit: () {
          if (accountIdController.text.isNotEmpty &&
              bucketController.text.isNotEmpty) {
            CloudflareR2Service.instance.configure(
              accountId: accountIdController.text.trim(),
              bucketName: bucketController.text.trim(),
              publicDomain: domainController.text.trim().isNotEmpty
                  ? domainController.text.trim()
                  : CloudflareR2Service.defaultPublicDomain,
            );
            setState(() {});
          }
          Navigator.pop(ctx);
        },
      ),
    );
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
      if (!mounted) return;
    }
    Navigator.pushAndRemoveUntil(
      context,
      CupertinoPageRoute(builder: (_) => const AuthScreen()),
      (route) => false,
    );
  }
}

class _ConfigSheet extends StatelessWidget {
  final String title;
  final String message;
  final List<(TextEditingController, String)> fields;
  final String action;
  final VoidCallback onSubmit;

  const _ConfigSheet({
    required this.title,
    required this.message,
    required this.fields,
    required this.action,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(message,
              style: AppText.body.copyWith(color: AppColors.inkMuted)),
          const SizedBox(height: 20),
          for (final (controller, placeholder) in fields) ...[
            AppField(controller: controller, placeholder: placeholder),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 14),
          AppButton(label: action, onTap: onSubmit),
        ],
      ),
    );
  }
}
