import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:stash/app.dart';
import 'package:stash/core/models/collection.dart';
import 'package:stash/core/models/place.dart';
import 'package:stash/core/models/resource.dart';
import 'package:stash/core/services/biometric_service.dart';
import 'package:stash/core/services/haptics.dart';
import 'package:stash/core/services/prefs.dart';
import 'package:stash/core/theme/app_theme.dart';
import 'package:stash/core/theme/components.dart';
import 'package:stash/features/assistant/ai_assistant_screen.dart';
import 'package:stash/features/auth/auth_screen.dart';
import 'package:stash/features/auth/lock_screen.dart';
import 'package:stash/features/home/home_screen.dart';
import 'package:stash/features/home/widgets/floating_nav.dart';

class FakePhone extends BiometricService {
  Unlock next = Unlock.ok;
  int asked = 0;
  @override
  Future<bool> available() async => true;
  @override
  Future<Unlock> unlock(String reason) async {
    asked++;
    return next;
  }
}

void main() {
  late FakePhone phone;
  final platform = <String>[];

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    GoogleFonts.config.allowRuntimeFetching = false;
    Hive.registerAdapter(CollectionModelAdapter());
    Hive.registerAdapter(ResourceTypeAdapter());
    Hive.registerAdapter(ResourceModelAdapter());
    Hive.registerAdapter(PlaceModelAdapter());
    final none = Uint8List(0);
    final collections =
        await Hive.openBox<CollectionModel>('collections', bytes: none);
    await Hive.openBox<ResourceModel>('resources', bytes: none);
    await Hive.openBox<PlaceModel>('places', bytes: none);
    await Hive.openBox<dynamic>('app', bytes: none);
    for (final c in defaultCollections) {
      await collections.put(c.id, c);
    }
    ReceiveSharingIntent.setMockValues(
        initialMedia: [], mediaStream: const Stream.empty());
  });
  tearDownAll(Hive.close);

  setUp(() {
    phone = FakePhone();
    platform.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      platform.add('${call.method} ${call.arguments ?? ''}'.trim());
      return null;
    });
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [biometricProvider.overrideWithValue(phone)],
      child: child,
    ));
    await settle(tester);
  }

  Widget page(Widget child) =>
      MaterialApp(theme: AppTheme.light(), home: child);

  group('chat', () {
    Future<void> openChat(WidgetTester tester) async {
      await pump(tester, page(const HomeScreen()));
      await tester.tap(find.bySemanticsLabel('Assistant').last);
      await settle(tester);
    }

    Finder box() => find.ancestor(
        of: find.byType(EditableText), matching: find.byType(AppField));

    testWidgets('nothing covers the text box, with or without the keyboard',
        (tester) async {
      await openChat(tester);
      Finder fade() => find.byWidgetPredicate((w) =>
          w is DecoratedBox &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).gradient != null);
      expect(tester.getBottomLeft(box()).dy,
          lessThan(tester.getTopLeft(find.byType(FloatingNav)).dy));
      expect(fade(), findsNothing);

      tester.view.viewInsets = const FakeViewPadding(bottom: 330);
      await settle(tester);
      expect(find.byType(FloatingNav), findsNothing);
      expect(fade(), findsNothing);
      expect(tester.getBottomLeft(box()).dy, 892 - 330 - 12);
      expect(tester.takeException(), isNull);

      tester.view.viewInsets = FakeViewPadding.zero;
      await settle(tester);
      expect(tester.getBottomLeft(box()).dy, 892 - 92);
    });

    testWidgets('the newest message stays above the keyboard', (tester) async {
      await openChat(tester);
      for (var i = 0; i < 7; i++) {
        await tester.enterText(find.byType(EditableText), 'help me $i');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await settle(tester);
      }
      expect(find.text('help me 6').hitTestable(), findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 330);
      await settle(tester);
      final messages = tester.getRect(find
          .descendant(
              of: find.byType(AiAssistantScreen),
              matching: find.byType(ListView))
          .first);
      expect(messages.bottom, lessThanOrEqualTo(tester.getTopLeft(box()).dy));
      final list = tester.state<ScrollableState>(find
          .descendant(
              of: find.byType(ListView).first,
              matching: find.byType(Scrollable))
          .first);
      expect(list.position.pixels, 0, reason: 'still at the newest message');
    });

    testWidgets('a long link grows the box instead of hiding', (tester) async {
      await openChat(tester);
      final before = tester.getSize(box()).height;
      await tester.enterText(
          find.byType(EditableText), 'https://example.com/${'long' * 40}');
      await settle(tester);
      expect(tester.getSize(box()).height, greaterThan(before + 20));
      expect(tester.takeException(), isNull);
    });
  });

  group('lock', () {
    testWidgets('sign-in has no way in without an account', (tester) async {
      await pump(tester, page(const AuthScreen()));
      expect(find.byIcon(Icons.fingerprint), findsNothing);
    });

    test('locks only after a minute away', () {
      final now = DateTime(2026, 1, 1, 12);
      expect(shouldLock(null, now), isFalse);
      expect(
          shouldLock(now.subtract(const Duration(seconds: 59)), now), isFalse);
      expect(shouldLock(now.subtract(const Duration(minutes: 1)), now), isTrue);
    });

    testWidgets('covers the app until the phone says yes', (tester) async {
      final app = Hive.box<dynamic>('app');
      app
        ..put('guest', true)
        ..put(Prefs.fingerprint, true);
      phone.next = Unlock.cancelled;
      await pump(tester, const StashApp());
      expect(phone.asked, 1, reason: 'asks by itself after the splash');
      expect(find.text('Your vault is locked'), findsOneWidget);
      expect(find.text('Save a link').hitTestable(), findsNothing);
      expect(find.bySemanticsLabel('Save a link'), findsNothing);

      // Back leaves the app; it does not move the page behind the lock.
      platform.clear();
      await tester.binding.handlePopRoute();
      expect(platform, contains('SystemNavigator.pop'));
      expect(find.text('Your vault is locked'), findsOneWidget);

      phone.next = Unlock.lockedOut;
      await tester.tap(find.byIcon(Icons.fingerprint));
      await settle(tester);
      expect(find.textContaining('Too many tries'), findsOneWidget);

      phone.next = Unlock.ok;
      await tester.tap(find.byIcon(Icons.fingerprint));
      await settle(tester);
      expect(find.text('Your vault is locked'), findsNothing);
      expect(find.text('Save a link').hitTestable(), findsOneWidget);
      app
        ..delete('guest')
        ..delete(Prefs.fingerprint);
    });

    testWidgets('opens when the phone no longer has any lock', (tester) async {
      Hive.box<dynamic>('app').put(Prefs.fingerprint, true);
      phone.next = Unlock.notSetUp;
      var open = false;
      await pump(
          tester, page(LockScreen(ready: true, onUnlocked: () => open = true)));
      expect(open, isTrue);
      expect(Prefs.isOn(Prefs.fingerprint), isFalse);
    });

    testWidgets('offers the password only to people with an account',
        (tester) async {
      phone.next = Unlock.cancelled;
      await pump(tester, page(LockScreen(ready: true, onUnlocked: () {})));
      expect(find.text('Use password instead'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await pump(
          tester,
          page(LockScreen(
              ready: true, onUnlocked: () {}, email: 'a@x.com', name: 'Asha')));
      await tester.tap(find.text('Use password instead'));
      await settle(tester);
      await tester.tap(find.text('Unlock'));
      await settle(tester);
      expect(find.text('Enter your password.'), findsOneWidget);
    });

    testWidgets('turning it on needs the right finger', (tester) async {
      phone.next = Unlock.cancelled;
      expect(await turnOnFingerprint(phone), isFalse);
      expect(Prefs.isOn(Prefs.fingerprint), isFalse);
      phone.next = Unlock.ok;
      expect(await turnOnFingerprint(phone), isTrue);
      expect(Prefs.isOn(Prefs.fingerprint), isTrue);
      Hive.box<dynamic>('app').delete(Prefs.fingerprint);
    });
  });

  testWidgets('vibrates on taps, and not when switched off', (tester) async {
    int buzzes() =>
        platform.where((c) => c.startsWith('HapticFeedback')).length;
    await pump(
        tester,
        page(Scaffold(
            body: Column(children: [
          AppButton(label: 'Go', onTap: () {}),
          SegmentedSwitch(
              labels: const ['One', 'Two'], selected: 0, onChanged: (_) {}),
        ]))));
    await tester.tap(find.text('Go'));
    await tester.tap(find.text('Two'));
    expect(buzzes(), 2);
    await tester.tap(find.text('One'));
    expect(buzzes(), 2, reason: 'already chosen');
    Hive.box<dynamic>('app').put(Haptics.offKey, true);
    await tester.tap(find.text('Go'));
    expect(buzzes(), 2);
    Hive.box<dynamic>('app').delete(Haptics.offKey);
  });
}
