// news_api_screen.dart
import 'dart:async';
import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

// ----------------------- Responsive Wrapper -----------------------
class ResponsiveWrapper extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const ResponsiveWrapper({
    super.key,
    required this.child,
    this.maxWidth = 640,
  });

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb) {
      return child;
    }

    return Center(
      child: Container(
        constraints: BoxConstraints(maxWidth: maxWidth),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: child,
      ),
    );
  }
}

class _NewsFetchException implements Exception {
  final String message;
  final int? statusCode;
  final bool allowEnvFallback;

  _NewsFetchException(
    this.message, {
    this.statusCode,
    this.allowEnvFallback = false,
  });

  @override
  String toString() => message;
}

class NewsApiScreen extends StatefulWidget {
  const NewsApiScreen({super.key});

  @override
  State<NewsApiScreen> createState() => _NewsApiScreenState();
}

class Article {
  final String title;
  final String description;
  final String url;
  final String urlToImage;
  final DateTime publishedAt;
  final String sourceName;
  final String author;
  final String content;

  Article({
    required this.title,
    required this.description,
    required this.url,
    required this.urlToImage,
    required this.publishedAt,
    required this.sourceName,
    required this.author,
    required this.content,
  });

  factory Article.fromJson(Map<String, dynamic> json) {
    final dynamic rawSource = json['source'];
    String parsedSource = 'Unknown Source';
    if (rawSource is Map &&
        rawSource['name']?.toString().trim().isNotEmpty == true) {
      parsedSource = rawSource['name'].toString().trim();
    } else if (json['sourceName']?.toString().trim().isNotEmpty == true) {
      parsedSource = json['sourceName'].toString().trim();
    }

    final DateTime parsedDate =
        DateTime.tryParse(json['publishedAt']?.toString() ?? '') ??
            DateTime.now();

    return Article(
      title: json['title']?.toString() ?? 'No title',
      description: json['description']?.toString() ?? '',
      url: json['url']?.toString() ?? '',
      urlToImage: json['urlToImage']?.toString() ?? '',
      publishedAt: parsedDate,
      sourceName: parsedSource,
      author: json['author']?.toString() ?? 'Unknown Author',
      content: json['content']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'title': title,
      'description': description,
      'url': url,
      'urlToImage': urlToImage,
      'publishedAt': publishedAt.toIso8601String(),
      'sourceName': sourceName,
      'author': author,
      'content': content,
    };
  }
}

class _NewsApiScreenState extends State<NewsApiScreen> {
  static const String _newsProxyUrl =
      'https://us-central1-lifematters-c466d.cloudfunctions.net/newsProxy';
  static const String _directBaseUrl = 'https://newsapi.org/v2';
  static const String _cachePrefsKey = 'news_cache_v2';
  static const String _bookmarksPrefsKey = 'news_bookmarks_v1';

  List<Article> _articles = [];
  List<Article> _bookmarkedArticles = [];
  bool _showBookmarksOnly = false;
  bool _isLoading = true;
  bool _hasError = false;
  String _errorMessage = '';
  int _activeRequestId = 0;

  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  String _selectedSource = 'al-jazeera-english';

  SharedPreferences? _prefs;
  final Map<String, List<Article>> _cache = {};
  Map<String, DateTime> _cacheTimestamps = {};
  final Duration _cacheDuration = const Duration(minutes: 10);

