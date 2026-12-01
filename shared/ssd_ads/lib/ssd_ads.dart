/// AdMob banner + consent for the SSD Farm mobile apps.
///
/// Import this ONLY from an app's `main.dart` (never from a screen), so the
/// Admin Web build — which imports Admin Mobile's screens — never pulls in
/// google_mobile_ads, which has no web support.
library;

export 'src/ad_unit_ids.dart';
export 'src/ads_bootstrap.dart';
export 'src/banner_ad_host.dart';
