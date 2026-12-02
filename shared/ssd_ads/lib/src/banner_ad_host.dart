import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ads_bootstrap.dart';

/// Puts one AdMob banner strip **below** the whole app, on every screen.
///
/// Use it from `MaterialApp.builder`:
/// ```dart
/// builder: (context, child) =>
///     BannerAdHost(adUnitId: AdConfig.bannerId, child: child!),
/// ```
/// The app's Navigator (every screen, dialog, bottom sheet and snackbar) is
/// laid out in the space *above* the strip, so the banner can never cover a
/// button. The strip takes no space until an ad has actually loaded, and it
/// hides while the on-screen keyboard is open so forms keep their full height.
class BannerAdHost extends StatefulWidget {
  const BannerAdHost({super.key, required this.adUnitId, required this.child});

  final String adUnitId;
  final Widget child;

  @override
  State<BannerAdHost> createState() => _BannerAdHostState();
}

class _BannerAdHostState extends State<BannerAdHost> {
  BannerAd? _ad;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    AdsBootstrap.ready.addListener(_maybeLoad);
    _maybeLoad();
  }

  void _maybeLoad() {
    if (!AdsBootstrap.ready.value || _ad != null) return;
    _ad = BannerAd(
      adUnitId: widget.adUnitId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          // No fill / offline: keep the strip hidden. The SDK does not
          // retry a failed BannerAd, so drop it and try again later.
          ad.dispose();
          _ad = null;
          if (mounted) setState(() => _loaded = false);
          Future.delayed(const Duration(minutes: 1), () {
            if (mounted) _maybeLoad();
          });
        },
      ),
    )..load();
  }

  @override
  void dispose() {
    AdsBootstrap.ready.removeListener(_maybeLoad);
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final keyboardOpen = media.viewInsets.bottom > 0;
    final showBanner = _loaded && _ad != null && !keyboardOpen;

    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: Column(
        children: [
          Expanded(
            // The strip below already sits clear of the system navigation
            // bar, so screens above it mustn't pad for it a second time.
            child: showBanner
                ? MediaQuery.removePadding(
                    context: context,
                    removeBottom: true,
                    child: widget.child,
                  )
                : widget.child,
          ),
          if (_ad != null && _loaded)
            // Kept in the tree (just hidden) while the keyboard is open so
            // the loaded ad isn't thrown away and re-requested each time.
            Offstage(
              offstage: !showBanner,
              child: SafeArea(
                top: false,
                child: SizedBox(
                  width: double.infinity,
                  height: AdSize.banner.height.toDouble(),
                  child: Center(
                    child: SizedBox(
                      width: AdSize.banner.width.toDouble(),
                      height: AdSize.banner.height.toDouble(),
                      child: AdWidget(ad: _ad!),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
