import 'package:flutter/material.dart';

import '../ads/src/multi_ads_factory.dart';
import '../config/app_config.dart' show AppConfig;
import '../const.dart';
import 'home_shell.dart';

class LoadingScreen extends StatefulWidget {
  const LoadingScreen({super.key});

  @override
  State<LoadingScreen> createState() => _LoadingScreenState();
}

class _LoadingScreenState extends State<LoadingScreen> {
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _initializeApp();
  }

  Future<void> _initializeApp() async {
    try {
      // AppConfig.load() tries: remote → cache → defaults.
      // It always returns, never throws. The returned body feeds the ad SDK so
      // we don't need a separate network request. When body is null the ad SDK
      // is not initialised (gAdsReady stays false) and AdGate degrades safely.
      final body = await AppConfig.load();
      await AppConfig.resolve();

      if (body != null) {
        gAds = MultiAds(body);
        await gAds.init();
        await gAds.loadAds();
        gAdsReady = true;
      }

      isInterShowed = false;
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) => const HomeShell()),
      );
    } catch (e) {
      // Unexpected error (e.g. fatal in ad SDK). Give the user a retry.
      debugPrint('LoadingScreen: unexpected error: $e');
      if (!mounted) return;
      _showErrorSnackbar('Unexpected error. Please try again.');
      setState(() => _loading = false);
    }
  }

  void _showErrorSnackbar(String txt) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(txt, textAlign: TextAlign.center),
        backgroundColor: const Color(0xff33FD24),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final screenHeight = MediaQuery.of(context).size.height;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Container(
        width: screenWidth,
        height: screenHeight,
        color: Colors.black,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_loading)
              Container(
                width: 50,
                height: 50,
                padding: const EdgeInsets.all(8),
                child: CircularProgressIndicator(
                  color: const Color(0xff33FD24),
                  backgroundColor: Colors.grey[800],
                  strokeWidth: 3,
                ),
              )
            else
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xff33FD24),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: () {
                  setState(() => _loading = true);
                  _initializeApp();
                },
                child: const Text('Try Again'),
              ),
          ],
        ),
      ),
    );
  }
}
