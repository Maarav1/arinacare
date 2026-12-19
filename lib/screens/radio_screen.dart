import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'audio_service.dart';

class RadioScreen extends StatefulWidget {
  const RadioScreen({super.key});

  @override
  State<RadioScreen> createState() => _RadioScreenState();
}

class _RadioScreenState extends State<RadioScreen> {
  final AudioService _audioService = AudioService();

  static const String _bannerAdUnitId =
      'ca-app-pub-1472609237394607/7118264698';
  static const String _interstitialAdUnitId =
      'ca-app-pub-1472609237394607/5863485201';

  BannerAd? _bannerAd;
  InterstitialAd? _interstitialAd;
  bool _isBannerAdLoaded = false;
  bool _isInterstitialAdLoaded = false;
  Timer? _interstitialTimer;
  DateTime? _lastInterstitialShown;
  int _stationPlayCount = 0;

  bool _isPlaying = false;
  bool _isBuffering = false;
  RadioStation? _currentStation;
  Duration? _currentPosition;
  Duration? _totalDuration;

  final List<RadioStation> _stations = [];
  bool _isLoading = true;
  String? _initError;

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  bool get _isMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    _listenToAudioService();
    _initializeRadio();
    _initializeAds();
  }

  @override
  void dispose() {
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
    _bannerAd?.dispose();
    _bannerAd = null;
    _interstitialTimer?.cancel();
    _interstitialTimer = null;
    _interstitialAd?.dispose();
    _interstitialAd = null;
    super.dispose();
  }

  void _listenToAudioService() {
    _subscriptions.add(
      _audioService.playingStateStream.listen((playing) {
        if (mounted) setState(() => _isPlaying = playing);
      }),
    );

    _subscriptions.add(
      _audioService.bufferingStateStream.listen((buffering) {
        if (mounted) setState(() => _isBuffering = buffering);
      }),
    );

    _subscriptions.add(
      _audioService.positionStream.listen((position) {
        if (mounted) setState(() => _currentPosition = position);
      }),
    );

    _subscriptions.add(
      _audioService.durationStream.listen((duration) {
        if (mounted) setState(() => _totalDuration = duration);
      }),
    );

    _subscriptions.add(
      _audioService.stationStream.listen((station) {
        if (mounted) setState(() => _currentStation = station);
      }),
    );
  }

  // ============ ADS IMPLEMENTATION ============

  void _initializeAds() {
    if (!_isMobilePlatform) return;
    MobileAds.instance.initialize();
    _loadBannerAd();
    _loadInterstitialAd();
    _startInterstitialTimer();
  }

  void _loadBannerAd() {
    if (!_isMobilePlatform) return;

    _bannerAd?.dispose();
    final ad = BannerAd(
      size: AdSize.banner,
      adUnitId: _bannerAdUnitId,
      listener: BannerAdListener(
        onAdLoaded: (loadedAd) {
          if (!mounted) {
            loadedAd.dispose();
            return;
          }
          setState(() => _isBannerAdLoaded = true);
        },
        onAdFailedToLoad: (failedAd, error) {
          failedAd.dispose();
          if (mounted) {
            setState(() {
              _bannerAd = null;
              _isBannerAdLoaded = false;
            });
          }
        },
      ),
      request: const AdRequest(),
    );
    _bannerAd = ad;
    ad.load();
  }

  void _loadInterstitialAd() {
    if (!_isMobilePlatform) return;

    InterstitialAd.load(
      adUnitId: _interstitialAdUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          if (!mounted) {
            ad.dispose();
            return;
          }
          _interstitialAd = ad;
          _isInterstitialAdLoaded = true;
          _setupInterstitialAdListeners();
        },
        onAdFailedToLoad: (error) {
          _interstitialAd = null;
          _isInterstitialAdLoaded = false;
        },
      ),
    );
  }

  void _setupInterstitialAdListeners() {
    _interstitialAd?.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        if (mounted) _loadInterstitialAd();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        ad.dispose();
        if (mounted) _loadInterstitialAd();
      },
    );
  }

  void _startInterstitialTimer() {
    if (!_isMobilePlatform) return;
    _interstitialTimer?.cancel();
    _interstitialTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      if (_isInterstitialAdLoaded && _interstitialAd != null) {
        _showInterstitialAd();
      }
    });
  }

  void _showInterstitialAd() {
    if (!_isMobilePlatform) return;
    final ad = _interstitialAd;
    if (ad == null || !_isInterstitialAdLoaded) return;

    final now = DateTime.now();
    if (_lastInterstitialShown != null &&
        now.difference(_lastInterstitialShown!).inSeconds < 60) {
      return;
    }

    _interstitialAd = null;
    _isInterstitialAdLoaded = false;
    _lastInterstitialShown = now;

    try {
      ad.show();
      _startInterstitialTimer();
    } catch (_) {
      ad.dispose();
      _loadInterstitialAd();
    }
  }

  void _showInterstitialIfNeeded() {
    _stationPlayCount++;
    if (_stationPlayCount % 5 == 0) {
      _showInterstitialAd();
    }
  }

  Widget _buildBannerAd() {
    if (!_isMobilePlatform || !_isBannerAdLoaded || _bannerAd == null) {
      return const SizedBox.shrink();
    }
    return Container(
      width: _bannerAd!.size.width.toDouble(),
      height: _bannerAd!.size.height.toDouble(),
      alignment: Alignment.center,
      child: AdWidget(ad: _bannerAd!),
    );
  }

  // ============ RADIO IMPLEMENTATION ============

  Future<void> _initializeRadio() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _initError = null;
      });
    }

    if (_stations.isEmpty) {
      _stations.addAll([
        RadioStation(
          id: 'npr',
          name: 'NPR News',
          description: 'National Public Radio - US',
          streamUrl: 'https://npr-ice.streamguys1.com/live.mp3',
          logoUrl:
              'https://upload.wikimedia.org/wikipedia/commons/thumb/7/77/NPR_logo_2021.svg/512px-NPR_logo_2021.svg.png',
          language: 'English',
          category: 'News',
          country: 'USA',
          color: Colors.indigo,
          bitrate: '64 kbps',
        ),
        RadioStation(
          id: 'bbc_world_service',
          name: 'BBC World Service',
          description: 'International news, analysis and information',
          streamUrl: 'https://stream.live.vc.bbcmedia.co.uk/bbc_world_service',
          logoUrl:
              'https://cdn.pixabay.com/photo/2016/06/13/17/30/logo-1454921_1280.png',
          language: 'English',
          category: 'News',
          country: 'UK',
          color: Colors.blue,
          bitrate: '48 kbps',
        ),
        RadioStation(
          id: 'rthk_radio_3',
          name: 'RTHK Radio 3',
          description: 'Hong Kong Public Broadcaster - News & Info',
          streamUrl: 'https://stm.rthk.hk/radio3',
          logoUrl:
              'https://upload.wikimedia.org/wikipedia/commons/thumb/e/e3/Radio_Television_Hong_Kong_Logo.svg/1200px-Radio_Television_Hong_Kong_Logo.svg.png',
          language: 'English',
          category: 'News',
          country: 'Hong Kong',
          color: Colors.lightBlue,
          bitrate: '48 kbps',
        ),
        RadioStation(
          id: 'dw_english',
          name: 'DW English',
          description: 'Deutsche Welle - German international broadcaster',
          streamUrl:
              'https://dwamdstream102.akamaized.net/hls/live/2015525/dwstream102/index.m3u8',
          logoUrl:
              'https://upload.wikimedia.org/wikipedia/commons/thumb/2/23/Deutsche_Welle_logo_2012.svg/1024px-Deutsche_Welle_logo_2012.svg.png',
          language: 'English',
          category: 'News',
          country: 'Germany',
          color: Colors.green,
          bitrate: '64 kbps',
        ),
      ]);
    }

    try {
      await _audioService.initialize();

      if (!mounted) return;
      if (_audioService.currentStation == null) {
        _currentStation = _stations.first;
      } else {
        _currentStation = _audioService.currentStation;
        _isPlaying = _audioService.isPlaying;
        _isBuffering = _audioService.isBuffering;
      }
    } catch (_) {
      if (mounted) {
        _initError = 'Could not initialize audio player. Pull to retry.';
        _currentStation ??= _stations.first;
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _onStationTap(RadioStation station) async {
    if (_currentStation?.id == station.id && (_isPlaying || _isBuffering)) {
      await _togglePlayback();
      return;
    }
    await _playStation(station);
  }

  Future<void> _playStation(RadioStation station) async {
    try {
      if (mounted) {
        setState(() {
          _currentStation = station;
          _isBuffering = true;
        });
      }
      _showInterstitialIfNeeded();
      await _audioService.playStation(station);
    } catch (_) {
      if (mounted) {
        setState(() => _isBuffering = false);
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Cannot play ${station.name}. Check your internet connection.',
            ),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  Future<void> _togglePlayback() async {
    if (_currentStation == null) {
      if (_stations.isNotEmpty) {
        await _playStation(_stations.first);
      }
      return;
    }
    try {
      if (!_isPlaying && _audioService.currentStation == null) {
        await _playStation(_currentStation!);
      } else {
        await _audioService.togglePlayback();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Playback error. Check your internet connection.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _stopPlayback() async {
    await _audioService.stop();
  }

  String _formatDuration(Duration? duration) {
    return _audioService.formatDuration(duration);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'ArinaCave Radio',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          if (_currentStation != null && (_isPlaying || _isBuffering))
            IconButton(
              icon: const Icon(Icons.stop),
              onPressed: _stopPlayback,
              tooltip: 'Stop',
            ),
          IconButton(
            icon: const Icon(Icons.info_outline),
            onPressed: _showRadioInfo,
            tooltip: 'Info',
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              children: [
                if (_currentStation != null) _buildNowPlayingSection(),
                if (_initError != null)
                  Container(
                    width: double.infinity,
                    color: Colors.amber.shade100,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Text(
                      _initError!,
                      style: TextStyle(
                        color: Colors.amber.shade900,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                Expanded(
                  child:
                      _isLoading
                          ? _buildLoadingShimmer()
                          : RefreshIndicator(
                            onRefresh: _initializeRadio,
                            child: ListView.builder(
                              padding: const EdgeInsets.all(16),
                              itemCount: _stations.length,
                              itemBuilder: (context, index) {
                                return _buildStationCard(_stations[index]);
                              },
                            ),
                          ),
                ),
                _buildBannerAd(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStationLogo(RadioStation station, double size, double radius) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: station.color, width: 1.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius - 1),
        child:
            station.logoUrl.isNotEmpty
                ? Padding(
                  padding: const EdgeInsets.all(4),
                  child: Image.network(
                    station.logoUrl,
                    fit: BoxFit.contain,
                    errorBuilder:
                        (context, error, stackTrace) => Icon(
                          Icons.radio,
                          color: station.color,
                          size: size * 0.5,
                        ),
                  ),
                )
                : Icon(Icons.radio, color: station.color, size: size * 0.5),
      ),
    );
  }

  Widget _buildNowPlayingSection() {
    final station = _currentStation!;
    final hasKnownDuration =
        _totalDuration != null && _totalDuration!.inSeconds > 0;
    final progressValue =
        hasKnownDuration
            ? ((_currentPosition?.inSeconds ?? 0) / _totalDuration!.inSeconds)
                .clamp(0.0, 1.0)
            : (_isPlaying ? 1.0 : 0.0);

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [station.color.withAlpha(45), station.color.withAlpha(15)],
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    _buildStationLogo(station, 60, 12),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                _isPlaying
                                    ? 'NOW PLAYING'
                                    : _isBuffering
                                    ? 'CONNECTING...'
                                    : 'READY TO PLAY',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: station.color,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.6,
                                ),
                              ),
                              if (_isPlaying) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.red,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text(
                                    'LIVE',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            station.name,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            station.description,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: Colors.grey.shade600,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Bitrate: ${station.bitrate}',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey.shade600,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Text(
                      _formatDuration(_currentPosition),
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          minHeight: 4,
                          value: _isBuffering ? null : progressValue,
                          backgroundColor: Colors.grey.shade300,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            station.color,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      hasKnownDuration
                          ? _formatDuration(_totalDuration)
                          : 'LIVE',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color:
                            _isPlaying ? station.color : Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                GestureDetector(
                  onTap: _togglePlayback,
                  child: Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: station.color,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: station.color.withAlpha(90),
                          blurRadius: 10,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child:
                        _isBuffering
                            ? const Center(
                              child: SizedBox(
                                width: 28,
                                height: 28,
                                child: CircularProgressIndicator(
                                  strokeWidth: 3,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.white,
                                  ),
                                ),
                              ),
                            )
                            : Icon(
                              _isPlaying ? Icons.pause : Icons.play_arrow,
                              color: Colors.white,
                              size: 36,
                            ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: Colors.grey.shade300),
        ],
      ),
    );
  }

  Widget _buildStationCard(RadioStation station) {
    final isCurrent = _currentStation?.id == station.id;
    final isCurrentBuffering = isCurrent && _isBuffering;
    final isCurrentPlaying = isCurrent && _isPlaying;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: isCurrent ? 3 : 1,
      color: isCurrent ? station.color.withAlpha(24) : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isCurrent ? station.color : Colors.transparent,
          width: isCurrent ? 2 : 0,
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 10,
        ),
        leading: _buildStationLogo(station, 50, 10),
        title: Text(
          station.name,
          style: TextStyle(
            fontWeight: isCurrent ? FontWeight.bold : FontWeight.w600,
            color: isCurrent ? station.color : null,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Text(
              station.description,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: station.color.withAlpha(28),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.language, size: 12, color: station.color),
                      const SizedBox(width: 4),
                      Text(
                        station.language,
                        style: TextStyle(
                          fontSize: 10,
                          color: station.color,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade200,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    station.country,
                    style: TextStyle(
                      fontSize: 10,
                      color: Colors.grey.shade700,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.green.withAlpha(28),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    station.bitrate,
                    style: TextStyle(
                      fontSize: 10,
                      color: Colors.green.shade700,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        trailing: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: isCurrent ? station.color : Colors.grey.shade200,
            shape: BoxShape.circle,
          ),
          child: Center(
            child:
                isCurrentBuffering
                    ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    )
                    : Icon(
                      isCurrentPlaying ? Icons.pause : Icons.play_arrow,
                      color: isCurrent ? Colors.white : Colors.grey.shade700,
                    ),
          ),
        ),
        onTap: () => _onStationTap(station),
      ),
    );
  }

  Widget _buildLoadingShimmer() {
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: 6,
      itemBuilder: (context, index) {
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: ListTile(
            leading: Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            title: Container(
              width: 150,
              height: 16,
              color: Colors.grey.shade300,
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  height: 12,
                  color: Colors.grey.shade300,
                ),
                const SizedBox(height: 8),
                Container(width: 100, height: 20, color: Colors.grey.shade300),
              ],
            ),
            trailing: Container(
              width: 40,
              height: 40,
              decoration: const BoxDecoration(
                color: Colors.grey,
                shape: BoxShape.circle,
              ),
            ),
          ),
        );
      },
    );
  }

  void _showRadioInfo() {
    showModalBottomSheet(
      context: context,
      builder: (sheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'ArinaCave Radio',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Stream live radio from international news broadcasters. '
                  'Audio continues playing in the background when you navigate away.',
                  style: TextStyle(color: Colors.grey),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Features:',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                _buildInfoItem(Icons.play_arrow, 'Tap any station to play'),
                _buildInfoItem(Icons.volume_up, 'Audio plays in background'),
                _buildInfoItem(Icons.language, 'International news in English'),
                _buildInfoItem(
                  Icons.data_usage,
                  'Optimized low-bitrate streams to save data',
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(sheetCtx),
                    child: const Text('Got it'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildInfoItem(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 20, color: Colors.blue),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
