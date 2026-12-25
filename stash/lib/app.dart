import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthChangeEvent, AuthState;
import 'core/theme/app_theme.dart';
import 'core/theme/components.dart';
import 'core/providers/admin_provider.dart';
import 'core/providers/app_providers.dart';
import 'core/providers/places_provider.dart';
import 'core/providers/shared_provider.dart';
import 'core/services/haptics.dart';
import 'core/services/link_intake.dart';
import 'core/services/link_parser.dart';
import 'core/services/map_spots.dart';
import 'core/services/nearby_alerts.dart';
import 'core/services/prefs.dart';
import 'core/services/supabase_service.dart';
import 'core/services/sync_service.dart';
import 'features/assistant/plan_card.dart' show openSpot;
import 'features/auth/auth_screen.dart';
import 'features/auth/lock_screen.dart';
import 'features/auth/new_password_sheet.dart';
import 'features/auth/splash.dart';
import 'features/explore/post_places_sheet.dart';
import 'features/explore/screenshot_sheet.dart';
import 'features/home/home_screen.dart';
import 'features/add/add_resource_sheet.dart';
import 'features/add/item_actions.dart';

final navigatorKey = GlobalKey<NavigatorState>();

class StashApp extends ConsumerStatefulWidget {
  const StashApp({super.key});

  @override
  ConsumerState<StashApp> createState() => _StashAppState();
}

