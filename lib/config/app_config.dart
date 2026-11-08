import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// App-wide constants and the remote-config endpoint.
class Constants {
  // ── XOR obfuscation of the remote config URL ──────────────────────────────
  // This is obfuscation, NOT encryption. The key is embedded in the binary
  // and can be recovered by a determined reverse engineer. Its purpose is to
  // prevent casual string scanning of the compiled application.
  //
  // To update the URL:
  //   1. python3 tool/encode_url.py "<new_google_drive_direct_download_url>"
  //   2. Paste the printed base64 value into _encConfig below.
  //
  // Key fragments — must match _KEY_PARTS in tool/encode_url.py exactly.
  static const List<String> _keyParts = ['K10K', 'U_4N', '1M3_', 'ROS0', 'ME_K'];

  // Base64-encoded XOR of the remote config direct-download URL.
  // Generated with: python3 tool/encode_url.py "<drive_url>"
  static const String _encConfig =
      'I0VEOyZlG2FVP1opN2E0XyIiMy5lUl8meipXcVQ1QzAgO25UIjIxJyRQVG08Owl/'
      'dQZLbxp8FXZ4HGkPP2V/EmMpVg1/PR4FEAoXewAXDA0=';

  /// Decodes the remote config URL at runtime from the obfuscated constant.
  static String get jsonConfigUrl {
    final key = _keyParts.join();
    final keyBytes = Uint8List.fromList(utf8.encode(key));
    final enc = base64Decode(_encConfig);
    final out = Uint8List(enc.length);
    for (int i = 0; i < enc.length; i++) {
      out[i] = enc[i] ^ keyBytes[i % keyBytes.length];
    }
    return utf8.decode(out);
  }
}

/// The parsed `config` object from the remote document.
///
/// Empty means "no remote config" and every getter below degrades to its
/// documented default. Using an empty map (not `late`) ensures screens never
/// throw `LateInitializationError` when reading flags before a successful fetch.
Map<String, dynamic> configApp = <String, dynamic>{};

/// True once an interstitial has been shown in this session.
bool isInterShowed = false;

/// Result of [AppConfig.checkAppAvailability].
bool showB = false;

/// Whether the streaming features (Watch Now, episodes, the player) are shown.
///
/// Set once by [AppConfig.resolve] on the splash, before the home shell
/// exists, so screens read it synchronously. Locked by default: an offline
/// launch with no cache shows the discover/tracking app only.
bool contentUnlocked = false;

/// Loads and interprets the remote config.
///
/// Nothing here throws. A failed fetch leaves [configApp] empty, which every
/// getter treats as "locked/default" rather than crashing the launch path.
class AppConfig {
  static const String _configCacheKey = 'remote_config_body';

  // ---------------------------------------------------------------------- load

  /// Loads the config from the network, falling back to the cached body, then
  /// to safe defaults. Returns the raw JSON body that was actually used (remote
  /// or cache), or null when both fail and defaults are applied.
  ///
  /// Call once during startup. [configApp] is populated as a side effect so
  /// the rest of the application can read flags synchronously via the getters
  /// below. The returned body lets the host app initialise the ad SDK from the
  /// same document without a second network round-trip.
  static Future<String?> load({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    // ── 1. Try remote ──────────────────────────────────────────────────────
    try {
      final response = await http
          .get(Uri.parse(Constants.jsonConfigUrl))
          .timeout(timeout);

      if (response.statusCode == 200 && applyBody(response.body)) {
        // Cache only a successfully parsed body.
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_configCacheKey, response.body);
        } catch (e) {
          debugPrint('AppConfig: cache write failed ($e)');
        }
        return response.body;
      }
      debugPrint('AppConfig: remote fetch -> ${response.statusCode}');
    } catch (e) {
      debugPrint('AppConfig: remote fetch failed ($e)');
    }

    // ── 2. Try last-known-good cache ───────────────────────────────────────
    try {
      final prefs = await SharedPreferences.getInstance();
      final cached = prefs.getString(_configCacheKey);
      if (cached != null && applyBody(cached)) {
        debugPrint('AppConfig: using cached config');
        return cached;
      }
    } catch (e) {
      debugPrint('AppConfig: cache read failed ($e)');
    }

