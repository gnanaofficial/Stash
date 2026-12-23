import 'package:flutter/cupertino.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;
import '../../core/services/supabase_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/components.dart';
import '../add/item_actions.dart';

/// Opened from Profile, and after following a reset link from an email.
class NewPasswordSheet extends StatefulWidget {
  const NewPasswordSheet({super.key});

  @override
  State<NewPasswordSheet> createState() => _NewPasswordSheetState();
}

class _NewPasswordSheetState extends State<NewPasswordSheet> {
  final _controller = TextEditingController();
  final _repeat = TextEditingController();
  String? _problem;
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_controller.text.length < 6) {
      setState(() => _problem = 'Use at least 6 characters.');
      return;
    }
    if (_controller.text != _repeat.text) {
      setState(() => _problem = 'The two passwords are not the same.');
      return;
    }
    setState(() {
      _saving = true;
      _problem = null;
    });
    try {
      await SupabaseService.instance.setPassword(_controller.text);
      if (mounted) Navigator.pop(context);
      showNotice('Your new password is saved');
    } on AuthException catch (e) {
      if (mounted) setState(() => _problem = authMessage(e));
    } catch (_) {
      if (mounted) {
        setState(() => _problem = 'Could not save it. Please try again.');
      }
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: 'New password',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppField(
            controller: _controller,
            placeholder: 'At least 6 characters',
            icon: CupertinoIcons.lock,
            obscure: true,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 10),
          AppField(
            controller: _repeat,
            placeholder: 'Re-enter password',
            icon: CupertinoIcons.lock_rotation,
            obscure: true,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
          ),
          if (_problem != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
              child: Text(
                _problem!,
                style: AppText.label.copyWith(color: AppColors.danger),
              ),
            ),
          const SizedBox(height: 16),
          AppButton(label: 'Save password', loading: _saving, onTap: _save),
        ],
      ),
    );
  }
}
