import 'dart:ui';

import 'package:kioku/ads/src/multi_ads_factory.dart';

// Re-exported so the ad adapters can read it from this central shim.
export 'config/app_config.dart' show isInterShowed;

class Constants {
  static Color mainColor = const Color(0xff33FD24);
}

late MultiAds gAds;

/// True once the splash has fetched the config and [gAds] finished
/// initialising. Read it before touching [gAds]: on an offline launch the
/// splash never gets that far and [gAds] stays unassigned.
bool gAdsReady = false;
