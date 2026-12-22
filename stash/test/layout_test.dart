import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:stash/core/models/collection.dart';
import 'package:stash/core/models/place.dart';
import 'package:stash/core/models/resource.dart';
import 'package:stash/core/theme/app_theme.dart';
import 'package:stash/core/theme/components.dart';
import 'package:stash/features/add/add_resource_sheet.dart';
import 'package:stash/features/assistant/ai_assistant_screen.dart';
import 'package:stash/features/auth/auth_screen.dart';
import 'package:stash/features/collection/collection_screen.dart';
import 'package:stash/features/explore/place_detail_screen.dart';
import 'package:stash/features/home/home_screen.dart';
import 'package:stash/features/home/widgets/collection_sheet.dart';
import 'package:stash/features/inbox/smart_inbox_screen.dart';
import 'package:stash/features/settings/settings_screen.dart';

/// Every screen must lay out without overflow on a small phone, a phone with
/// large text, and a tablet. Any overflow fails the test.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    GoogleFonts.config.allowRuntimeFetching = false;
    // In memory: writes to disk never finish inside a widget test.
    Hive.registerAdapter(CollectionModelAdapter());
    Hive.registerAdapter(ResourceTypeAdapter());
    Hive.registerAdapter(ResourceModelAdapter());
    Hive.registerAdapter(PlaceModelAdapter());
    final collections =
        await Hive.openBox<CollectionModel>('collections', bytes: Uint8List(0));
    final resources =
        await Hive.openBox<ResourceModel>('resources', bytes: Uint8List(0));
    final places =
        await Hive.openBox<PlaceModel>('places', bytes: Uint8List(0));
    await Hive.openBox<dynamic>('app', bytes: Uint8List(0));
    for (final c in defaultCollections) {
      await collections.put(c.id, c);
    }
    for (final p in defaultCuratedPlaces) {
      await places.put(p.id, p..imageUrl = '');
    }
    for (final r in _samples) {
      await resources.put(r.id, r);
    }
  });

  tearDownAll(Hive.close);

  final screens = <String, Widget>{
    'auth': const AuthScreen(),
    'home': const HomeScreen(),
    'inbox': const SmartInboxScreen(),
    'collection': CollectionScreen(collection: defaultCollections[1]),
    'empty_collection': CollectionScreen(collection: defaultCollections[3]),
    'place': const PlaceDetailScreen(placeId: 'place_rameshwaram'),
    'assistant': const AiAssistantScreen(),
    'settings': const SettingsScreen(),
    'add_sheet': const _SheetHost(AddResourceSheet()),
    'collection_sheet': const _SheetHost(CollectionSheet()),
  };
  testWidgets('a few words are enough to file a hidden Instagram reel',
      (tester) async {
    final reel = _r('hidden', 'col_unsorted',
        'https://www.instagram.com/reel/x', 'Instagram reel',
        state: 'needs_review');
    unawaited(Hive.box<ResourceModel>('resources').put(reel.id, reel));
    await _pump(tester, _SheetHost(AddResourceSheet(existing: reel)),
        const Size(412, 892), 1);
    await _settle(tester, '');
    await tester.enterText(
        find.byType(EditableText).at(1), 'Crispy dosa recipe');
    await tester.tap(find.text('Save'));
    await _settle(tester, '');
    final saved = Hive.box<ResourceModel>('resources').get('hidden')!;
    expect(saved.title, 'Crispy dosa recipe');
    expect(saved.collectionId, 'col_food');
    expect(saved.processingState, 'organized');
    unawaited(Hive.box<ResourceModel>('resources').delete('hidden'));
  });

  const sizes = {
    'small': (Size(360, 640), 1.0),
    'large_text': (Size(412, 892), 1.6),
    'phone': (Size(412, 892), 1.0),
    'tablet': (Size(1024, 768), 1.0),
  };

  for (final MapEntry(key: sizeName, value: (size, scale)) in sizes.entries) {
    for (final MapEntry(key: name, value: screen) in screens.entries) {
      testWidgets('$name fits $sizeName', (tester) async {
        await _pump(tester, screen, size, scale);
        await _settle(tester, '${name}_$sizeName');
        if (name == 'home') {
          for (final tab in ['Search', 'Nearby', 'Explore']) {
            await tester.tap(find.bySemanticsLabel(tab).last);
            await _settle(tester, '${tab.toLowerCase()}_$sizeName');
          }
        }
        if (name == 'assistant') {
          await tester.tap(find.text('Latest saves'));
          await tester.pump(const Duration(milliseconds: 450));
          await _settle(tester, 'chat_$sizeName');
        }
      });
    }
  }
}

Future<void> _pump(
    WidgetTester tester, Widget screen, Size size, double scale) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(ProviderScope(
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: screen,
    ),
  ));
}

Future<void> _settle(WidgetTester tester, String name) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await shoot(tester, name);
}

Future<void> shoot(WidgetTester tester, String name) async {}

class _SheetHost extends StatefulWidget {
  final Widget sheet;
  const _SheetHost(this.sheet);

  @override
  State<_SheetHost> createState() => _SheetHostState();
}

class _SheetHostState extends State<_SheetHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
        (_) => showAppSheet(context, (_) => widget.sheet));
  }

  @override
  Widget build(BuildContext context) => const Scaffold();
}

ResourceModel _r(String id, String col, String url, String title,
        {String notes = '',
        List<String>? tags,
        String? place,
        String? state}) =>
    ResourceModel(
      id: id,
      collectionId: col,
      url: url,
      title: title,
      notes: notes,
      tags: tags,
      locationName: place,
      latitude: place == null ? null : 12.97 + id.length / 100,
      longitude: place == null ? null : 77.59,
      type: ResourceModel.detectType(url),
      source: ResourceModel.detectSource(url),
      createdAt: DateTime(2026, 1, id.length),
      processingState: state ?? 'organized',
    );

final _samples = [
  _r('a', 'col_food', 'https://instagram.com/reel/podi',
      'Ghee podi idli at Rameshwaram Cafe',
      notes: 'Go before 8am',
      tags: ['food', 'breakfast'],
      place: 'Bengaluru, India'),
  _r('ab', 'col_github', 'https://github.com/flutter/flutter',
      'flutter/flutter',
      state: 'needs_review'),
  _r('abc', 'col_design', 'https://youtube.com/watch?v=1',
      'Designing calm interfaces: a very long talk title that has to wrap and truncate',
      tags: ['design', 'talk']),
  _r('abcd', 'col_food', 'https://instagram.com/reel/dosa', 'Benne dosa crawl',
      place: 'Bengaluru, India', state: 'needs_review'),
  _r('abcde', 'col_github', 'https://example.com/spec.pdf',
      'System design notes',
      notes: 'Chapter 4 on queues', tags: ['pdf']),
];
