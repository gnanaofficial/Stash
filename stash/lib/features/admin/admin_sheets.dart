import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/admin_provider.dart';
import '../../core/providers/explore_provider.dart';
import '../../core/services/haptics.dart';
import '../../core/services/place_finder.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../add/item_actions.dart';

/// Sends a change for approval, then offers the code straight away.
Future<bool> proposeChange(
    BuildContext context, String kind, Map<String, dynamic> payload) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final id = await ProviderScope.containerOf(context, listen: false)
      .read(adminProvider.notifier)
      .propose(kind, payload);
  if (id == null) {
    showNotice('Could not send that. Check your internet and try again.');
    return false;
  }
  showNotice(
    'Waiting for the other admins to accept',
    duration: const Duration(seconds: 8),
    actions: [
      (
        'Use code',
        () {
          if (navigator.mounted) {
            showAppSheet(navigator.context, (_) => CodeSheet(changeId: id));
          }
        }
      ),
    ],
  );
  return true;
}

/// Label, problem line and button shared by the small forms below.
class _Form extends StatelessWidget {
  final String title;
  final String hint;
  final List<Widget> fields;
  final String? problem;
  final String button;
  final bool busy;
  final VoidCallback onDone;

  const _Form({
    required this.title,
    required this.hint,
    required this.fields,
    required this.button,
    required this.onDone,
    this.problem,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(hint, style: AppText.body.copyWith(color: AppColors.inkMuted)),
          const SizedBox(height: 16),
          ...fields,
          if (problem != null) ...[
            const SizedBox(height: 10),
            Semantics(
              liveRegion: true,
              child: Text(problem!,
                  style: AppText.label.copyWith(color: AppColors.danger)),
            ),
          ],
          const SizedBox(height: 16),
          AppButton(label: button, loading: busy, onTap: onDone),
        ],
      ),
    );
  }
}

class CodeSheet extends ConsumerStatefulWidget {
  final String changeId;
  const CodeSheet({super.key, required this.changeId});

  @override
  ConsumerState<CodeSheet> createState() => _CodeSheetState();
}

class _CodeSheetState extends ConsumerState<CodeSheet> {
  final _code = TextEditingController();
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _use() async {
    if (_busy || _code.text.isEmpty) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    final result = await ref
        .read(adminProvider.notifier)
        .useCode(widget.changeId, _code.text);
    if (!mounted) return;
    if (result == AdminResult.applied) {
      Haptics.success();
      Navigator.pop(context);
      showNotice('Changed for everyone');
      return;
    }
    Haptics.error();
    _code.clear();
    setState(() {
      _busy = false;
      _problem = switch (result) {
        AdminResult.wrongCode => 'That code is wrong.',
        AdminResult.locked =>
          'Too many wrong codes. Try again in an hour, or ask the other admins to accept.',
        AdminResult.noCode => 'The owner has not set a code yet.',
        AdminResult.gone => 'This change was already decided.',
        _ => 'Could not check the code. Try again.',
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    return _Form(
      title: 'Admin code',
      hint: 'The code applies this change now, without waiting for the others.',
      fields: [
        AppField(
          controller: _code,
          placeholder: 'Secret code',
          icon: CupertinoIcons.lock_shield,
          obscure: true,
          autofocus: true,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _use(),
        ),
      ],
      problem: _problem,
      button: 'Apply change',
      busy: _busy,
      onDone: _use,
    );
  }
}

/// Edits one text or number setting.
class SettingSheet extends StatefulWidget {
  final String title;
  final String hint;
  final String placeholder;
  final String initial;
  final bool number;

  /// The value to send, or a message for the user when it is not allowed.
  final (Object?, String?) Function(String text) read;
  final String settingKey;

  const SettingSheet({
    super.key,
    required this.title,
    required this.hint,
    required this.placeholder,
    required this.initial,
    required this.read,
    required this.settingKey,
    this.number = false,
  });

  const SettingSheet.announcement({super.key, required this.initial})
      : title = 'Announcement',
        hint = 'Shown at the top of Home for everyone. Leave empty to remove.',
        placeholder = 'What should people know?',
        settingKey = 'announcement',
        number = false,
        read = _announcement;

  const SettingSheet.aiLimit({super.key, required this.initial})
      : title = 'AI questions a day',
        hint = 'For each person. Groq\'s free plan allows about 100 a day '
            'for all users together.',
        placeholder = 'A number from 0 to 500',
        settingKey = 'ai_daily_limit',
        number = true,
        read = _limit;

  static (Object?, String?) _announcement(String text) => text.length > 160
      ? (null, 'Keep it under 160 characters. It has ${text.length}.')
      : (text, null);

  static (Object?, String?) _limit(String text) {
    final n = int.tryParse(text);
    return n == null || n < 0 || n > 500
        ? (null, 'Enter a number from 0 to 500.')
        : (n, null);
  }

  @override
  State<SettingSheet> createState() => _SettingSheetState();
}

class _SettingSheetState extends State<SettingSheet> {
  late final _text = TextEditingController(text: widget.initial);
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy) return;
    final (value, problem) = widget.read(_text.text.trim());
    setState(() {
      _problem = problem;
      _busy = problem == null;
    });
    if (problem != null) return;
    final sent = await proposeChange(
        context, 'setting', {'key': widget.settingKey, 'value': value});
    if (!mounted) return;
    sent ? Navigator.pop(context) : setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return _Form(
      title: widget.title,
      hint: widget.hint,
      fields: [
        AppField(
          controller: _text,
          placeholder: widget.placeholder,
          keyboardType: widget.number ? TextInputType.number : null,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _send(),
        ),
      ],
      problem: _problem,
      button: 'Send for approval',
      busy: _busy,
      onDone: _send,
    );
  }
}

/// Adds a place that everyone sees in Explore.
class AddPlaceSheet extends ConsumerStatefulWidget {
  const AddPlaceSheet({super.key});

