import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart'
    show openAppSettings;
import '../../core/providers/app_providers.dart';
import '../../core/providers/places_provider.dart';
import '../../core/services/haptics.dart';
import '../../core/services/nearby_alerts.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../add/item_actions.dart';

/// Says what the alerts need and why, before Android asks. Google Play
/// requires this for location in the background.
class NearbyAlertsSheet extends ConsumerStatefulWidget {
  const NearbyAlertsSheet({super.key});

  @override
  ConsumerState<NearbyAlertsSheet> createState() => _NearbyAlertsSheetState();
}

class _NearbyAlertsSheetState extends ConsumerState<NearbyAlertsSheet> {
  bool _busy = false;
  AlertsAnswer? _answer;

  Future<void> _turnOn() async {
    setState(() => _busy = true);
    final answer = await ref
        .read(nearbyAlertsProvider)
        .turnOn(ref.read(resourcesProvider), ref.read(placesProvider));
    if (!mounted) return;
    if (answer == AlertsAnswer.on) {
      Haptics.success();
      Navigator.pop(context);
      showNotice('Nearby alerts are on.');
      return;
    }
    Haptics.error();
    setState(() {
      _busy = false;
      _answer = answer;
    });
  }

  @override
  Widget build(BuildContext context) {
    final muted = AppText.body.copyWith(color: AppColors.inkMuted);
    final problem = switch (_answer) {
      AlertsAnswer.noNotices =>
        'Notifications are off for Stash. Allow them in your phone\'s settings, then try again.',
      AlertsAnswer.noLocation =>
        'Location has to be set to "Allow all the time". You can change it in your phone\'s settings under Permissions.',
      AlertsAnswer.failed =>
        'Your phone could not start this. Turn on Location and try again.',
      _ => null,
    };
    return AppSheet(
      title: 'Know when you\'re close',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Stash uses your location to tell you when you are about 500 m '
            'from a place you saved, even when the app is closed or not in '
            'use.',
            style: muted,
          ),
          const SizedBox(height: 12),
          Text(
            'Your location is checked on this phone. Stash does not store it '
            'or send it to anyone. It uses a little battery.',
            style: muted,
          ),
          const SizedBox(height: 12),
          Text(
            'At most 3 alerts a day, and none at night. When Android asks, '
            'choose "Allow all the time".',
            style: muted,
          ),
          if (problem != null) ...[
            const SizedBox(height: 16),
            Text(problem,
                style: AppText.bodyStrong.copyWith(color: AppColors.danger)),
          ],
          const SizedBox(height: 20),
          AppButton(
            label: _answer == null ? 'Turn on alerts' : 'Try again',
            icon: CupertinoIcons.bell_fill,
            loading: _busy,
            onTap: _busy ? null : _turnOn,
          ),
          const SizedBox(height: 10),
          if (_answer == null || _answer == AlertsAnswer.failed)
            AppButton(
              label: 'Not now',
              style: AppButtonStyle.soft,
              onTap: () => Navigator.pop(context),
            )
          else
            const AppButton(
              label: 'Open settings',
              style: AppButtonStyle.soft,
              onTap: openAppSettings,
            ),
        ],
      ),
    );
  }
}
