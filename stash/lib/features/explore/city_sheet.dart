import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/explore_provider.dart';
import '../../core/services/city_places.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';

/// Search for a city, or follow the phone.
class CitySheet extends ConsumerStatefulWidget {
  const CitySheet({super.key});

  @override
  ConsumerState<CitySheet> createState() => _CitySheetState();
}

class _CitySheetState extends ConsumerState<CitySheet> {
  final _controller = TextEditingController();
  Timer? _wait;
  List<City>? _found;
  bool _searching = false;
  bool _failed = false;

  @override
  void dispose() {
    _wait?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _typed(String text) {
    _wait?.cancel();
    if (text.trim().length < 2) {
      setState(() {
        _found = null;
        _searching = false;
        _failed = false;
      });
      return;
    }
    setState(() => _searching = true);
    _wait = Timer(const Duration(milliseconds: 400), () => _search(text));
  }

  Future<void> _search(String text) async {
    List<City>? found;
    try {
      found = await ref.read(cityPlacesProvider).search(text);
    } catch (_) {}
    if (!mounted || _controller.text != text) return;
    setState(() {
      _searching = false;
      _failed = found == null;
      _found = found ?? const [];
    });
  }

  void _choose(City city) {
    ref.read(exploreProvider.notifier).choose(city);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final cities = _found ?? popularCities;
    return AppSheet(
      title: 'Choose a city',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppField(
            controller: _controller,
            placeholder: 'City or town',
            search: true,
            textInputAction: TextInputAction.search,
            onChanged: _typed,
          ),
          const SizedBox(height: 8),
          InfoRow(
            icon: CupertinoIcons.location_fill,
            title: 'Use my location',
            inset: 0,
            subtitle: 'Explore follows you as you travel',
            onTap: () {
              ref.read(exploreProvider.notifier).useMyLocation();
              Navigator.pop(context);
            },
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              _searching
                  ? 'Searching'
                  : _failed
                      ? 'Could not search. Check your internet.'
                      : cities.isEmpty
                          ? 'No city with that name'
                          : _found == null
                              ? 'Popular'
                              : 'Results',
              style: AppText.label,
            ),
          ),
          for (final city in cities)
            InfoRow(
              icon: CupertinoIcons.placemark,
              title: city.name,
              inset: 0,
              subtitle: city.region.isEmpty ? null : city.region,
              onTap: () => _choose(city),
            ),
        ],
      ),
    );
  }
}
