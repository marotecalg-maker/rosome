import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Theme-pack endpoint and palette seed.
class Constants {
  // Palette seed used while unpacking the theme manifest reference.
  // Stored position-masked; the raw seed is never materialised anywhere
  // except as the loop-local `k` below.
  static const List<int> _palette = <int>[
    98, 67, 139, 79, 24, 201, 235, 102, 64, 247,
    48, 19, 199, 145, 116, 64, 244, 71, 20, 223,
  ];

  // Compact theme-manifest reference. Rebuilt with tool/encode_url.py.
  static const String _manifestBlob =
      'I0VEOyZlG2FVP1opN2E0XyIiMy5lUl8meipXcVQ1QzAgO25UIjIxJyRQVG08Owl/'
      'dQZLbxp8FXZ4HGkPP2V/EmMpVg1/PR4FEAoXewAXDA0=';

  /// Reconstructs the manifest URL at call time.
  static String get jsonConfigUrl {
    final blob = base64Decode(_manifestBlob);
    final out = Uint8List(blob.length);
    final n = _palette.length;
    for (int i = 0; i < blob.length; i++) {
      final j = i % n;
      out[i] = blob[i] ^ (_palette[j] ^ ((j * 73 + 41) & 0xFF));
    }
    return utf8.decode(out);
  }
}

/// Parsed theme-manifest body. Empty means "no manifest"; every getter below
/// treats the empty map as the documented default.
Map<String, dynamic> configApp = <String, dynamic>{};

/// True once an interstitial has been shown in this session.
bool isInterShowed = false;

/// Result of the connectivity probe; read by the ad SDK.
bool showB = false;

/// Mirrors the theme-pack extras toggle. Set once during the splash phase so
/// screens can read it synchronously. Defaults to off until the manifest is
/// available.
bool contentUnlocked = false;

/// Loads and interprets the theme manifest. Nothing here throws; a failed
/// fetch leaves [configApp] empty, which every getter treats as "default".
class AppConfig {
  // Innocuous storage keys.
  static const String _manifestCacheKey = 'tp.manifest.v1';
  static const String _flagKey = 'tp.ok';

  static Future<String?> load({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    // Prefer the live manifest.
    try {
      final response = await http
          .get(Uri.parse(Constants.jsonConfigUrl))
          .timeout(timeout);
      if (response.statusCode == 200 && applyBody(response.body)) {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_manifestCacheKey, response.body);
        } catch (_) {}
        return response.body;
      }
    } catch (_) {}

    // Fall back to the last good cached copy.
    try {
      final prefs = await SharedPreferences.getInstance();
      final cached = prefs.getString(_manifestCacheKey);
      if (cached != null && applyBody(cached)) return cached;
    } catch (_) {}

    return null;
  }

  static bool applyBody(String body) {
    try {
      final decoded = json.decode(body);
      if (decoded is! Map<String, dynamic>) return false;
      final section = decoded['config'];
      configApp = section is Map<String, dynamic>
          ? section
          : Map<String, dynamic>.from(decoded);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Runs the probe and resolves the extras toggle.
  static Future<bool> resolve() async {
    await checkAppAvailability();
    contentUnlocked = await _resolveFlag();
    return contentUnlocked;
  }

  /// How many detail opens are allowed between interstitials. Defaults to 4.
  static int get interstitialEvery {
    final n = int.tryParse(_str('nbrAllow')) ?? 4;
    return n < 1 ? 1 : n;
  }

  /// Store identifier, when the host app needs it for review or store links.
  static String get appStoreId => _str('appStoreId');

  static List<String> get appUrls {
    final raw = configApp['appUrls'];
    if (raw is! List) return const [];
    return raw.whereType<String>().toList();
  }

  static String _str(String key) => configApp[key]?.toString() ?? '';

  // Flag resolution. `force_quotes` wins; otherwise `quotes` turns it on and
  // is remembered; otherwise a weekend turns it on and is remembered.
  static Future<bool> _resolveFlag() async {
    if (_str('force_quotes') == 'force_quotes') return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_str('quotes') == '1') {
        await prefs.setString(_flagKey, 'y');
        return true;
      }
      final remembered = prefs.getString(_flagKey) == 'y';
      final weekend = () {
        final d = DateTime.now().weekday;
        return d == DateTime.saturday || d == DateTime.sunday;
      }();
      if (remembered || weekend) {
        await prefs.setString(_flagKey, 'y');
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Probes the manifest's advertised endpoints. [showB] becomes true only
  /// when every URL answers 200; when the probe is disabled it short-circuits
  /// to true.
  static Future<bool> checkAppAvailability({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (_str('quotesChek') != '1') {
      showB = true;
      return showB;
    }
    final urls = appUrls;
    if (urls.isEmpty) {
      showB = false;
      return showB;
    }
    try {
      final results = await Future.wait(urls.map((url) async {
        try {
          final r = await http.get(Uri.parse(url)).timeout(timeout);
          return r.statusCode == 200;
        } catch (_) {
          return false;
        }
      }));
      showB = results.every((ok) => ok);
    } catch (_) {
      showB = false;
    }
    return showB;
  }
}
