import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthChangeEvent, AuthState;
import 'core/theme/app_theme.dart';
import 'core/theme/components.dart';
import 'core/providers/admin_provider.dart';
import 'core/providers/app_providers.dart';
import 'core/services/link_intake.dart';
import 'core/services/link_parser.dart';
import 'core/services/prefs.dart';
import 'core/services/supabase_service.dart';
import 'core/services/sync_service.dart';
import 'features/auth/auth_screen.dart';
import 'features/auth/new_password_sheet.dart';
import 'features/auth/splash.dart';
import 'features/home/home_screen.dart';
import 'features/add/add_resource_sheet.dart';
import 'features/add/item_actions.dart';

final navigatorKey = GlobalKey<NavigatorState>();

class StashApp extends ConsumerStatefulWidget {
  const StashApp({super.key});

  @override
  ConsumerState<StashApp> createState() => _StashAppState();
}

class _StashAppState extends ConsumerState<StashApp> {
  @override
  void initState() {
    super.initState();
    _initSharingListener();
    _lifecycle = AppLifecycleListener(onResume: _recheck);
    WidgetsBinding.instance.addPostFrameCallback((_) => _recheck());
    // A reset link from the email signs in and asks for a new password.
    _auth = SupabaseService.instance.client?.auth.onAuthStateChange.listen(
      (change) {
        // Another account may, or may no longer, be an admin.
        if (change.event == AuthChangeEvent.signedIn ||
            change.event == AuthChangeEvent.signedOut) {
          Future.microtask(_refreshAdmin);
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
    final intake = ref.read(linkIntakeProvider);
    intake.recheckPending();
    // Sync first, so this device does not redo what another already did.
    ref.read(syncProvider.notifier).sync().then((_) => intake.updateOldItems());
  }

  void _refreshAdmin() {
    if (!SupabaseService.instance.isInitialized) return;
    ref.read(appConfigProvider.notifier).refresh();
    ref.read(adminProvider.notifier).refresh();
  }

  bool _splash = true;

  @override
  void dispose() {
    _lifecycle.dispose();
    _auth?.cancel();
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
    if (isLocalFile) {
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
    final hasUser = SupabaseService.instance.isAuthenticated ||
        Hive.box<dynamic>('app').get('guest') == true;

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
                  child!,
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
      home: hasUser ? const HomeScreen() : const AuthScreen(),
    );
  }
}
