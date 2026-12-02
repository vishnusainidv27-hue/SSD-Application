import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// Permanently deletes one user's login and profile (see
/// [AuthService.deleteUserAccount] for why the current password is required).
///
/// Returns true once deleted, or null if cancelled. Afterwards the same mobile
/// number can be used to create the user again.
Future<bool?> showDeleteUserDialog(
  BuildContext context, {
  required AuthService authService,
  required FirestoreService firestoreService,
  required String name,
  required String mobile,
}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _DeleteUserDialog(
      authService: authService,
      firestoreService: firestoreService,
      name: name,
      mobile: mobile,
    ),
  );
}

class _DeleteUserDialog extends StatefulWidget {
  const _DeleteUserDialog({
    required this.authService,
    required this.firestoreService,
    required this.name,
    required this.mobile,
  });

  final AuthService authService;
  final FirestoreService firestoreService;
  final String name;
  final String mobile;

  @override
  State<_DeleteUserDialog> createState() => _DeleteUserDialogState();
}

class _DeleteUserDialogState extends State<_DeleteUserDialog> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  bool _loading = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await widget.authService.deleteUserAccount(
        mobile: widget.mobile,
        password: _passwordController.text,
        deleteProfile: widget.firestoreService.deleteUserProfile,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on FirebaseAuthException catch (e) {
      _fail(_messageForAuthError(e));
    } on StateError catch (e) {
      _fail(e.message.toString());
    } catch (_) {
      _fail('Could not delete ${widget.name}. Please try again.');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = message;
    });
  }

  String _messageForAuthError(FirebaseAuthException e) {
    switch (e.code) {
      case 'wrong-password':
      case 'invalid-credential':
        return 'That password is incorrect for this mobile number.';
      case 'too-many-requests':
        return 'Too many attempts. Wait a few minutes and try again.';
      case 'network-request-failed':
        return 'No internet connection. Please try again.';
      default:
        return 'Could not delete the login (${e.code}).';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text('Delete ${widget.name}?'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                "This permanently removes ${widget.name}'s login (${widget.mobile}), "
                'profile and subscriptions. They will no longer be able to sign in. '
                'Past deliveries, bills and payments are kept.\n\n'
                'You can create them again later with the same mobile number. '
                'That creates a new account with a new password.',
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _passwordController,
                enabled: !_loading,
                obscureText: _obscure,
                decoration: InputDecoration(
                  labelText: "${widget.name}'s current password",
                  helperText: 'Required to delete the login.',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: _obscure ? 'Show password' : 'Hide password',
                    icon: Icon(_obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
                validator: (v) => (v == null || v.isEmpty)
                    ? 'Enter their current password'
                    : null,
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _loading ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: theme.colorScheme.error,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed: _loading ? null : _submit,
          child: _loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Delete'),
        ),
      ],
    );
  }
}
