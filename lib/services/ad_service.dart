import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

class AdService {
  static AdService? _instance;
  static AdService get instance => _instance ??= AdService._();

  AdService._();

  static const String _bannerAdUnitId =
      'ca-app-pub-1472609237394607/8084106825';
  static const String _interstitialAdUnitId =
      'ca-app-pub-1472609237394607/5863485201';

  static bool get _isSupportedMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  InterstitialAd? _interstitialAd;
  bool _isInterstitialLoading = false;
  Timer? _intervalTimer;
  DateTime? _lastInterstitialShown;
  static const Duration _minCooldown = Duration(seconds: 60);

  VoidCallback? onInterstitialReady;

  // ========== BANNER AD ==========
  BannerAd createBannerAd({
    VoidCallback? onLoaded,
    void Function(LoadAdError error)? onFailed,
  }) {
    return BannerAd(
      adUnitId: _bannerAdUnitId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          onLoaded?.call();
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          onFailed?.call(error);
        },
      ),
    );
  }

  // ========== INTERSTITIAL AD ==========
  void loadInterstitialAd() {
    if (!_isSupportedMobilePlatform ||
        _isInterstitialLoading ||
        _interstitialAd != null) {
      return;
    }

    _isInterstitialLoading = true;

    InterstitialAd.load(
      adUnitId: _interstitialAdUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _interstitialAd = ad;
          _isInterstitialLoading = false;
          onInterstitialReady?.call();

          ad.fullScreenContentCallback = FullScreenContentCallback(
            onAdDismissedFullScreenContent: (shownAd) {
              shownAd.dispose();
              loadInterstitialAd();
            },
            onAdFailedToShowFullScreenContent: (shownAd, error) {
              shownAd.dispose();
              loadInterstitialAd();
            },
          );
        },
        onAdFailedToLoad: (error) {
          _isInterstitialLoading = false;
          _interstitialAd = null;
        },
      ),
    );
  }

  void showInterstitialAd() {
    if (!_isSupportedMobilePlatform) return;

    final ad = _interstitialAd;
    if (ad == null) {
      preloadInterstitial();
      return;
    }

    final now = DateTime.now();
    if (_lastInterstitialShown != null &&
        now.difference(_lastInterstitialShown!) < _minCooldown) {
      return;
    }

    _interstitialAd = null;
    _lastInterstitialShown = now;

    try {
      ad.show();
    } catch (_) {
      ad.dispose();
      loadInterstitialAd();
    }
  }

  void showInterstitialIfReady(VoidCallback onComplete) {
    if (!_isSupportedMobilePlatform) {
      onComplete();
      return;
    }

    final ad = _interstitialAd;
    if (ad == null) {
      preloadInterstitial();
      onComplete();
      return;
    }

    final now = DateTime.now();
    if (_lastInterstitialShown != null &&
        now.difference(_lastInterstitialShown!) < _minCooldown) {
      onComplete();
      return;
    }

    _interstitialAd = null;
    _lastInterstitialShown = now;

    bool completed = false;
    void finishOnce() {
      if (!completed) {
        completed = true;
        onComplete();
      }
    }

    final originalCallback = ad.fullScreenContentCallback;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (shownAd) {
        originalCallback?.onAdDismissedFullScreenContent?.call(shownAd);
        finishOnce();
      },
      onAdFailedToShowFullScreenContent: (shownAd, error) {
        originalCallback?.onAdFailedToShowFullScreenContent?.call(
          shownAd,
          error,
        );
        finishOnce();
      },
    );

    try {
      ad.show();
    } catch (_) {
      ad.dispose();
      loadInterstitialAd();
      finishOnce();
    }
  }

  void startIntervalTimer() {
    if (!_isSupportedMobilePlatform) return;
    _intervalTimer?.cancel();
    preloadInterstitial();
    _intervalTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      preloadInterstitial();
    });
  }

  void stopIntervalTimer() {
    _intervalTimer?.cancel();
    _intervalTimer = null;
  }

  void preloadInterstitial() {
    if (!_isSupportedMobilePlatform) return;
    if (_interstitialAd == null && !_isInterstitialLoading) {
      loadInterstitialAd();
    }
  }

  void dispose() {
    stopIntervalTimer();
    _interstitialAd?.dispose();
    _interstitialAd = null;
    _isInterstitialLoading = false;
  }
}
