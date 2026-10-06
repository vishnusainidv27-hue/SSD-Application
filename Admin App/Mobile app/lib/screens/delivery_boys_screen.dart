import 'package:flutter/material.dart';
import 'package:ssd_shared/ssd_shared.dart';

import '../widgets/delete_user_dialog.dart';
import '../widgets/credentials_share_dialog.dart';
import '../widgets/reset_password_dialog.dart';
import 'create_login_screen.dart';

/// Admin's delivery boy management (Requirements §4.8): every delivery boy with
/// edit name, reset password, deactivate / reactivate and delete. Adding a boy
/// reuses Create login with the role preset to delivery boy.
class DeliveryBoysScreen extends StatelessWidget {
  const DeliveryBoysScreen({
    super.key,
    required this.authService,
    required this.firestoreService,
  });

  final AuthService authService;
  final FirestoreService firestoreService;

  void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _editName(BuildContext context, DeliveryBoyModel boy) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _EditNameDialog(initialName: boy.name),
    );
    if (name == null || name.isEmpty || !context.mounted) return;
    try {
      await firestoreService.updateUserName(boy.id, name);
      if (context.mounted) _snack(context, 'Name updated.');
    } catch (_) {
      if (context.mounted) {
        _snack(context, 'Could not update the name. Please try again.');
      }
    }
  }

  Future<void> _resetPassword(BuildContext context, DeliveryBoyModel boy) async {
    final newPassword = await showResetPasswordDialog(
      context,
      authService: authService,
      name: boy.name,
      mobile: boy.mobile,
    );
    if (newPassword == null || !context.mounted) return;
    await showCredentialsShareDialog(
      context,
      title: 'Password reset',
      name: boy.name,
      mobile: boy.mobile,
      password: newPassword,
    );
  }

  Future<void> _toggleActive(BuildContext context, DeliveryBoyModel boy) async {
    final deactivating = boy.active;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(deactivating ? 'Deactivate ${boy.name}?' : 'Reactivate ${boy.name}?'),
        content: Text(deactivating
            ? '${boy.name} will no longer be able to log in. '
                'You can reactivate them at any time.'
            : '${boy.name} will be able to log in again.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(deactivating ? 'Deactivate' : 'Reactivate'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await firestoreService.setUserActive(boy.id, !boy.active);
      if (context.mounted) {
        _snack(context, deactivating
            ? '${boy.name} deactivated.'
            : '${boy.name} reactivated.');
      }
    } catch (_) {
      if (context.mounted) {
        _snack(context, 'Could not update ${boy.name}. Please try again.');
      }
    }
  }

  Future<void> _delete(BuildContext context, DeliveryBoyModel boy) async {
    final deleted = await showDeleteUserDialog(
      context,
      authService: authService,
      firestoreService: firestoreService,
      name: boy.name,
      mobile: boy.mobile,
    );
    if (deleted == true && context.mounted) {
      _snack(context, '${boy.name} deleted.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Delivery boys')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => CreateLoginScreen(
              authService: authService,
              initialRole: 'deliveryBoy',
            ),
          ),
        ),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Add delivery boy'),
      ),
      body: StreamBuilder<List<DeliveryBoyModel>>(
        stream: firestoreService.watchDeliveryBoys(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const EmptyState(
              icon: Icons.error_outline,
              message: 'Could not load delivery boys. Check your connection and '
                  'Firestore rules.',
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final boys = snapshot.data!;
          if (boys.isEmpty) {
            return const EmptyState(
              icon: Icons.delivery_dining_outlined,
              message: 'No delivery boys yet. Tap “Add delivery boy”.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.only(bottom: 88),
            itemCount: boys.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final boy = boys[i];
              return ListTile(
                enabled: boy.active,
                leading: CircleAvatar(
                  child: Text(boy.name.isEmpty
                      ? '?'
                      : boy.name.characters.first.toUpperCase()),
                ),
                title: Text(boy.name.isEmpty ? '(no name)' : boy.name),
                subtitle: Text(boy.mobile),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!boy.active)
                      Chip(
                        label: const Text('Inactive'),
                        visualDensity: VisualDensity.compact,
                        backgroundColor: theme.colorScheme.errorContainer,
                      ),
                    PopupMenuButton<String>(
                      onSelected: (action) {
                        switch (action) {
                          case 'name':
                            _editName(context, boy);
                          case 'password':
                            _resetPassword(context, boy);
                          case 'toggle':
                            _toggleActive(context, boy);
                          case 'delete':
                            _delete(context, boy);
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: 'name', child: Text('Edit name')),
                        const PopupMenuItem(
                            value: 'password', child: Text('Reset password')),
                        PopupMenuItem(
                          value: 'toggle',
                          child: Text(boy.active ? 'Deactivate' : 'Reactivate'),
                        ),
                        const PopupMenuItem(
                            value: 'delete', child: Text('Delete login')),
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// Small dialog to change a delivery boy's display name.
class _EditNameDialog extends StatefulWidget {
  const _EditNameDialog({required this.initialName});

  final String initialName;

  @override
  State<_EditNameDialog> createState() => _EditNameDialogState();
}

class _EditNameDialogState extends State<_EditNameDialog> {
  late final _controller = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit name'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          labelText: 'Name',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
