import 'package:flutter/cupertino.dart';
import '../../core/services/supabase_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';

class NameSheet extends StatefulWidget {
  const NameSheet({super.key});

  @override
  State<NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<NameSheet> {
  late final _name =
      TextEditingController(text: SupabaseService.instance.displayName);
  String? _problem;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (_saving) return;
    if (name.isEmpty || name.length > 40) {
      setState(() => _problem = 'Use 1 to 40 characters.');
      return;
    }
    setState(() {
      _saving = true;
      _problem = null;
    });
    try {
      await SupabaseService.instance.setName(name);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _problem = 'Could not save it. Check your internet.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: 'Your name',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppField(
            controller: _name,
            placeholder: 'What should Stash call you?',
            icon: CupertinoIcons.person,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
          ),
          if (_problem != null) ...[
            const SizedBox(height: 10),
            Text(_problem!,
                style: AppText.label.copyWith(color: AppColors.danger)),
          ],
          const SizedBox(height: 16),
          AppButton(label: 'Save name', loading: _saving, onTap: _save),
        ],
      ),
    );
  }
}
