/// AdMob banner + consent for the SSD Farm mobile apps.
///
/// Import this ONLY from an app's `main.dart` or its home screen, never from
/// a screen that Admin Web imports (see Admin App/Web/lib), so the web build
/// never pulls in google_mobile_ads, which has no web support.
library;

export 'src/ad_privacy_options_button.dart';
export 'src/ad_unit_ids.dart';
export 'src/ads_bootstrap.dart';
export 'src/banner_ad_host.dart';
