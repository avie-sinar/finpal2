import 'package:finance_planner/features/backup/domain/backup_models.dart';
import 'package:material_ui/material_ui.dart';

/// Asks for a backup password. With [confirm] it asks twice and checks the
/// length, for making a backup; without, it asks once, for opening one.
/// Returns `null` if the user cancels.
Future<String?> showBackupPasswordDialog(
  BuildContext context, {
  required bool confirm,
}) => showDialog<String>(
  context: context,
  builder: (_) => _PasswordDialog(confirm: confirm),
);

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.confirm});

  final bool confirm;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();
  final _again = TextEditingController();
  bool _hidden = true;
  String? _passwordError;
  String? _againError;

  @override
  void dispose() {
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _password.text;
    setState(() {
      _passwordError = null;
      _againError = null;
    });
    if (widget.confirm) {
      final problem = validateBackupPassword(text);
      if (problem != null) {
        setState(() => _passwordError = problem);
        return;
      }
      if (text != _again.text) {
        setState(() => _againError = 'The two passwords are not the same.');
        return;
      }
    } else if (text.isEmpty) {
      setState(() => _passwordError = 'Enter the password.');
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.confirm ? 'Choose a password' : 'Enter the password'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.confirm)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  'The backup is locked with this password. It cannot be '
                  'recovered, so keep it somewhere safe: without it the '
                  'backup cannot be opened.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            TextField(
              controller: _password,
              obscureText: _hidden,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (_) => setState(() => _passwordError = null),
              decoration: InputDecoration(
                errorText: _passwordError,
                errorMaxLines: 3,
                labelText: 'Password',
                suffixIcon: IconButton(
                  tooltip: _hidden ? 'Show password' : 'Hide password',
                  icon: Icon(
                    _hidden
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: () => setState(() => _hidden = !_hidden),
                ),
              ),
              onSubmitted: widget.confirm ? null : (_) => _submit(),
            ),
            if (widget.confirm) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _again,
                obscureText: _hidden,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: (_) => setState(() => _againError = null),
                decoration: InputDecoration(
                  labelText: 'Password again',
                  errorText: _againError,
                ),
                onSubmitted: (_) => _submit(),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.confirm ? 'Make backup' : 'Open'),
        ),
      ],
    );
  }
}