  final List<Map<String, dynamic>> _sources = [
    {
      'id': 'al-jazeera-english',
      'name': 'Al Jazeera',
      'logo': '🇶🇦',
      'country': 'qa',
      'hasLiveTV': true,
      'liveUrl': 'https://www.aljazeera.com/live',
    },
    {
      'id': 'bbc-news',
      'name': 'BBC News',
      'logo': '🇬🇧',
      'country': 'gb',
      'hasLiveTV': true,
      'liveUrl': 'https://www.bbc.co.uk/iplayer/live/bbcnews',
    },
    {
      'id': 'cnn',
      'name': 'CNN',
      'logo': '🇺🇸',
      'country': 'us',
      'hasLiveTV': true,
      'liveUrl': 'https://edition.cnn.com/live-tv',
    },
    {
      'id': 'reuters',
      'name': 'Reuters',
      'logo': '🌐',
      'country': 'us',
      'hasLiveTV': false,
    },
    {
      'id': 'deutsche-welle',
      'name': 'DW English',
      'logo': '🇩🇪',
      'country': 'de',
      'hasLiveTV': true,
      'liveUrl': 'https://www.dw.com/en/tv/s-10002',
    },
    {
      'id': 'france-24',
      'name': 'France 24',
      'logo': '🇫🇷',
      'country': 'fr',
      'hasLiveTV': true,
      'liveUrl': 'https://www.france24.com/en/live',
    },
    {
      'id': 'nhk-world',
      'name': 'NHK World',
      'logo': '🇯🇵',
      'country': 'jp',
      'hasLiveTV': true,
      'liveUrl': 'https://www3.nhk.or.jp/nhkworld/en/live',
    },
    {
      'id': 'sky-news',
      'name': 'Sky News',
      'logo': '☁️',
      'country': 'gb',
      'hasLiveTV': true,
      'liveUrl': 'https://news.sky.com/watch-live',
    },
    {
      'id': 'channel-newsasia',
      'name': 'CNA',
      'logo': '🇸🇬',
      'country': 'sg',
      'hasLiveTV': true,
      'liveUrl': 'https://www.channelnewsasia.com/watch',
    },
    {
      'id': 'abc-news',
      'name': 'ABC News',
      'logo': '🇦🇺',
      'country': 'au',
      'hasLiveTV': true,
      'liveUrl': 'https://www.abc.net.au/news/live',
    },
    {
      'id': 'cbc-news',
      'name': 'CBC News',
      'logo': '🇨🇦',
      'country': 'ca',
      'hasLiveTV': true,
      'liveUrl': 'https://www.cbc.ca/player/news',
    },
    {
      'id': 'fox-news',
      'name': 'Fox News',
      'logo': '🦊',
      'country': 'us',
      'hasLiveTV': true,
      'liveUrl': 'https://www.foxnews.com/live',
    },
    {
      'id': 'nbc-news',
      'name': 'NBC News',
      'logo': '📺',
      'country': 'us',
      'hasLiveTV': true,
      'liveUrl': 'https://www.nbcnews.com/now',
    },
    {
      'id': 'the-washington-post',
      'name': 'Washington Post',
      'logo': '📰',
      'country': 'us',
      'hasLiveTV': false,
    },
    {
      'id': 'the-new-york-times',
      'name': 'New York Times',
      'logo': '🗽',
      'country': 'us',
      'hasLiveTV': false,
    },
    {
      'id': 'nation',
      'name': 'Daily Nation',
      'logo': '🇰🇪',
      'country': 'ke',
      'hasLiveTV': false,
    },
    {
      'id': 'the-standard',
      'name': 'The Standard',
      'logo': '📰',
      'country': 'ke',
      'hasLiveTV': false,
    },
    {
      'id': 'business-daily',
      'name': 'Business Daily',
      'logo': '💼',
      'country': 'ke',
      'hasLiveTV': false,
    },
    {
      'id': 'the-star',
      'name': 'The Star',
      'logo': '⭐',
      'country': 'ke',
      'hasLiveTV': false,
    },
    {
      'id': 'citizen-tv',
      'name': 'Citizen TV',
      'logo': '📺',
      'country': 'ke',
      'hasLiveTV': true,
      'liveUrl': 'https://citizentv.co.ke/live/',
    },
    {
      'id': 'k24-tv',
      'name': 'K24 TV',
      'logo': '2️⃣4️⃣',
      'country': 'ke',
      'hasLiveTV': true,
      'liveUrl': 'https://www.k24tv.co.ke/live-streaming/',
    },
  ];

  List<Map<String, dynamic>> get _liveTVSources {
    return _sources.where((source) => source['hasLiveTV'] == true).toList();
  }

  List<Article> get _filteredArticles {
    final baseList = _showBookmarksOnly ? _bookmarkedArticles : _articles;
    if (_searchQuery.trim().isEmpty) return baseList;
    final q = _searchQuery.trim().toLowerCase();
    return baseList.where((a) {
      return a.title.toLowerCase().contains(q) ||
          a.description.toLowerCase().contains(q) ||
          a.sourceName.toLowerCase().contains(q);
    }).toList();
  }

  bool get _supportsMobileAds =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  BannerAd? _bannerAd;
  bool _isBannerAdLoaded = false;
  Timer? _bannerRetryTimer;
  Timer? _interstitialTimer;
  Timer? _interstitialRetryTimer;
  InterstitialAd? _interstitialAd;
  DateTime? _lastInterstitialShown;
  int _adCounter = 0;

  bool _showWebView = false;
  bool _isLiveTVMode = false;
  WebViewController? _webViewController;
  bool _isWebViewLoading = false;

