import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'core/models/collection.dart';
import 'core/models/resource.dart';
import 'core/models/place.dart';
import 'core/services/supabase_service.dart';
import 'app.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Edge-to-edge with dark icons on the light theme
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
    ),
  );

  // Hive local cache
  await Hive.initFlutter();
  Hive.registerAdapter(CollectionModelAdapter());
  Hive.registerAdapter(ResourceTypeAdapter());
  Hive.registerAdapter(ResourceModelAdapter());
  Hive.registerAdapter(PlaceModelAdapter());

  await Hive.openBox<CollectionModel>('collections');
  await Hive.openBox<ResourceModel>('resources');
  await Hive.openBox<PlaceModel>('places');
  await Hive.openBox<dynamic>('app'); // sync notes and preferences

  // Supabase cloud initialization (offline-safe)
  await SupabaseService.instance.initialize();

  runApp(const ProviderScope(child: StashApp()));
}
