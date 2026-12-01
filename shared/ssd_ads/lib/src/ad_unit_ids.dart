import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

/// Banner ad unit IDs for each app.
///
/// Debug/profile builds ALWAYS use Google's official test IDs, so tapping
/// ads while developing can never count as invalid traffic on the real
/// AdMob account. Release builds use the real IDs below.
///
/// Real IDs: AdMob account of the developer's Google account (publisher
/// pub-8836193211558393), one "Bottom banner" unit per app, created 1 Dec 2026.
/// Each app's AdMob *App ID* is in its android/app/build.gradle.kts.
class AdUnitIds {
  AdUnitIds._();

  static const _testBannerAndroid = 'ca-app-pub-3940256099942544/6300978111';
  static const _testBannerIos = 'ca-app-pub-3940256099942544/2934735716';

  static const _releaseCustomerAndroid =
      'ca-app-pub-8836193211558393/8301248453';
  static const _releaseDeliveryAndroid =
      'ca-app-pub-8836193211558393/5483513428';
  static const _releaseAdminAndroid =
      'ca-app-pub-8836193211558393/6756679603';
  // iOS isn't released yet (needs a Mac); test IDs until then.
  static const _releaseIos = _testBannerIos;

  static String get customerBanner => _pick(_releaseCustomerAndroid);
  static String get deliveryBanner => _pick(_releaseDeliveryAndroid);
  static String get adminBanner => _pick(_releaseAdminAndroid);

  /// True while release builds are still pointed at test IDs.
  static bool get usingTestIdsInRelease =>
      _releaseCustomerAndroid == _testBannerAndroid ||
      _releaseDeliveryAndroid == _testBannerAndroid ||
      _releaseAdminAndroid == _testBannerAndroid;

  static String _pick(String releaseAndroid) {
    final ios = Platform.isIOS;
    if (!kReleaseMode) return ios ? _testBannerIos : _testBannerAndroid;
    return ios ? _releaseIos : releaseAndroid;
  }
}
