import 'package:flutter/material.dart';

import 'ads_bootstrap.dart';

/// App-bar button that re-opens Google's consent form so a user can change
/// their ad-consent choice (required by Google's EU user consent policy
/// wherever the consent form was shown).
///
/// Renders nothing at all where consent doesn't apply (e.g. India), so it
/// never changes the app bar for most users. Put it before the logout button.
class AdPrivacyOptionsButton extends StatefulWidget {
  const AdPrivacyOptionsButton({super.key});

  @override
  State<AdPrivacyOptionsButton> createState() => _AdPrivacyOptionsButtonState();
}

class _AdPrivacyOptionsButtonState extends State<AdPrivacyOptionsButton> {
  bool _required = false;

  @override
  void initState() {
    super.initState();
    _check();
    // Consent info arrives shortly after start-up; re-check once ads are ready.
    AdsBootstrap.ready.addListener(_check);
  }

  @override
  void dispose() {
    AdsBootstrap.ready.removeListener(_check);
    super.dispose();
  }

  Future<void> _check() async {
    final required = await AdsBootstrap.isPrivacyOptionsRequired();
    if (mounted && required != _required) setState(() => _required = required);
  }

  @override
  Widget build(BuildContext context) {
    if (!_required) return const SizedBox.shrink();
    return const IconButton(
      tooltip: 'Privacy & ad choices',
      icon: Icon(Icons.privacy_tip_outlined),
      onPressed: AdsBootstrap.showPrivacyOptions,
    );
  }
}