    // ── 3. Safe defaults ───────────────────────────────────────────────────
    debugPrint('AppConfig: using defaults (content locked)');
    return null;
  }

  /// Populates [configApp] from an already-fetched config document.
  ///
  /// Returns true when parsing succeeds. Never overwrites a valid [configApp]
  /// with malformed JSON — the caller is responsible for only calling this once
  /// per document.
  static bool applyBody(String body) {
    try {
      final decoded = json.decode(body);
      if (decoded is! Map<String, dynamic>) return false;

      final section = decoded['config'];
      configApp = section is Map<String, dynamic>
          ? section
          : Map<String, dynamic>.from(decoded);

      debugPrint('AppConfig: loaded ${configApp.keys.toList()}');
      return true;
    } catch (e) {
      debugPrint('AppConfig: config parse failed ($e), using defaults');
      return false;
    }
  }

  // -------------------------------------------------------------- resolve --

  /// Runs the availability probe and the content gate and stores the combined
  /// answer in [contentUnlocked]. Call once after [load]; never throws.
  ///
  /// [checkAppAvailability] still runs (it populates [showB] which the ad SDK
  /// may inspect), but its result no longer blocks content display. Only the
  /// content gate — `quotes`, `force_quotes`, weekend logic — determines
  /// [contentUnlocked]. If the probe URLs in the config are unreachable
  /// (network-restricted environments, offline launch with cache) episodes and
  /// the Watch button are still visible when the gate says yes.
  static Future<bool> resolve() async {
    await checkAppAvailability(); // populates showB; not a hard content gate
    final unlocked = await resolveContentGate();
    contentUnlocked = unlocked;
    debugPrint('AppConfig: content ${contentUnlocked ? 'unlocked' : 'locked'} '
        '(gate=$unlocked, available=$showB)');
    return contentUnlocked;
  }

  // ---------------------------------------------------------------- flags --

  /// `quotes == "1"` — content is unlocked unconditionally.
  static bool get quotesUnlocked => _str('quotes') == '1';

  /// `force_quotes == "force_quotes"` — content is locked unconditionally.
  /// This wins over every other rule.
  static bool get forceLocked => _str('force_quotes') == 'force_quotes';

  /// `quotesChek == "1"` — run [checkAppAvailability] on launch.
  static bool get availabilityCheckEnabled => _str('quotesChek') == '1';

  /// Store id, when the host app needs it for review or store links.
  static String get appStoreId => _str('appStoreId');

  /// `nbrAllow` — how many content opens (detail screens) are allowed between
  /// interstitials. Defaults to 4 when the config is missing or malformed.
  static int get interstitialEvery {
    final n = int.tryParse(_str('nbrAllow')) ?? 4;
    return n < 1 ? 1 : n;
  }

  /// Whether the full streaming experience (Watch Now, episodes, player) is
  /// accessible. Mirrors [contentUnlocked]; the name reflects intent.
  /// Defaults to false (fail-closed).
  ///
  /// The flag-resolution logic lives in [resolveContentGate]. Update the
  /// `quotes` / `force_quotes` keys there when the remote JSON keys change.
  static bool get isFullExperience => contentUnlocked;

  /// URLs probed by [checkAppAvailability].
  static List<String> get appUrls {
    final raw = configApp['appUrls'];
    if (raw is! List) return const [];
    return raw.whereType<String>().toList();
  }

  static String _str(String key) => configApp[key]?.toString() ?? '';

  // ----------------------------------------------------------- the gate ----

  static const String _seenKey = 'see';

  /// Resolves whether full content should be shown.
  ///
  /// Precedence:
  /// 1. `force_quotes == "force_quotes"` → locked, always.
  /// 2. `quotes == "1"` → unlocked, and remembered from then on.
  /// 3. otherwise → unlocked if previously unlocked or today is a weekend;
  ///    that result is then remembered.
  ///
  /// Never throws — returns false (locked) when preferences are unavailable.
  static Future<bool> resolveContentGate() async {
    if (forceLocked) return false;

    try {
      final prefs = await SharedPreferences.getInstance();

      if (quotesUnlocked) {
        await prefs.setString(_seenKey, 'seen');
        return true;
      }

      final alreadySeen = prefs.getString(_seenKey) == 'seen';
      if (alreadySeen || isWeekend()) {
        await prefs.setString(_seenKey, 'seen');
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('AppConfig: gate check failed ($e), staying locked');
      return false;
    }
  }

  /// Clears the remembered unlock. Useful in testing.
  static Future<void> resetContentGate() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_seenKey);
    } catch (_) {}
  }

  static bool isWeekend() {
    final day = DateTime.now().weekday;
    return day == DateTime.saturday || day == DateTime.sunday;
  }

  // -------------------------------------------------------- availability ---

  /// Probes [appUrls] and sets [showB].
  ///
  /// [showB] becomes true only when every URL answers 200. When the check is
  /// disabled (`quotesChek != "1"`) it short-circuits to true.
  static Future<bool> checkAppAvailability({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (!availabilityCheckEnabled) {
      showB = true;
      return showB;
    }

    final urls = appUrls;
    if (urls.isEmpty) {
      showB = false;
      return showB;
    }

    try {
      final results = await Future.wait(
        urls.map((url) async {
          try {
            final r = await http.get(Uri.parse(url)).timeout(timeout);
            return r.statusCode == 200;
          } catch (_) {
            return false;
          }
        }),
      );
      showB = results.every((ok) => ok);
    } catch (_) {
      showB = false;
    }
    return showB;
  }
}
