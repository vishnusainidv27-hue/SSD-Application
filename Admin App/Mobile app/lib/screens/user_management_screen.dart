import 'package:flutter/material.dart';
import 'package:ssd_shared/ssd_shared.dart';

import '../widgets/delete_user_dialog.dart';

/// Admin's list of every login (customers, delivery boys and admins) with a
/// delete action. Deleting frees the mobile number, so the user can be created
/// again from Create login (or Add customer for a customer).
class UserManagementScreen extends StatelessWidget {
  const UserManagementScreen({
    super.key,
    required this.authService,
    required this.firestoreService,
  });

  final AuthService authService;
  final FirestoreService firestoreService;

  static String roleLabel(String role) => switch (role) {
        'customer' => 'Customer',
        'deliveryBoy' => 'Delivery boy',
        'admin' => 'Admin',
        _ => role,
      };

  Future<void> _delete(BuildContext context, UserAccountModel user) async {
    final label = user.name.isEmpty ? user.mobile : user.name;
    final deleted = await showDeleteUserDialog(
      context,
      authService: authService,
      firestoreService: firestoreService,
      name: label,
      mobile: user.mobile,
    );
    if (deleted == true && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('$label deleted.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final selfId = authService.currentUserId;
    return Scaffold(
      appBar: AppBar(title: const Text('Users & logins')),
      body: StreamBuilder<List<UserAccountModel>>(
        stream: firestoreService.watchAllUsers(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const EmptyState(
              icon: Icons.error_outline,
              message: 'Could not load users. Check your connection and '
                  'Firestore rules.',
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final all = snapshot.data!;
          if (all.isEmpty) {
            return const EmptyState(
              icon: Icons.people_outline,
              message: 'No logins yet.',
            );
          }
          return StreamBuilder<List<CustomerModel>>(
            stream: firestoreService.watchCustomers(),
            builder: (context, custSnap) {
              final customerIds = custSnap.hasData
                  ? {for (final c in custSnap.data!) c.id}
                  : null;
              // A customer login with no customer profile (an interrupted
              // create, or a half-finished delete) can sign in but shows an
              // empty profile and is missing from the Customers list. Flag it
              // and list it first so Admin can delete it and start again.
              bool broken(UserAccountModel u) =>
                  customerIds != null &&
                  u.role == 'customer' &&
                  !customerIds.contains(u.id);
              final users = [
                ...all.where(broken),
                ...all.where((u) => !broken(u)),
              ];
              return ListView.separated(
                padding: const EdgeInsets.only(bottom: 24),
                itemCount: users.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final user = users[i];
                  final isSelf = user.id == selfId;
                  final isBroken = broken(user);
                  final error = Theme.of(context).colorScheme.error;
                  return ListTile(
                    leading: CircleAvatar(
                      child: Text(user.name.isEmpty
                          ? '?'
                          : user.name.characters.first.toUpperCase()),
                    ),
                    title: Text(user.name.isEmpty ? '(no name)' : user.name),
                    subtitle: Text.rich(TextSpan(children: [
                      TextSpan(
                          text: '${user.mobile} · ${roleLabel(user.role)}'
                              '${isSelf ? ' · you' : ''}'),
                      if (isBroken)
                        TextSpan(
                          text: '\nNo customer profile — delete this login '
                              'and add the customer again',
                          style: TextStyle(
                              color: error, fontWeight: FontWeight.w600),
                        ),
                    ])),
                    isThreeLine: isBroken,
                    trailing: isSelf
                        ? null
                        : IconButton(
                            tooltip: 'Delete login',
                            icon: Icon(Icons.delete_outline,
                                color: isBroken ? error : null),
                            onPressed: () => _delete(context, user),
                          ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
