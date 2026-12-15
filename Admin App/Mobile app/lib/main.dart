import 'package:firebase_core/firebase_core.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ssd_ads/ssd_ads.dart';
import 'package:ssd_shared/ssd_shared.dart';

import 'firebase_options.dart';
import 'screens/admin_home_screen.dart';

/// Entry point for SSD Farm — Admin.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  Object? firebaseError;
  try {
    await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform);
    // Test builds only (--dart-define=SSD_EMULATOR_HOST=...): local emulator.
    await useEmulatorIfRequested();
  } catch (e) {
    firebaseError = e;
  }

  runApp(SsdApp(firebaseError: firebaseError));
  // AdMob banner (with UMP consent where required). Never blocks start-up.
  unawaited(AdsBootstrap.start());
}

class SsdApp extends StatelessWidget {
  const SsdApp({super.key, this.firebaseError});

  /// Non-null when Firebase.initializeApp failed.
  final Object? firebaseError;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SSD Farm — Admin',
      // One banner strip under every screen; see BannerAdHost.
      builder: (context, child) =>
          BannerAdHost(adUnitId: AdUnitIds.adminBanner, child: child!),
      theme: AppTheme.light,
      home: firebaseError != null
          ? FirebaseNotConfiguredScreen(error: firebaseError!)
          : const _AuthGate(),
    );
  }
}

/// Shown instead of crashing when Firebase can't be initialised.
class FirebaseNotConfiguredScreen extends StatelessWidget {
  const FirebaseNotConfiguredScreen({super.key, required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.cloud_off, size: 56, color: theme.colorScheme.error),
                const SizedBox(height: 16),
                Text(
                  "Firebase isn't configured yet",
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Run `flutterfire configure` in the Admin app folder, '
                  'then restart the app.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Text(
                  '$error',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Decides between the login screen and the Admin home based on the persisted
/// Firebase session and the user's role.
class _AuthGate extends StatefulWidget {
  const _AuthGate();

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  static const String _adminRole = 'admin';

  final _authService = AuthService();

  bool _checking = true;
  bool _isAdmin = false;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    var isAdmin = false;
    try {
      final role = await _authService.currentUserRole();
      isAdmin = role == _adminRole;
      if (role != null && !isAdmin) {
        // Signed in as a non-admin: this app is Admin-only, so end that session.
        await _authService.signOut();
      }
    } catch (_) {
      // Offline or lookup failed: fall back to the login screen.
    }
    if (!mounted) return;
    setState(() {
      _isAdmin = isAdmin;
      _checking = false;
    });
    if (isAdmin) _buildRecentDeliveries();
  }

  /// Makes the delivery boys' lists for the last week (today included) as
  /// soon as Admin is in, instead of only when Delivery tracking is opened,
  /// and gives customers without a delivery boy the default one (see
  /// [DeliveryPlanningService.generateRecentDeliveries]). Runs in the
  /// background; a failure (e.g. offline) is retried on the next start or by
  /// Refresh on Delivery tracking.
  void _buildRecentDeliveries() {
    DeliveryPlanningService(
      firestoreService: FirestoreService(),
      pricingService: PricingService(),
    ).generateRecentDeliveries().catchError((Object e) {
      debugPrint('Could not build recent deliveries: $e');
      return 0;
    });
  }

  Future<void> _handleLoginSuccess(String role) async {
    if (role == _adminRole) {
      setState(() => _isAdmin = true);
      _buildRecentDeliveries();
      return;
    }
    await _authService.signOut();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('This app is for Admin accounts only.')),
    );
  }

  Future<void> _handleSignOut() async {
    await _authService.signOut();
    if (!mounted) return;
    setState(() => _isAdmin = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_isAdmin) {
      return AdminHomeScreen(
        authService: _authService,
        onSignOut: _handleSignOut,
      );
    }
    return LoginScreen(
      authService: _authService,
      onLoginSuccess: _handleLoginSuccess,
      title: 'SSD Farm — Admin',
    );
  }
}