  @override
  ConsumerState<AddPlaceSheet> createState() => _AddPlaceSheetState();
}

class _AddPlaceSheetState extends ConsumerState<AddPlaceSheet> {
  static const _kinds = [
    ('food', 'Food', Icons.restaurant),
    ('cafe', 'Cafe', Icons.local_cafe),
    ('shopping', 'Shopping', CupertinoIcons.bag_fill),
    ('experience', 'Sight', CupertinoIcons.ticket_fill),
    ('hotel', 'Stay', CupertinoIcons.bed_double_fill),
  ];
  static const _prices = [
    'Skip',
    'Free',
    '\u20b9',
    '\u20b9\u20b9',
    '\u20b9\u20b9\u20b9',
  ];

  final _name = TextEditingController();
  final _where = TextEditingController();
  String _kind = 'food';
  int _price = 0;
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _where.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy) return;
    final name = _name.text.trim();
    final where = _where.text.trim();
    if (name.length < 2 || name.length > 80 || where.length < 3) {
      setState(() => _problem = 'Enter its name, and its street and city.');
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    (double, double)? at;
    try {
      final find = ref.read(geocoderProvider);
      at = await find('$name, $where');
      at ??= await find(where);
    } catch (_) {
      try {
        at = await ref.read(geocoderProvider)(where);
      } catch (_) {}
    }
    if (!mounted) return;
    if (at == null) {
      setState(() {
        _busy = false;
        _problem = 'Could not find "$where" on the map. Try adding the city.';
      });
      return;
    }
    String city = '';
    try {
      city =
          (await ref.read(cityPlacesProvider).cityAt(at.$1, at.$2))?.name ?? '';
    } catch (_) {} // only used as a label
    if (!mounted) return;
    final sent = await proposeChange(context, 'add_place', {
      'name': name,
      'category': _kind,
      'city': city,
      'address': where.length > 160 ? where.substring(0, 160) : where,
      'latitude': at.$1,
      'longitude': at.$2,
      'price': _price == 0 ? '' : _prices[_price],
    });
    if (!mounted) return;
    sent ? Navigator.pop(context) : setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return _Form(
      title: 'Add a place',
      hint: 'Everyone will see it in Explore once it is accepted.',
      fields: [
        AppField(
          controller: _name,
          placeholder: 'Name',
          icon: CupertinoIcons.placemark,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 10),
        AppField(
          controller: _where,
          placeholder: 'Street and city',
          icon: CupertinoIcons.map,
          textInputAction: TextInputAction.done,
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (kind, label, icon) in _kinds)
              AppChip(
                label: label,
                icon: icon,
                background: AppColors.canvas,
                selected: _kind == kind,
                onTap: () => setState(() => _kind = kind),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text('Price range', style: AppText.label),
        const SizedBox(height: 8),
        SegmentedSwitch(
          labels: _prices,
          selected: _price,
          background: AppColors.canvas,
          onChanged: (i) => setState(() => _price = i),
        ),
      ],
      problem: _problem,
      button: 'Send for approval',
      busy: _busy,
      onDone: _send,
    );
  }
}
