import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Starts AdMob once per app launch, after asking for consent where the law
/// requires it (Google's UMP SDK shows its form only to EEA/UK/Swiss users;
/// elsewhere it returns immediately and shows nothing).
///
/// Never throws and never blocks app start-up: call [start] without awaiting
/// it, right after `runApp`. Until consent allows ads (or if anything fails),
/// [ready] stays false and [BannerAdHost] simply shows no banner.
class AdsBootstrap {
  AdsBootstrap._();

  /// True once the Mobile Ads SDK is initialised and ads may be requested.
  static final ValueNotifier<bool> ready = ValueNotifier<bool>(false);

  static bool _started = false;
  static bool _initialised = false;

  /// Requests consent info, shows the consent form if required, then
  /// initialises the Mobile Ads SDK. Safe to call more than once.
  static Future<void> start() async {
    if (_started || kIsWeb) return;
    _started = true;
    try {
      // A user who consented in an earlier session can get ads straight
      // away, without waiting for the consent-info network round trip.
      if (await ConsentInformation.instance.canRequestAds()) {
        await _initialise();
      }
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () {
          ConsentForm.loadAndShowConsentFormIfRequired((FormError? _) {
            unawaited(_initialiseIfAllowed());
          });
        },
        (FormError _) {
          // Offline or UMP misconfigured: fall back to whatever consent
          // state is stored on the device.
          unawaited(_initialiseIfAllowed());
        },
      );
    } catch (e) {
      debugPrint('AdsBootstrap: ads disabled for this session ($e)');
    }
  }

  /// Whether this user must be offered a way to change their consent
  /// (true only where UMP applies, e.g. the EEA/UK).
  static Future<bool> isPrivacyOptionsRequired() async {
    try {
      return await ConsentInformation.instance
              .getPrivacyOptionsRequirementStatus() ==
          PrivacyOptionsRequirementStatus.required;
    } catch (_) {
      return false;
    }
  }

  /// Re-opens the consent form so the user can change their choice.
  static Future<void> showPrivacyOptions() async {
    try {
      await ConsentForm.showPrivacyOptionsForm((FormError? _) {});
    } catch (e) {
      debugPrint('AdsBootstrap: privacy options unavailable ($e)');
    }
  }

  static Future<void> _initialiseIfAllowed() async {
    try {
      if (await ConsentInformation.instance.canRequestAds()) {
        await _initialise();
      }
    } catch (e) {
      debugPrint('AdsBootstrap: $e');
    }
  }

  static Future<void> _initialise() async {
    if (_initialised) return;
    _initialised = true;
    await MobileAds.instance.initialize();
    // Devices of the farm owner/staff get Google's test ads, so tapping an ad
    // on our own phones can never count as invalid traffic on the AdMob
    // account, and the banner can be checked before AdMob serves real ads.
    await MobileAds.instance.updateRequestConfiguration(
      RequestConfiguration(testDeviceIds: ownTestDeviceIds),
    );
    ready.value = true;
  }

  /// AdMob test-device ids (hashed, printed in logcat as "Use
  /// RequestConfiguration.Builder().setTestDeviceIds(...)"). Add a staff
  /// phone here to stop real ads being served (and clicked) on it.
  static const List<String> ownTestDeviceIds = [
    '670D04EA0DD2BBE81778245C4390DD9B', // Owner's Redmi Note 9 Pro Max
  ];
}