class _StashAppState extends ConsumerState<StashApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    // First in line for the back button, ahead of the pages underneath.
    WidgetsBinding.instance.addObserver(this);
    _locked = _canLock;
    _initSharingListener();
    _lifecycle = AppLifecycleListener(
      onHide: () => _leftAt = DateTime.now(),
      onResume: () {
        if (_canLock && shouldLock(_leftAt, DateTime.now())) {
          FocusManager.instance.primaryFocus?.unfocus();
          setState(() => _locked = true);
        }
        _leftAt = null;
        _recheck();
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _recheck());
    ref
      ..listenManual(placesProvider, (_, __) => _watchNearby())
      ..listenManual(resourcesProvider, (_, __) => _watchNearby());
    WidgetsBinding.instance.addPostFrameCallback(
        (_) => ref.read(nearbyAlertsProvider).onOpened(_openAlert));
    // A reset link from the email signs in and asks for a new password.
    _auth = SupabaseService.instance.client?.auth.onAuthStateChange.listen(
      (change) {
        // Another account may, or may no longer, be an admin.
        if (change.event == AuthChangeEvent.signedIn ||
            change.event == AuthChangeEvent.signedOut) {
          Future.microtask(_refreshAdmin);
          _watchNearby();
        }
        if (change.event == AuthChangeEvent.passwordRecovery) {
          Future.delayed(const Duration(milliseconds: 600),
              () => _openSheet(const NewPasswordSheet()));
        }
      },
      onError: (Object _) {}, // the sign-in screen explains expired links
    );
  }

  StreamSubscription<AuthState>? _auth;
  late final AppLifecycleListener _lifecycle;

  void _recheck() {
    _refreshAdmin();
    _watchNearby();
    final intake = ref.read(linkIntakeProvider);
    intake.recheckPending();
    // Sync first, so this device does not redo what another already did.
    ref.read(syncProvider.notifier).sync().then((_) => intake.updateOldItems());
  }

  Timer? _nearby;

  /// Waits a moment, since a sync changes many items one after another.
  void _watchNearby() {
    if (!ref.read(nearbyAlertsProvider).supported) return;
    _nearby?.cancel();
    _nearby = Timer(const Duration(seconds: 2), () {
      // Nobody signed in, nothing to watch.
      ref.read(nearbyAlertsProvider).refresh(
            _hasUser ? ref.read(resourcesProvider) : const [],
            _hasUser ? ref.read(placesProvider) : const [],
          );
    });
  }

  void _openAlert(String id) {
    final context = navigatorKey.currentContext;
    if (context == null || !_hasUser) return;
    final spot =
        buildSpots(ref.read(resourcesProvider), ref.read(placesProvider))
            .where((s) => s.place?.id == id || s.items.any((r) => r.id == id))
            .firstOrNull;
    if (spot != null) openSpot(context, spot);
  }

  void _refreshAdmin() {
    if (!SupabaseService.instance.isInitialized) return;
    ref.read(sharedProvider.notifier).refresh();
    ref.read(appConfigProvider.notifier).refresh();
    ref.read(adminProvider.notifier).refresh();
  }

  bool _splash = true;
  bool _locked = false;
  DateTime? _leftAt;

  static bool get _hasUser =>
      SupabaseService.instance.isAuthenticated ||
      Hive.box<dynamic>('app').get('guest') == true;
  static bool get _canLock => _hasUser && Prefs.isOn(Prefs.fingerprint);

  /// Back on the lock screen leaves the app, not the page hidden behind it.
  @override
  Future<bool> didPopRoute() async {
    if (!_locked) return false;
    await SystemNavigator.pop();
    return true;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lifecycle.dispose();
    _auth?.cancel();
    _nearby?.cancel();
    super.dispose();
  }

  void _initSharingListener() {
    try {
      ReceiveSharingIntent.instance.getMediaStream().listen(_handleShared);
      ReceiveSharingIntent.instance.getInitialMedia().then((files) {
        _handleShared(files);
        // Otherwise the same share is delivered again on the next launch.
        ReceiveSharingIntent.instance.reset();
      }).catchError((_) {});
    } catch (_) {}
  }

  void _handleShared(List<SharedMediaFile> files) {
    // Wait for the first frame so sheets and notices have somewhere to go.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final file in files) {
        _handleSharedItem(file);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _handleSharedItem(SharedMediaFile file) {
    final raw = file.path.trim();
    if (raw.isEmpty) return;
    // Emailed sign-in links also arrive here. They hold a login token, so
    // they must never be shown or saved as an item.
    if (raw.startsWith(authLinkPrefix)) return;

    final isLocalFile = raw.startsWith('/') ||
        raw.startsWith('file://') ||
        raw.startsWith('content://');
    if (isLocalFile && file.type == SharedMediaType.image) {
      _openSheet(ScreenshotSheet(File(raw.replaceFirst('file://', ''))));
    } else if (isLocalFile) {
      _openSheet(
          AddResourceSheet(prefillFile: File(raw.replaceFirst('file://', ''))));
    } else if (extractUrls(raw).isEmpty) {
      _openSheet(AddResourceSheet(prefillNotes: raw));
    } else {
      _saveLinks(raw);
    }
  }

  void _openSheet(Widget sheet) {
    final context = navigatorKey.currentContext;
    if (context != null) showAppSheet(context, (_) => sheet);
  }

  Future<void> _saveLinks(String text) async {
    final many = extractUrls(text).length > 1;
    if (!many && Prefs.isOn(Prefs.askFirst)) {
      _openSheet(AddResourceSheet(
        prefillUrl: extractUrls(text).single,
        prefillNotes: textWithoutUrls(text),
      ));
      return;
    }
    showNotice(many ? 'Checking links' : 'Checking link',
        duration: const Duration(seconds: 60));
    final results = await ref.read(linkIntakeProvider).addFromText(text);
    if (!mounted) return;
    final context = navigatorKey.currentContext;
    if (context == null || !context.mounted) return;

    results.any((r) => r.isNew) ? Haptics.success() : Haptics.error();
    if (results.length == 1) {
      final result = results.single;
      final item = result.resource;
      final container = ProviderScope.containerOf(context, listen: false);
      showNotice(
        describeIntake(result, collectionNameOf(container, item)),
        duration: const Duration(seconds: 8),
        actions: [
          if (item == null)
            (
              'Save anyway',
              () => _openSheet(AddResourceSheet(prefillUrl: result.url))
            )
          else
            ('Edit', () => _openSheet(AddResourceSheet(existing: item))),
          if (result.isNew)
            (
              'Undo',
              () =>
                  ref.read(resourcesProvider.notifier).deleteResource(item!.id)
            ),
        ],
      );
      // The notice is still there once this is closed.
      if (item != null) showPostPlaces(context, item);
      return;
    }
    final added = results.where((r) => r.isNew).toList();
    final broken =
        results.where((r) => r.outcome == IntakeOutcome.broken).length;
    final known = results.length - added.length - broken;
    showNotice(
      [
        'Saved ${added.length} of ${results.length} links',
        if (known > 0) '$known already saved',
        if (broken > 0) '$broken did not open',
      ].join(', '),
      duration: const Duration(seconds: 8),
      actions: [
        if (added.isNotEmpty)
          (
            'Undo',
            () {
              for (final r in added) {
                ref
                    .read(resourcesProvider.notifier)
                    .deleteResource(r.resource!.id);
              }
            }
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      scaffoldMessengerKey: messengerKey,
      title: 'Stash',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      builder: (context, child) => ValueListenableBuilder(
        valueListenable: Prefs.changes,
        builder: (context, _, __) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(
              disableAnimations:
                  media.disableAnimations || Prefs.isOn(Prefs.lessMotion),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Stack(
                children: [
                  ExcludeSemantics(
                    excluding: _locked,
                    child: ExcludeFocus(excluding: _locked, child: child!),
                  ),
                  if (_locked)
                    Positioned.fill(
                      // Text boxes need an overlay, and the app's own one is
                      // underneath.
                      child: Overlay.wrap(
                        child: LockScreen(
                          ready: !_splash,
                          email: SupabaseService.instance.currentUser?.email,
                          name: SupabaseService.instance.displayName,
                          onUnlocked: () => setState(() => _locked = false),
                        ),
                      ),
                    ),
                  if (_splash)
                    Positioned.fill(
                      child: Splash(
                        onDone: () => setState(() => _splash = false),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
      home: _hasUser ? const HomeScreen() : const AuthScreen(),
    );
  }
}