  final RefreshController _refreshController = RefreshController(
    initialRefresh: false,
  );

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      if (!mounted) return;
      setState(() {
        _searchQuery = _searchController.text;
      });
    });
    _initializeApp();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _refreshController.dispose();
    _bannerRetryTimer?.cancel();
    _interstitialRetryTimer?.cancel();
    _interstitialTimer?.cancel();
    _bannerAd?.dispose();
    _bannerAd = null;
    _interstitialAd?.dispose();
    _interstitialAd = null;
    super.dispose();
  }

  Future<void> _initializeApp() async {
    await _initializeCacheAndBookmarks();
    if (_supportsMobileAds) {
      _loadBannerAd();
      _loadInterstitialAd();
      _startInterstitialTimer();
    }
    if (mounted) {
      await _loadNews();
    }
  }

  Future<String> _getEnvNewsApiKey() async {
    if (kIsWeb) return '';
    try {
      if (!dotenv.isInitialized) {
        await dotenv.load(fileName: '.env');
      }
      return (dotenv.maybeGet('NEWS_API_KEY') ?? '').trim();
    } catch (_) {
      return '';
    }
  }

  Future<void> _initializeCacheAndBookmarks() async {
    try {
      _prefs = await SharedPreferences.getInstance();

      final cachedData = _prefs!.getString(_cachePrefsKey);
      if (cachedData != null) {
        final data = json.decode(cachedData);
        if (data is Map) {
          final timestamps = data['timestamps'];
          if (timestamps is Map) {
            _cacheTimestamps = timestamps.map(
              (key, value) => MapEntry(
                key.toString(),
                DateTime.tryParse(value.toString()) ?? DateTime(2000),
              ),
            );
          }
          final storedArticles = data['articles'];
          if (storedArticles is Map) {
            for (final entry in storedArticles.entries) {
              final list = entry.value;
              if (list is List) {
                _cache[entry.key.toString()] = list
                    .whereType<Map>()
                    .map((m) => Article.fromJson(Map<String, dynamic>.from(m)))
                    .toList();
              }
            }
          }
        }
      }

      final bookmarkStr = _prefs!.getString(_bookmarksPrefsKey);
      if (bookmarkStr != null) {
        final decoded = json.decode(bookmarkStr);
        if (decoded is List) {
          _bookmarkedArticles = decoded
              .whereType<Map>()
              .map((m) => Article.fromJson(Map<String, dynamic>.from(m)))
              .toList();
        }
      }
    } catch (_) {}
  }

  bool _isBookmarked(Article article) {
    return _bookmarkedArticles.any((a) => a.url == article.url);
  }

  Future<void> _toggleBookmark(Article article) async {
    setState(() {
      if (_isBookmarked(article)) {
        _bookmarkedArticles.removeWhere((a) => a.url == article.url);
      } else {
        _bookmarkedArticles.insert(0, article);
      }
    });

    if (_prefs != null) {
      await _prefs!.setString(
        _bookmarksPrefsKey,
        json.encode(_bookmarkedArticles.map((a) => a.toJson()).toList()),
      );
    }

    if (!mounted) return;
    final saved = _isBookmarked(article);
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(saved ? 'Saved to bookmarks' : 'Removed from bookmarks'),
        backgroundColor: saved ? Colors.blueAccent : Colors.grey.shade800,
        duration: const Duration(seconds: 1),
      ),
    );
  }

  void _loadBannerAd() {
    if (!_supportsMobileAds || !mounted) return;
    _bannerAd?.dispose();
    _bannerAd = null;
    _isBannerAdLoaded = false;

    final banner = BannerAd(
      adUnitId: 'ca-app-pub-1472609237394607/8084106825',
      request: const AdRequest(),
      size: AdSize.banner,
      listener: BannerAdListener(
        onAdLoaded: (Ad ad) {
          if (!mounted) {
            ad.dispose();
            return;
          }
          setState(() {
            _bannerAd = ad as BannerAd;
            _isBannerAdLoaded = true;
          });
        },
        onAdFailedToLoad: (Ad ad, LoadAdError error) {
          ad.dispose();
          if (!mounted) return;
          setState(() {
            _bannerAd = null;
            _isBannerAdLoaded = false;
          });
          _bannerRetryTimer?.cancel();
          _bannerRetryTimer = Timer(const Duration(seconds: 20), () {
            if (mounted && _bannerAd == null) _loadBannerAd();
          });
        },
      ),
    );
    _bannerAd = banner;
    banner.load();
  }

  void _loadInterstitialAd() {
    if (!_supportsMobileAds || !mounted) return;
    InterstitialAd.load(
      adUnitId: 'ca-app-pub-1472609237394607/3819175757',
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (InterstitialAd ad) {
          if (!mounted) {
            ad.dispose();
            return;
          }
          _interstitialAd = ad;
        },
        onAdFailedToLoad: (LoadAdError error) {
          _interstitialAd = null;
          _interstitialRetryTimer?.cancel();
          _interstitialRetryTimer = Timer(const Duration(seconds: 30), () {
            if (mounted && _interstitialAd == null) _loadInterstitialAd();
          });
        },
      ),
    );
  }

  void _showInterstitialAd() {
    if (!_supportsMobileAds) return;
    final ad = _interstitialAd;
    if (ad == null) return;

    final now = DateTime.now();
    if (_lastInterstitialShown != null &&
        now.difference(_lastInterstitialShown!).inSeconds < 60) {
      return;
    }

    _interstitialAd = null;
    _lastInterstitialShown = now;

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (InterstitialAd shownAd) {
        shownAd.dispose();
        if (mounted) _loadInterstitialAd();
      },
      onAdFailedToShowFullScreenContent:
          (InterstitialAd shownAd, AdError error) {
        shownAd.dispose();
        if (mounted) _loadInterstitialAd();
      },
    );

    try {
      ad.show();
    } catch (_) {
      ad.dispose();
      if (mounted) _loadInterstitialAd();
    }
  }

  void _startInterstitialTimer() {
    if (!_supportsMobileAds) return;
    _interstitialTimer?.cancel();
    _interstitialTimer = Timer.periodic(const Duration(minutes: 5), (timer) {
      if (mounted) {
        _showInterstitialAd();
      }
    });
  }

  String _buildCacheKey() => 'news:$_selectedSource';

  List<Article>? _getCachedArticles() {
    final key = _buildCacheKey();
    final timestamp = _cacheTimestamps[key];

    if (timestamp != null &&
        DateTime.now().difference(timestamp) < _cacheDuration &&
        _cache[key] != null) {
      return _cache[key]!;
    }
    return null;
  }

  void _cacheArticles(List<Article> articles) {
    final key = _buildCacheKey();
    _cache[key] = articles;
    _cacheTimestamps[key] = DateTime.now();

    if (_cacheTimestamps.length > 8) {
      final oldestEntry = _cacheTimestamps.entries.reduce(
        (a, b) => a.value.isBefore(b.value) ? a : b,
      );
      _cacheTimestamps.remove(oldestEntry.key);
      _cache.remove(oldestEntry.key);
    }

    if (_prefs != null) {
      final data = {
        'timestamps': _cacheTimestamps.map(
          (k, v) => MapEntry(k, v.toIso8601String()),
        ),
        'articles': _cache.map(
          (k, list) => MapEntry(k, list.map((a) => a.toJson()).toList()),
        ),
      };
      _prefs!.setString(_cachePrefsKey, json.encode(data));
    }
  }

  Future<List<Article>> _fetchArticlesFromUri(Uri uri) async {
    final http.Response response;
    try {
      response = await http.get(uri).timeout(const Duration(seconds: 25));
    } catch (e) {
      throw _NewsFetchException(e.toString(), allowEnvFallback: true);
    }

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      if (data is Map && data['status'] == 'ok') {
        final List<Article> articles = [];
        final rawArticles = data['articles'];
        if (rawArticles is List) {
          for (final articleJson in rawArticles) {
            if (articleJson is Map) {
              final article = Article.fromJson(
                Map<String, dynamic>.from(articleJson),
              );
              if (article.title != '[Removed]' && article.url.isNotEmpty) {
                articles.add(article);
              }
            }
          }
        }
        return articles;
      }
      final msg = data is Map
          ? (data['message'] ?? data['error'] ?? 'API error')
          : 'API error';
      throw _NewsFetchException(
        msg.toString(),
        statusCode: response.statusCode,
        allowEnvFallback: false,
      );
    }

    String serverMsg = 'Failed to load news (HTTP ${response.statusCode})';
    try {
      final errJson = json.decode(response.body);
      if (errJson is Map && errJson['error'] != null) {
        serverMsg = errJson['error'].toString();
      } else if (errJson is Map && errJson['message'] != null) {
        serverMsg = errJson['message'].toString();
      }
    } catch (_) {}

    final bool shouldFallback = response.statusCode == 426 ||
        response.statusCode == 401 ||
        response.statusCode == 403 ||
        response.statusCode >= 500;

    if (response.statusCode == 426) {
      serverMsg =
          'NewsAPI returned HTTP 426 (free plan requires paid server tier or mobile .env fallback key).';
    }

    throw _NewsFetchException(
      serverMsg,
      statusCode: response.statusCode,
      allowEnvFallback: shouldFallback,
    );
  }

  Future<List<Article>> _fetchWithProxyThenEnvFallback({
    required Map<String, String> queryParams,
    required bool useEverythingEndpoint,
  }) async {
    final proxyUri =
        Uri.parse(_newsProxyUrl).replace(queryParameters: queryParams);

    try {
      return await _fetchArticlesFromUri(proxyUri);
    } on _NewsFetchException catch (proxyError) {
      if (!kIsWeb && proxyError.allowEnvFallback) {
        final envKey = await _getEnvNewsApiKey();
        if (envKey.isNotEmpty) {
          final directEndpoint = useEverythingEndpoint
              ? '$_directBaseUrl/everything'
              : '$_directBaseUrl/top-headlines';
          final directParams = Map<String, String>.from(queryParams)
            ..['apiKey'] = envKey;
          final directUri =
              Uri.parse(directEndpoint).replace(queryParameters: directParams);
          return await _fetchArticlesFromUri(directUri);
        }
      }
      rethrow;
    }
  }

  Future<void> _loadNews({bool isRefresh = false}) async {
    final int requestId = ++_activeRequestId;

    if (!isRefresh && mounted) {
      setState(() {
        _isLoading = true;
        _hasError = false;
      });
    }

    if (!isRefresh) {
      final cached = _getCachedArticles();
      if (cached != null && cached.isNotEmpty) {
        if (!mounted || requestId != _activeRequestId) return;
        setState(() {
          _articles = cached;
          _isLoading = false;
        });
        return;
      }
    }

    try {
      final sourceObj = _sources.firstWhere(
        (s) => s['id'] == _selectedSource,
        orElse: () => _sources.first,
      );
      final sourceName = sourceObj['name'].toString();
      final isSearchSource =
          _selectedSource == 'citizen-tv' || _selectedSource == 'k24-tv';

      List<Article> articles = [];

      if (isSearchSource) {
        articles = await _fetchWithProxyThenEnvFallback(
          queryParams: {
            'q': sourceName,
            'pageSize': '30',
            'sortBy': 'publishedAt',
          },
          useEverythingEndpoint: true,
        );
      } else {
        try {
          articles = await _fetchWithProxyThenEnvFallback(
            queryParams: {'sources': _selectedSource, 'pageSize': '30'},
            useEverythingEndpoint: false,
          );
        } on _NewsFetchException catch (e) {
          if (e.statusCode == 400 ||
              e.message.toLowerCase().contains('source')) {
            articles = [];
          } else {
            rethrow;
          }
        }

        if (articles.isEmpty) {
          articles = await _fetchWithProxyThenEnvFallback(
            queryParams: {
              'q': sourceName,
              'pageSize': '30',
              'sortBy': 'publishedAt',
            },
            useEverythingEndpoint: true,
          );
        }
      }

      if (!mounted || requestId != _activeRequestId) return;

      _cacheArticles(articles);

      setState(() {
        _articles = articles;
        _hasError = false;
        _isLoading = false;
      });

      _adCounter++;
      if (_adCounter % 3 == 0 && !isRefresh) {
        _showInterstitialAd();
      }
    } catch (e) {
      if (!mounted || requestId != _activeRequestId) return;
      setState(() {
        _hasError = true;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
        _isLoading = false;
      });
    } finally {
      if (isRefresh && mounted) {
        _refreshController.refreshCompleted();
      }
    }
  }

  void _onRefresh() async {
    await _loadNews(isRefresh: true);
  }

  void _changeSource(String sourceId, {bool closeDrawer = false}) {
    setState(() {
      _showBookmarksOnly = false;
      _selectedSource = sourceId;
    });
    _loadNews();
    if (closeDrawer && Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }

  WebViewController _createWebViewController(Uri uri) {
    return WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int progress) {
            if (!mounted) return;
            setState(() {
              _isWebViewLoading = progress < 100;
            });
          },
          onPageStarted: (String url) {
            if (!mounted) return;
            setState(() {
              _isWebViewLoading = true;
            });
          },
          onPageFinished: (String url) {
            if (!mounted) return;
            setState(() {
              _isWebViewLoading = false;
            });
          },
          onWebResourceError: (WebResourceError error) {
            if (!mounted) return;
            setState(() {
              _isWebViewLoading = false;
            });
          },
          onNavigationRequest: (NavigationRequest request) {
            final lower = request.url.toLowerCase();
            if (lower.startsWith('mailto:') ||
                lower.startsWith('tel:') ||
                lower.startsWith('sms:') ||
                lower.startsWith('whatsapp:') ||
                lower.startsWith('intent:')) {
              final extUri = Uri.tryParse(request.url);
              if (extUri != null) {
                launchUrl(extUri, mode: LaunchMode.externalApplication);
              }
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      )
      ..loadRequest(uri);
  }

  void _openFullArticle(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Invalid article link'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (kIsWeb) {
      try {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open article'),
            backgroundColor: Colors.red,
            duration: Duration(seconds: 3),
          ),
        );
      }
      return;
    }

    _isLiveTVMode = false;
    _webViewController = _createWebViewController(uri);

    setState(() {
      _showWebView = true;
    });
  }

  void _openLiveTV(String liveUrl) async {
    final uri = Uri.tryParse(liveUrl);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return;

    if (kIsWeb) {
      try {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not open: $liveUrl'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 3),
          ),
        );
      }
      return;
    }

    _isLiveTVMode = true;
    _webViewController = _createWebViewController(uri);

    setState(() {
      _showWebView = true;
    });
  }

  void _closeWebView() {
    _webViewController = null;
    setState(() {
      _showWebView = false;
      _isLiveTVMode = false;
    });
  }

  void _shareArticle(Article article) async {
    try {
      final params = ShareParams(
        text: '${article.title}\n\nRead more: ${article.url}',
        subject: 'Check out this news article',
      );
      await SharePlus.instance.share(params);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to share article'),
          backgroundColor: Colors.red,
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  void _copyArticleLink(Article article) {
    Clipboard.setData(ClipboardData(text: article.url));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Link copied'),
        backgroundColor: Colors.green,
        duration: Duration(seconds: 1),
      ),
    );
  }

  String _formatRelativeTime(DateTime publishedAt) {
    final diff = DateTime.now().difference(publishedAt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return DateFormat('MMM dd, HH:mm').format(publishedAt);
  }

  bool _hasValidImageUrl(String url) {
    final uri = Uri.tryParse(url);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  Widget _buildErrorWidget() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(28),
      children: [
        const SizedBox(height: 60),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFF14161B),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.redAccent.withValues(alpha: 0.3)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.cloud_off_rounded,
                  size: 40,
                  color: Colors.redAccent,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Unable to Load News',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _errorMessage,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: () => _loadNews(isRefresh: true),
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Try Again'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blueAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLoadingWidget() {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
      itemCount: 5,
      itemBuilder: (context, index) {
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF14161B),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 180,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.grey.shade800.withValues(alpha: 0.45),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(16),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 18,
                      width: 100,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade800.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      height: 14,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade800.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      height: 14,
                      width: MediaQuery.of(context).size.width * 0.55,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade800.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSourceQuickStrip() {
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: Colors.black,
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        itemCount: _sources.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          if (index == 0) {
            return InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () {
                setState(() {
                  _showBookmarksOnly = !_showBookmarksOnly;
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: _showBookmarksOnly
                      ? Colors.amber.withValues(alpha: 0.22)
                      : const Color(0xFF161920),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _showBookmarksOnly
                        ? Colors.amber
                        : Colors.white.withValues(alpha: 0.1),
                    width: _showBookmarksOnly ? 1.4 : 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _showBookmarksOnly
                          ? Icons.bookmark
                          : Icons.bookmark_border,
                      size: 14,
                      color: _showBookmarksOnly ? Colors.amber : Colors.white70,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Saved (${_bookmarkedArticles.length})',
                      style: TextStyle(
                        color:
                            _showBookmarksOnly ? Colors.amber : Colors.white70,
                        fontSize: 12,
                        fontWeight: _showBookmarksOnly
                            ? FontWeight.bold
                            : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          final source = _sources[index - 1];
          final id = source['id'].toString();
          final isSelected = !_showBookmarksOnly && id == _selectedSource;
          final hasLive = source['hasLiveTV'] == true;

          return InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => _changeSource(id),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: isSelected
                    ? Colors.blueAccent.withValues(alpha: 0.22)
                    : const Color(0xFF161920),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isSelected
                      ? Colors.blueAccent
                      : Colors.white.withValues(alpha: 0.1),
                  width: isSelected ? 1.4 : 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    source['logo']?.toString() ?? '📰',
                    style: const TextStyle(fontSize: 13),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    source['name']?.toString() ?? '',
                    style: TextStyle(
                      color: isSelected ? Colors.white : Colors.white70,
                      fontSize: 12,
                      fontWeight:
                          isSelected ? FontWeight.bold : FontWeight.w500,
                    ),
                  ),
                  if (hasLive) ...[
                    const SizedBox(width: 5),
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: Colors.redAccent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildArticleItem(Article article, {bool isFeatured = false}) {
    final sourceHasLiveTV = _checkIfSourceHasLiveTV(article.sourceName);
    final bookmarked = _isBookmarked(article);
    final hasValidImage = _hasValidImageUrl(article.urlToImage);
    final double maxImageHeight = isFeatured ? 340 : 280;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      color: const Color(0xFF14161B),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isFeatured
              ? Colors.blueAccent.withValues(alpha: 0.35)
              : Colors.white.withValues(alpha: 0.08),
          width: 1,
        ),
      ),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openFullArticle(article.url),
        onLongPress: () => _copyArticleLink(article),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hasValidImage)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                child: Stack(
                  children: [
                    Container(
                      width: double.infinity,
                      constraints: BoxConstraints(maxHeight: maxImageHeight),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0B0D11),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: CachedNetworkImage(
                          imageUrl: article.urlToImage,
                          fit: BoxFit.contain,
                          placeholder: (context, url) => const SizedBox(
                            height: 180,
                            child: Center(
                              child: CircularProgressIndicator(
                                color: Colors.blueAccent,
                                strokeWidth: 2,
                              ),
                            ),
                          ),
                          errorWidget: (context, url, error) => const SizedBox(
                            height: 160,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.article,
                                  size: 38,
                                  color: Colors.grey,
                                ),
                                SizedBox(height: 6),
                                Text(
                                  'Image unavailable',
                                  style: TextStyle(
                                    color: Colors.grey,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (isFeatured)
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.blueAccent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text(
                            'TOP STORY',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                      ),
                    if (sourceHasLiveTV)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: ElevatedButton.icon(
                          onPressed: () {
                            final liveUrl = _getLiveTVUrl(article.sourceName);
                            if (liveUrl.isNotEmpty) _openLiveTV(liveUrl);
                          },
                          icon: const Icon(Icons.live_tv, size: 14),
                          label: const Text(
                            'LIVE',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.redAccent,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: _getSourceColor(article.sourceName),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _getSourceEmoji(article.sourceName),
                                style: const TextStyle(fontSize: 12),
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  article.sourceName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.schedule,
                        size: 12,
                        color: Colors.grey.shade400,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _formatRelativeTime(article.publishedAt),
                        style: TextStyle(
                          color: Colors.grey.shade400,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    article.title,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: isFeatured ? 16.5 : 15,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (article.description.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      article.description,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                        height: 1.4,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (sourceHasLiveTV)
                        OutlinedButton.icon(
                          onPressed: () {
                            final liveUrl = _getLiveTVUrl(article.sourceName);
                            if (liveUrl.isNotEmpty) _openLiveTV(liveUrl);
                          },
                          icon: const Icon(
                            Icons.live_tv,
                            size: 14,
                            color: Colors.redAccent,
                          ),
                          label: const Text(
                            'Watch Live',
                            style: TextStyle(
                              color: Colors.redAccent,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(
                              color: Colors.redAccent.withValues(alpha: 0.45),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            minimumSize: const Size(0, 32),
                          ),
                        ),
                      const Spacer(),
                      IconButton(
                        onPressed: () => _toggleBookmark(article),
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          bookmarked ? Icons.bookmark : Icons.bookmark_border,
                          color: bookmarked ? Colors.amber : Colors.white70,
                          size: 19,
                        ),
                        tooltip: bookmarked ? 'Remove bookmark' : 'Save',
                      ),
                      IconButton(
                        onPressed: () => _shareArticle(article),
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(
                          Icons.share_outlined,
                          color: Colors.lightBlueAccent,
                          size: 19,
                        ),
                        tooltip: 'Share',
                      ),
                      const SizedBox(width: 4),
                      ElevatedButton.icon(
                        onPressed: () => _openFullArticle(article.url),
                        icon: const Icon(Icons.menu_book_rounded, size: 14),
                        label: const Text(
                          'Read',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blueAccent,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          minimumSize: const Size(0, 32),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _checkIfSourceHasLiveTV(String sourceName) {
    final lowerName = sourceName.toLowerCase();
    for (final source in _sources) {
      final candidate = source['name']?.toString().toLowerCase() ?? '';
      if (candidate.isNotEmpty &&
          (candidate.contains(lowerName) || lowerName.contains(candidate))) {
        return source['hasLiveTV'] == true;
      }
    }
    final selected = _sources.firstWhere(
      (s) => s['id'] == _selectedSource,
      orElse: () => const {},
    );
    return selected['hasLiveTV'] == true;
  }

  String _getLiveTVUrl(String sourceName) {
    final lowerName = sourceName.toLowerCase();
    for (final source in _sources) {
      final candidate = source['name']?.toString().toLowerCase() ?? '';
      if (candidate.isNotEmpty &&
          (candidate.contains(lowerName) || lowerName.contains(candidate))) {
        return source['liveUrl']?.toString() ?? '';
      }
    }
    final selected = _sources.firstWhere(
      (s) => s['id'] == _selectedSource,
      orElse: () => const {},
    );
    return selected['liveUrl']?.toString() ?? '';
  }

  Color _getSourceColor(String sourceName) {
    final lowerName = sourceName.toLowerCase();
    if (lowerName.contains('al jazeera')) return Colors.blue.shade900;
    if (lowerName.contains('bbc')) return Colors.red.shade900;
    if (lowerName.contains('cnn')) return Colors.red;
    if (lowerName.contains('reuters')) return Colors.orange.shade800;
    if (lowerName.contains('dw')) return Colors.blue.shade700;
    if (lowerName.contains('france')) return Colors.blue.shade600;
    if (lowerName.contains('nhk')) return Colors.green.shade800;
    if (lowerName.contains('sky')) return Colors.blue.shade500;
    if (lowerName.contains('cna')) return Colors.red.shade700;
    if (lowerName.contains('abc')) return Colors.blue;
    if (lowerName.contains('cbc')) return Colors.red.shade600;
    if (lowerName.contains('fox')) return Colors.blue.shade700;
    if (lowerName.contains('nbc')) return Colors.blue.shade600;
    if (lowerName.contains('washington')) return Colors.blueGrey;
    if (lowerName.contains('new york')) return Colors.black;
    if (lowerName.contains('nation')) return Colors.green.shade800;
    if (lowerName.contains('standard')) return Colors.blue;
    if (lowerName.contains('business daily')) return Colors.amber.shade800;
    if (lowerName.contains('star')) return Colors.yellow.shade800;
    if (lowerName.contains('citizen')) return Colors.orange.shade800;
    if (lowerName.contains('k24')) return Colors.purple;
    return Colors.grey.shade700;
  }

  String _getSourceEmoji(String sourceName) {
    final lowerName = sourceName.toLowerCase();
    if (lowerName.contains('al jazeera')) return '🇶🇦';
    if (lowerName.contains('bbc')) return '🇬🇧';
    if (lowerName.contains('cnn')) return '🇺🇸';
    if (lowerName.contains('reuters')) return '🌐';
    if (lowerName.contains('dw')) return '🇩🇪';
    if (lowerName.contains('france')) return '🇫🇷';
    if (lowerName.contains('nhk')) return '🇯🇵';
    if (lowerName.contains('sky')) return '☁️';
    if (lowerName.contains('cna')) return '🇸🇬';
    if (lowerName.contains('abc')) return '🇦🇺';
    if (lowerName.contains('cbc')) return '🇨🇦';
    if (lowerName.contains('fox')) return '🦊';
    if (lowerName.contains('nbc')) return '📺';
    if (lowerName.contains('washington')) return '📰';
    if (lowerName.contains('new york')) return '🗽';
    if (lowerName.contains('nation')) return '🇰🇪';
    if (lowerName.contains('standard')) return '📰';
    if (lowerName.contains('business daily')) return '💼';
    if (lowerName.contains('star')) return '⭐';
    if (lowerName.contains('citizen')) return '📺';
    if (lowerName.contains('k24')) return '2️⃣4️⃣';
    return '📰';
  }

  Widget _buildWebView() {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(
          _isLiveTVMode ? '📺 Live TV' : '📰 Article',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: _closeWebView,
        ),
        actions: [
          if (_isWebViewLoading)
            const Padding(
              padding: EdgeInsets.all(16.0),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              ),
            ),
          if (_webViewController != null)
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () => _webViewController!.reload(),
            ),
          if (_webViewController != null && !_isLiveTVMode)
            IconButton(
              icon: const Icon(Icons.open_in_browser),
              onPressed: () async {
                try {
                  final currentUrl = await _webViewController!.currentUrl();
                  if (currentUrl != null) {
                    await launchUrl(
                      Uri.parse(currentUrl),
                      mode: LaunchMode.externalApplication,
                    );
                  }
                } catch (_) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Could not open in browser'),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              },
            ),
        ],
      ),
      body: SafeArea(
        child: _webViewController != null
            ? WebViewWidget(controller: _webViewController!)
            : const Center(child: CircularProgressIndicator()),
      ),
    );
  }

  Widget _buildDrawer() {
    return Drawer(
      backgroundColor: const Color(0xFF14161B),
      child: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
              width: double.infinity,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF0D1B2A), Colors.black],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '📰 News Sources',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Global & Kenyan news channels',
                    style: TextStyle(
                      color: Colors.grey.shade400,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(8),
                itemCount: _sources.length,
                itemBuilder: (context, index) {
                  final source = _sources[index];
                  final isSelected =
                      !_showBookmarksOnly && _selectedSource == source['id'];
                  final hasLiveTV = source['hasLiveTV'] == true;

                  return ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    leading: Text(
                      source['logo']?.toString() ?? '📰',
                      style: const TextStyle(fontSize: 22),
                    ),
                    title: Text(
                      source['name']?.toString() ?? '',
                      style: TextStyle(
                        color:
                            isSelected ? Colors.lightBlueAccent : Colors.white,
                        fontWeight:
                            isSelected ? FontWeight.bold : FontWeight.w500,
                      ),
                    ),
                    trailing: hasLiveTV
                        ? const Icon(
                            Icons.live_tv,
                            color: Colors.redAccent,
                            size: 18,
                          )
                        : null,
                    selected: isSelected,
                    selectedTileColor:
                        Colors.blueAccent.withValues(alpha: 0.18),
                    onTap: () =>
                        _changeSource(source['id']!, closeDrawer: true),
                  );
                },
              ),
            ),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.black,
                border: Border(top: BorderSide(color: Colors.grey.shade800)),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    color: Colors.grey.shade400,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${_sources.length} sources available',
                    style: TextStyle(
                      color: Colors.grey.shade400,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveTVPopup() {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.live_tv, color: Colors.redAccent, size: 26),
      tooltip: 'Watch Live TV',
      color: const Color(0xFF1B1E26),
      offset: const Offset(0, 50),
      itemBuilder: (context) {
        return _liveTVSources.map((source) {
          return PopupMenuItem<String>(
            value: source['liveUrl']?.toString() ?? '',
            child: Row(
              children: [
                Text(
                  source['logo']?.toString() ?? '📺',
                  style: const TextStyle(fontSize: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    source['name']?.toString() ?? '',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const Icon(Icons.live_tv, color: Colors.redAccent, size: 16),
              ],
            ),
          );
        }).toList();
      },
      onSelected: (liveUrl) {
        if (liveUrl.isNotEmpty) _openLiveTV(liveUrl);
      },
    );
  }

  Widget _buildNewsBody() {
    final visibleArticles = _filteredArticles;

    return Column(
      children: [
        _buildSourceQuickStrip(),
        Expanded(
          child: SmartRefresher(
            controller: _refreshController,
            onRefresh: _onRefresh,
            enablePullDown: !_showBookmarksOnly,
            enablePullUp: false,
            header: const ClassicHeader(
              completeText: 'Refresh complete',
              refreshingText: 'Loading latest news...',
              releaseText: 'Release to refresh',
              idleText: 'Pull down to refresh',
              textStyle: TextStyle(color: Colors.white),
            ),
            child: !_showBookmarksOnly && _isLoading
                ? _buildLoadingWidget()
                : !_showBookmarksOnly && _hasError
                    ? _buildErrorWidget()
                    : visibleArticles.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              const SizedBox(height: 120),
                              Center(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      _showBookmarksOnly
                                          ? Icons.bookmark_border
                                          : Icons.article_outlined,
                                      size: 64,
                                      color: Colors.grey,
                                    ),
                                    const SizedBox(height: 16),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 32,
                                      ),
                                      child: Text(
                                        _searchQuery.isNotEmpty
                                            ? 'No matching headlines for "$_searchQuery"'
                                            : (_showBookmarksOnly
                                                ? 'No saved articles yet. Tap the bookmark icon on any story.'
                                                : 'No articles found'),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 16,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    if (_searchQuery.isNotEmpty ||
                                        !_showBookmarksOnly)
                                      ElevatedButton(
                                        onPressed: _searchQuery.isNotEmpty
                                            ? () => _searchController.clear()
                                            : () => _loadNews(isRefresh: true),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.blueAccent,
                                          foregroundColor: Colors.white,
                                        ),
                                        child: Text(
                                          _searchQuery.isNotEmpty
                                              ? 'Clear Search'
                                              : 'Retry',
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.only(top: 6, bottom: 72),
                            itemCount: visibleArticles.length,
                            itemBuilder: (context, index) => _buildArticleItem(
                              visibleArticles[index],
                              isFeatured: index == 0 &&
                                  _searchQuery.isEmpty &&
                                  !_showBookmarksOnly,
                            ),
                          ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentSource = _sources.firstWhere(
      (s) => s['id'] == _selectedSource,
      orElse: () => _sources.first,
    );
    final sourceName = currentSource['name'] ?? 'News';
    final sourceLogo = currentSource['logo'] ?? '📰';

    return PopScope(
      canPop: !_showWebView,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (_showWebView) {
          if (_webViewController != null &&
              await _webViewController!.canGoBack()) {
            await _webViewController!.goBack();
          } else {
            _closeWebView();
          }
        }
      },
      child: _showWebView
          ? _buildWebView()
          : Scaffold(
              key: _scaffoldKey,
              backgroundColor: Colors.black,
              drawer: _buildDrawer(),
              appBar: AppBar(
                backgroundColor: Colors.black,
                elevation: 0,
                leading: IconButton(
                  icon: const Icon(Icons.menu, color: Colors.white),
                  onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                ),
                title: _isSearching
                    ? TextField(
                        controller: _searchController,
                        autofocus: true,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                        ),
                        decoration: const InputDecoration(
                          hintText: 'Filter headlines...',
                          hintStyle: TextStyle(color: Colors.white54),
                          border: InputBorder.none,
                        ),
                      )
                    : Row(
                        children: [
                          Text(
                            _showBookmarksOnly ? '🔖 ' : '$sourceLogo ',
                            style: const TextStyle(fontSize: 20),
                          ),
                          Flexible(
                            child: Text(
                              _showBookmarksOnly
                                  ? 'Saved Articles'
                                  : '$sourceName News',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 18,
                              ),
                            ),
                          ),
                        ],
                      ),
                actions: [
                  IconButton(
                    icon: Icon(
                      _isSearching ? Icons.close : Icons.search,
                      color: Colors.white,
                    ),
                    tooltip: _isSearching ? 'Close search' : 'Filter headlines',
                    onPressed: () {
                      setState(() {
                        if (_isSearching) {
                          _searchController.clear();
                        }
                        _isSearching = !_isSearching;
                      });
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh, color: Colors.white),
                    tooltip: 'Refresh news',
                    onPressed: () => _loadNews(isRefresh: true),
                  ),
                  _buildLiveTVPopup(),
                  const SizedBox(width: 4),
                ],
              ),
              body: SafeArea(
                child: ResponsiveWrapper(
                  maxWidth: 640,
                  child: _buildNewsBody(),
                ),
              ),
              bottomNavigationBar: SafeArea(
                top: false,
                child:
                    _supportsMobileAds && _isBannerAdLoaded && _bannerAd != null
                        ? Container(
                            width: _bannerAd!.size.width.toDouble(),
                            height: _bannerAd!.size.height.toDouble(),
                            color: Colors.black,
                            alignment: Alignment.center,
                            child: AdWidget(
                              key: ObjectKey(_bannerAd!),
                              ad: _bannerAd!,
                            ),
                          )
                        : Container(
                            height: 48,
                            decoration: BoxDecoration(
                              color: Colors.black,
                              border: Border(
                                top: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.08),
                                ),
                              ),
                            ),
                            child: const Center(
                              child: Text(
                                '📰 Global News Hub',
                                style: TextStyle(
                                  color: Colors.white54,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
              ),
            ),
    );
  }
}
