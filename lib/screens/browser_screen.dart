// lib/screens/browser_screen.dart
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

// Ad unit IDs
const String _bannerAdUnitId = 'ca-app-pub-1472609237394607/7118264698';
const String _interstitialAdUnitId = 'ca-app-pub-1472609237394607/3819175757';

class BrowserScreen extends StatefulWidget {
  final String? initialUrl;

  const BrowserScreen({super.key, this.initialUrl});

  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen>
    with AutomaticKeepAliveClientMixin {
  // WebView controller
  WebViewController? _controller;

  // Separate controllers/focus nodes to avoid duplicate FocusNode crashes
  final TextEditingController _urlController = TextEditingController();
  final FocusNode _urlFocusNode = FocusNode();
  final TextEditingController _homeSearchController = TextEditingController();
  final FocusNode _homeSearchFocusNode = FocusNode();

  // Navigation & UI state
  bool _isLoading = false;
  double _progress = 0.0;
  String _currentUrl = '';
  String _currentTitle = '';
  String? _webErrorMessage;
  bool _showHomepage = true;
  bool _showSearchSuggestions = false;
  bool _canGoBack = false;
  bool _canGoForward = false;
  String _searchQuery = '';

  // History & Bookmarks
  final List<Map<String, String>> _history = [];
  final List<Map<String, String>> _bookmarks = [];

  // AdMob
  BannerAd? _bannerAd;
  InterstitialAd? _interstitialAd;
  bool _isBannerAdLoaded = false;
  bool _isInterstitialAdLoaded = false;
  int _navigationCount = 0;
  DateTime? _lastInterstitialShown;

  // User agents
  static const String _mobileUserAgent =
      'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';
  static const String _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

  // Common ad/tracker host fragments for lightweight ad blocking
  static const List<String> _blockedAdHosts = [
    'doubleclick.net',
    'googlesyndication.com',
    'adservice.google.',
    'ads.yahoo.com',
    'adnxs.com',
    'taboola.com',
    'outbrain.com',
    'popads.net',
    'propellerads.com',
    'scorecardresearch.com',
  ];

  // Downloadable file extensions
  static const List<String> _downloadExtensions = [
    '.apk',
    '.zip',
    '.rar',
    '.7z',
    '.tar',
    '.gz',
    '.pdf',
    '.doc',
    '.docx',
    '.xls',
    '.xlsx',
    '.ppt',
    '.pptx',
    '.mp3',
    '.mp4',
    '.exe',
    '.dmg',
  ];

  // Search engines
  static const Map<String, Map<String, dynamic>> _searchEngines = {
    'google': {
      'name': 'Google',
      'url': 'https://www.google.com/search?q=',
      'icon': Icons.search,
      'color': Colors.blue,
    },
    'bing': {
      'name': 'Bing',
      'url': 'https://www.bing.com/search?q=',
      'icon': Icons.explore,
      'color': Colors.teal,
    },
    'duckduckgo': {
      'name': 'DuckDuckGo',
      'url': 'https://duckduckgo.com/?q=',
      'icon': Icons.security,
      'color': Colors.orange,
    },
    'youtube': {
      'name': 'YouTube',
      'url': 'https://www.youtube.com/results?search_query=',
      'icon': Icons.play_circle_filled,
      'color': Colors.red,
    },
    'wikipedia': {
      'name': 'Wikipedia',
      'url': 'https://en.wikipedia.org/w/index.php?search=',
      'icon': Icons.menu_book,
      'color': Colors.blueGrey,
    },
  };

  // Quick apps
  static const List<Map<String, dynamic>> _quickApps = [
    {
      'name': 'DeepSeek',
      'url': 'https://chat.deepseek.com',
      'icon': Icons.psychology,
      'color': Colors.deepPurple,
      'description': 'AI Assistant',
      'category': 'AI',
    },
    {
      'name': 'ChatGPT',
      'url': 'https://chat.openai.com',
      'icon': Icons.smart_toy,
      'color': Colors.green,
      'description': 'AI Assistant',
      'category': 'AI',
    },
    {
      'name': 'Google',
      'url': 'https://www.google.com',
      'icon': Icons.search,
      'color': Colors.blue,
      'description': 'Search the web',
      'category': 'Search',
    },
    {
      'name': 'TikTok',
      'url': 'https://www.tiktok.com',
      'icon': Icons.music_note,
      'color': Color(0xFF1E1E1E),
      'description': 'Short videos',
      'category': 'Social',
    },
    {
      'name': 'Instagram',
      'url': 'https://www.instagram.com',
      'icon': Icons.camera_alt,
      'color': Colors.pink,
      'description': 'Photo sharing',
      'category': 'Social',
    },
    {
      'name': 'X / Twitter',
      'url': 'https://x.com',
      'icon': Icons.chat,
      'color': Colors.lightBlue,
      'description': 'Social media',
      'category': 'Social',
    },
    {
      'name': 'Reddit',
      'url': 'https://www.reddit.com',
      'icon': Icons.forum,
      'color': Colors.deepOrange,
      'description': 'Online community',
      'category': 'Social',
    },
    {
      'name': 'Facebook',
      'url': 'https://www.facebook.com',
      'icon': Icons.people,
      'color': Colors.indigo,
      'description': 'Social network',
      'category': 'Social',
    },
    {
      'name': 'WhatsApp',
      'url': 'https://web.whatsapp.com',
      'icon': Icons.chat_bubble,
      'color': Colors.green,
      'description': 'Messaging',
      'category': 'Social',
    },
    {
      'name': 'Telegram',
      'url': 'https://web.telegram.org',
      'icon': Icons.send,
      'color': Colors.blue,
      'description': 'Secure messaging',
      'category': 'Social',
    },
    {
      'name': 'YouTube',
      'url': 'https://www.youtube.com',
      'icon': Icons.play_circle_filled,
      'color': Colors.red,
      'description': 'Watch videos',
      'category': 'Entertainment',
    },
    {
      'name': 'Netflix',
      'url': 'https://www.netflix.com',
      'icon': Icons.movie,
      'color': Colors.redAccent,
      'description': 'Stream movies',
      'category': 'Entertainment',
    },
    {
      'name': 'Spotify',
      'url': 'https://open.spotify.com',
      'icon': Icons.headphones,
      'color': Colors.green,
      'description': 'Music streaming',
      'category': 'Entertainment',
    },
    {
      'name': 'GitHub',
      'url': 'https://github.com',
      'icon': Icons.code,
      'color': Color(0xFF24292E),
      'description': 'Code repository',
      'category': 'Development',
    },
    {
      'name': 'Stack Overflow',
      'url': 'https://stackoverflow.com',
      'icon': Icons.help_outline,
      'color': Colors.orange,
      'description': 'Programming Q&A',
      'category': 'Development',
    },
    {
      'name': 'Wikipedia',
      'url': 'https://www.wikipedia.org',
      'icon': Icons.menu_book,
      'color': Colors.blueGrey,
      'description': 'Free encyclopedia',
      'category': 'Reference',
    },
    {
      'name': 'Medium',
      'url': 'https://medium.com',
      'icon': Icons.article,
      'color': Color(0xFF292929),
      'description': 'Read articles',
      'category': 'Reading',
    },
    {
      'name': 'Quora',
      'url': 'https://www.quora.com',
      'icon': Icons.question_answer,
      'color': Colors.red,
      'description': 'Q&A community',
      'category': 'Reference',
    },
    {
      'name': 'Amazon',
      'url': 'https://www.amazon.com',
      'icon': Icons.shopping_cart,
      'color': Colors.amber,
      'description': 'Online shopping',
      'category': 'Shopping',
    },
    {
      'name': 'BBC News',
      'url': 'https://www.bbc.com/news',
      'icon': Icons.newspaper,
      'color': Colors.red,
      'description': 'World news',
      'category': 'News',
    },
    {
      'name': 'CNN',
      'url': 'https://www.cnn.com',
      'icon': Icons.public,
      'color': Colors.redAccent,
      'description': 'Latest news',
      'category': 'News',
    },
  ];

  // Settings
  bool _showAds = true;
  String _defaultSearchEngine = 'google';
  bool _darkMode = true;
  bool _desktopMode = false;
  bool _javascriptEnabled = true;
  bool _enableAdBlock = false;
  int _adFrequency = 5;
  String _selectedCategory = 'All';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();

    if (widget.initialUrl != null && widget.initialUrl!.trim().isNotEmpty) {
      _showHomepage = false;
    }

    _urlFocusNode.addListener(_handleUrlFocusChange);
    _homeSearchFocusNode.addListener(_handleHomeFocusChange);

    _initializeWebView();
    _initializeAds();
  }

  void _handleUrlFocusChange() {
    if (!mounted) return;
    if (_urlFocusNode.hasFocus) {
      _urlController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _urlController.text.length,
      );
      setState(() {
        _showSearchSuggestions = true;
        _searchQuery = '';
      });
    }
  }

  void _handleHomeFocusChange() {
    if (!mounted) return;
    if (_homeSearchFocusNode.hasFocus) {
      setState(() {
        _showSearchSuggestions = true;
        _searchQuery = _homeSearchController.text;
      });
    }
  }

  Future<void> _initializeWebView() async {
    if (kIsWeb) return;

    final controller = WebViewController()
      ..setJavaScriptMode(
        _javascriptEnabled
            ? JavaScriptMode.unrestricted
            : JavaScriptMode.disabled,
      )
      // White canvas prevents invisible black text on pages without CSS backgrounds
      ..setBackgroundColor(Colors.white)
      ..setUserAgent(_desktopMode ? _desktopUserAgent : _mobileUserAgent)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (!mounted) return;
            setState(() {
              _progress = progress / 100.0;
              _isLoading = progress < 100;
            });
          },
          onPageStarted: (url) {
            if (!mounted) return;
            setState(() {
              _currentUrl = url;
              _isLoading = true;
              _webErrorMessage = null;
              _showHomepage = false;
              _showSearchSuggestions = false;
              if (!_urlFocusNode.hasFocus) {
                _urlController.text = url;
              }
            });

            _navigationCount++;
            _maybeShowInterstitialAd();
            _recordHistory(url, _currentTitle);
            _updateNavigationState();
          },
          onPageFinished: (url) async {
            if (!mounted) return;
            String title = '';
            try {
              title = (await _controller?.getTitle()) ?? '';
            } catch (_) {}

            if (_enableAdBlock && _javascriptEnabled) {
              _injectAdBlockCss();
            }

            if (!mounted) return;
            setState(() {
              _currentUrl = url;
              _isLoading = false;
              _progress = 1.0;
              _currentTitle = title.isNotEmpty ? title : url;
              if (!_urlFocusNode.hasFocus) {
                _urlController.text = url;
              }
            });

            _recordHistory(url, _currentTitle);
            _updateNavigationState();
          },
          onUrlChange: (change) {
            if (!mounted || change.url == null) return;
            setState(() {
              _currentUrl = change.url!;
              if (!_urlFocusNode.hasFocus) {
                _urlController.text = _currentUrl;
              }
            });
            _updateNavigationState();
          },
          onWebResourceError: (error) {
            if (!mounted) return;
            if (error.isForMainFrame ?? true) {
              setState(() {
                _isLoading = false;
                _webErrorMessage = error.description.isNotEmpty
                    ? error.description
                    : 'Unable to load this page.';
              });
            }
          },
          onNavigationRequest: (request) {
            final url = request.url;
            final lower = url.toLowerCase();

            // External schemes
            if (lower.startsWith('mailto:') ||
                lower.startsWith('tel:') ||
                lower.startsWith('sms:') ||
                lower.startsWith('geo:') ||
                lower.startsWith('whatsapp:') ||
                lower.startsWith('tg:') ||
                lower.startsWith('intent:')) {
              _launchExternalUrl(url);
              return NavigationDecision.prevent;
            }

            // Lightweight Ad Block
            if (_enableAdBlock && _isBlockedAdUrl(lower)) {
              return NavigationDecision.prevent;
            }

            // File downloads by extension
            final uri = Uri.tryParse(lower);
            final path = uri?.path ?? lower;
            if (_downloadExtensions.any(path.endsWith)) {
              _showDownloadDialog(url);
              return NavigationDecision.prevent;
            }

            return NavigationDecision.navigate;
          },
        ),
      );

    _controller = controller;
    if (mounted) setState(() {});

    if (widget.initialUrl != null && widget.initialUrl!.trim().isNotEmpty) {
      await _loadUrl(widget.initialUrl!);
    }
  }

  bool _isBlockedAdUrl(String lowerUrl) {
    for (final host in _blockedAdHosts) {
      if (lowerUrl.contains(host)) return true;
    }
    return false;
  }

  Future<void> _injectAdBlockCss() async {
    try {
      await _controller?.runJavaScript('''
        (function() {
          var style = document.createElement('style');
          style.innerHTML = 'ins.adsbygoogle, [id*="google_ads"], [class*="ad-banner"], [class*="ad-container"] { display: none !important; }';
          document.head && document.head.appendChild(style);
        })();
      ''');
    } catch (_) {}
  }

  Future<void> _updateNavigationState() async {
    if (_controller == null || !mounted) return;
    try {
      final back = await _controller!.canGoBack();
      final forward = await _controller!.canGoForward();
      if (!mounted) return;
      setState(() {
        _canGoBack = back;
        _canGoForward = forward;
      });
    } catch (_) {}
  }

  void _recordHistory(String url, String title) {
    if (url.isEmpty || url == 'about:blank') return;
    final cleanTitle = title.isNotEmpty ? title : url;
    final existingIdx = _history.indexWhere((e) => e['url'] == url);
    if (existingIdx != -1) {
      _history.removeAt(existingIdx);
    }
    _history.add({'url': url, 'title': cleanTitle});
    if (_history.length > 50) {
      _history.removeAt(0);
    }
  }

  void _initializeAds() {
    if (kIsWeb || !_showAds) return;
    _loadBannerAd();
    _loadInterstitialAd();
  }

  void _loadBannerAd() {
    if (kIsWeb || !_showAds) return;
    _bannerAd?.dispose();
    _bannerAd = BannerAd(
      adUnitId: _bannerAdUnitId,
      request: const AdRequest(),
      size: AdSize.banner,
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (!mounted || !_showAds) {
            ad.dispose();
            return;
          }
          setState(() => _isBannerAdLoaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          if (mounted) {
            setState(() {
              _bannerAd = null;
              _isBannerAdLoaded = false;
            });
          }
        },
      ),
    );
    _bannerAd?.load();
  }

  void _loadInterstitialAd() {
    if (kIsWeb || !_showAds) return;
    InterstitialAd.load(
      adUnitId: _interstitialAdUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          if (!mounted || !_showAds) {
            ad.dispose();
            return;
          }
          ad.fullScreenContentCallback = FullScreenContentCallback(
            onAdDismissedFullScreenContent: (shownAd) {
              shownAd.dispose();
              _interstitialAd = null;
              _isInterstitialAdLoaded = false;
              _loadInterstitialAd();
            },
            onAdFailedToShowFullScreenContent: (shownAd, error) {
              shownAd.dispose();
              _interstitialAd = null;
              _isInterstitialAdLoaded = false;
              _loadInterstitialAd();
            },
          );
          _interstitialAd = ad;
          _isInterstitialAdLoaded = true;
        },
        onAdFailedToLoad: (error) {
          _interstitialAd = null;
          _isInterstitialAdLoaded = false;
        },
      ),
    );
  }

  void _maybeShowInterstitialAd() {
    if (kIsWeb ||
        !_showAds ||
        !_isInterstitialAdLoaded ||
        _interstitialAd == null ||
        _navigationCount <= 0 ||
        _navigationCount % _adFrequency != 0) {
      return;
    }

    // Respect minimum 45s cooldown between interstitials for better UX & policy compliance
    final now = DateTime.now();
    if (_lastInterstitialShown != null &&
        now.difference(_lastInterstitialShown!).inSeconds < 45) {
      return;
    }

    _lastInterstitialShown = now;
    _isInterstitialAdLoaded = false;
    _interstitialAd?.show();
  }

  void _disposeAds() {
    _bannerAd?.dispose();
    _bannerAd = null;
    _isBannerAdLoaded = false;

    _interstitialAd?.dispose();
    _interstitialAd = null;
    _isInterstitialAdLoaded = false;
  }

  String _resolveUrl(String input) {
    final trimmed = input.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final looksLikeDomain =
        !trimmed.contains(' ') &&
        trimmed.contains('.') &&
        !trimmed.startsWith('.') &&
        !trimmed.endsWith('.');
    if (looksLikeDomain) {
      return 'https://$trimmed';
    }
    final engine = _searchEngines[_defaultSearchEngine]!;
    return '${engine['url']}${Uri.encodeComponent(trimmed)}';
  }

  Future<void> _loadUrl(String input) async {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return;

    FocusManager.instance.primaryFocus?.unfocus();

    final finalUrl = _resolveUrl(trimmed);
    final uri = Uri.tryParse(finalUrl);
    if (uri == null) {
      _showSnack('Invalid URL or search query', isError: true);
      return;
    }

    if (_controller == null) {
      _showSnack('WebView is unavailable on this platform', isError: true);
      return;
    }

    try {
      setState(() {
        _showSearchSuggestions = false;
        _showHomepage = false;
        _webErrorMessage = null;
        _isLoading = true;
        _progress = 0.1;
        _currentUrl = finalUrl;
        _urlController.text = finalUrl;
      });
      await _controller!.loadRequest(uri);
      HapticFeedback.lightImpact();
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _showSnack('Error loading page: $e', isError: true);
      }
    }
  }

  void _goHome() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _showHomepage = true;
      _showSearchSuggestions = false;
      _webErrorMessage = null;
      _isLoading = false;
      _homeSearchController.clear();
      _searchQuery = '';
    });
    HapticFeedback.lightImpact();
  }

  Future<void> _stopLoading() async {
    try {
      await _controller?.runJavaScript('window.stop();');
    } catch (_) {}
    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _launchExternalUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        _showSnack('No app found to open this link', isError: true);
      }
    } catch (e) {
      if (mounted) {
        _showSnack('Could not open link: $e', isError: true);
      }
    }
  }

  bool get _isCurrentPageBookmarked {
    if (_currentUrl.isEmpty) return false;
    return _bookmarks.any((b) => b['url'] == _currentUrl);
  }

  void _toggleBookmark() {
    if (_showHomepage || _currentUrl.isEmpty) {
      _showSnack('Open a webpage to bookmark it');
      return;
    }
    setState(() {
      if (_isCurrentPageBookmarked) {
        _bookmarks.removeWhere((b) => b['url'] == _currentUrl);
        _showSnack('Bookmark removed');
      } else {
        _bookmarks.add({
          'title': _currentTitle.isNotEmpty ? _currentTitle : _currentUrl,
          'url': _currentUrl,
        });
        _showSnack('Bookmark saved', isSuccess: true);
      }
    });
    HapticFeedback.lightImpact();
  }

  void _showSnack(
    String message, {
    bool isError = false,
    bool isSuccess = false,
  }) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError
            ? Colors.red.shade700
            : (isSuccess ? Colors.green.shade700 : null),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showDownloadDialog(String url) {
    final fileName = Uri.tryParse(url)?.pathSegments.lastOrNull ?? 'file';
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _darkMode ? Colors.grey[900] : Colors.white,
        title: Text(
          'Download File',
          style: TextStyle(color: _darkMode ? Colors.white : Colors.black),
        ),
        content: Text(
          'Open external downloader for "$fileName"?',
          style: TextStyle(
            color: _darkMode ? Colors.grey[300] : Colors.grey[800],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Cancel',
              style: TextStyle(
                color: _darkMode ? Colors.grey[300] : Colors.grey[700],
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _launchExternalUrl(url);
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.blue),
            child: const Text(
              'Download',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  List<String> get _categories {
    final cats =
        _quickApps.map((app) => app['category'] as String).toSet().toList();
    cats.sort();
    return cats;
  }

  List<Map<String, dynamic>> get _filteredApps {
    if (_selectedCategory == 'All') return _quickApps;
    return _quickApps
        .where((app) => app['category'] == _selectedCategory)
        .toList();
  }

  int _getGridColumns(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    if (width < 380) return 3;
    if (width < 600) return 4;
    if (width < 900) return 5;
    if (width < 1200) return 6;
    return 8;
  }

  Color get _bgColor =>
      _darkMode ? const Color(0xFF0F1117) : const Color(0xFFF5F7FB);
  Color get _surfaceColor =>
      _darkMode ? const Color(0xFF1A1D26) : Colors.white;
  Color get _textColor => _darkMode ? Colors.white : const Color(0xFF111827);
  Color get _subTextColor =>
      _darkMode ? Colors.grey.shade400 : Colors.grey.shade600;

  @override
  Widget build(BuildContext context) {
    super.build(context);

    return PopScope(
      canPop: _showHomepage && !_showSearchSuggestions,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;

        if (_showSearchSuggestions) {
          FocusManager.instance.primaryFocus?.unfocus();
          setState(() => _showSearchSuggestions = false);
          return;
        }

        if (!_showHomepage) {
          if (_controller != null && await _controller!.canGoBack()) {
            await _controller!.goBack();
          } else {
            _goHome();
          }
        }
      },
      child: Scaffold(
        backgroundColor: _bgColor,
        body: SafeArea(
          child: Column(
            children: [
              if (!_showHomepage) _buildUrlBar(),

              if (!_showHomepage && _isLoading)
                LinearProgressIndicator(
                  value: _progress > 0 ? _progress : null,
                  backgroundColor:
                      _darkMode ? Colors.grey[900] : Colors.grey[200],
                  color: Colors.blue,
                  minHeight: 2.5,
                ),

              Expanded(
                child: Stack(
                  children: [
                    if (_showHomepage)
                      _buildHomepage()
                    else if (_controller != null)
                      WebViewWidget(controller: _controller!)
                    else
                      const Center(child: CircularProgressIndicator()),

                    if (!_showHomepage && _webErrorMessage != null)
                      _buildWebErrorOverlay(),

                    if (_showSearchSuggestions) _buildSuggestionsOverlay(),
                  ],
                ),
              ),

              _buildBannerAd(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHomepage() {
    return GestureDetector(
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          SliverToBoxAdapter(child: _buildHeader()),
          SliverToBoxAdapter(child: _buildHomeSearchBar()),
          SliverToBoxAdapter(child: _buildCategoryFilter()),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: _getGridColumns(context),
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 0.86,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) => _buildAppCard(_filteredApps[index]),
                childCount: _filteredApps.length,
              ),
            ),
          ),
          if (_history.isNotEmpty)
            SliverToBoxAdapter(child: _buildRecentHistory()),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 26),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: _darkMode
              ? [const Color(0xFF1F1646), const Color(0xFF0E2A5C)]
              : [const Color(0xFFE8E2FF), const Color(0xFFD6E6FF)],
        ),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.shield_outlined,
                    size: 16,
                    color: _darkMode ? Colors.white70 : Colors.deepPurple[700],
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _enableAdBlock ? 'AdBlock On' : 'Standard Mode',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color:
                          _darkMode ? Colors.white70 : Colors.deepPurple[700],
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  IconButton(
                    tooltip: 'Bookmarks',
                    icon: Icon(
                      Icons.bookmarks_outlined,
                      color: _darkMode ? Colors.white : Colors.deepPurple[800],
                    ),
                    onPressed: _showBookmarks,
                  ),
                  IconButton(
                    tooltip: 'Toggle Theme',
                    icon: Icon(
                      _darkMode ? Icons.light_mode : Icons.dark_mode,
                      color: _darkMode ? Colors.white : Colors.deepPurple[800],
                    ),
                    onPressed: () => setState(() => _darkMode = !_darkMode),
                  ),
                  IconButton(
                    tooltip: 'Menu',
                    icon: Icon(
                      Icons.menu_rounded,
                      color: _darkMode ? Colors.white : Colors.deepPurple[800],
                    ),
                    onPressed: _showMainMenu,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: _darkMode ? 0.14 : 0.75),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.public,
              size: 42,
              color: _darkMode ? Colors.white : Colors.deepPurple[800],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'ArinaCave Browser',
            style: TextStyle(
              color: _darkMode ? Colors.white : Colors.deepPurple[900],
              fontSize: 24,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Fast • Secure • Private',
            style: TextStyle(
              color: _darkMode ? Colors.white70 : Colors.deepPurple[700],
              fontSize: 12,
              letterSpacing: 1.8,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHomeSearchBar() {
    final engine = _searchEngines[_defaultSearchEngine]!;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      color: _bgColor,
      child: Container(
        decoration: BoxDecoration(
          color: _surfaceColor,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: _darkMode
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.06),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: _darkMode ? 0.3 : 0.06),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: TextField(
          controller: _homeSearchController,
          focusNode: _homeSearchFocusNode,
          style: TextStyle(color: _textColor, fontSize: 15),
          textInputAction: TextInputAction.search,
          onChanged: (val) => setState(() => _searchQuery = val),
          onSubmitted: _loadUrl,
          decoration: InputDecoration(
            border: InputBorder.none,
            hintText: 'Search ${engine['name']} or enter URL',
            hintStyle: TextStyle(color: _subTextColor, fontSize: 15),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 15,
            ),
            prefixIcon: PopupMenuButton<String>(
              tooltip: 'Switch search engine',
              icon: Icon(
                engine['icon'] as IconData,
                color: engine['color'] as Color,
              ),
              color: _surfaceColor,
              onSelected: (value) =>
                  setState(() => _defaultSearchEngine = value),
              itemBuilder: (context) => _searchEngines.entries.map((entry) {
                return PopupMenuItem(
                  value: entry.key,
                  child: Row(
                    children: [
                      Icon(
                        entry.value['icon'] as IconData,
                        color: entry.value['color'] as Color,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        entry.value['name'] as String,
                        style: TextStyle(color: _textColor),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
            suffixIcon: IconButton(
              icon: const Icon(Icons.arrow_forward_rounded, color: Colors.blue),
              onPressed: () => _loadUrl(_homeSearchController.text),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryFilter() {
    final categories = ['All', ..._categories];
    return SizedBox(
      height: 50,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        itemCount: categories.length,
        itemBuilder: (context, index) {
          final category = categories[index];
          final isSelected = _selectedCategory == category;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(
                category,
                style: TextStyle(
                  color: isSelected ? Colors.white : _subTextColor,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  fontSize: 13,
                ),
              ),
              selected: isSelected,
              showCheckmark: false,
              onSelected: (_) {
                setState(() => _selectedCategory = category);
                HapticFeedback.selectionClick();
              },
              backgroundColor: _surfaceColor,
              selectedColor: Colors.blue,
              side: BorderSide(
                color: isSelected
                    ? Colors.blue
                    : (_darkMode
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.08)),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildAppCard(Map<String, dynamic> app) {
    final color = app['color'] as Color;
    return Material(
      color: _surfaceColor,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _loadUrl(app['url'] as String),
        onLongPress: () =>
            _showSnack('${app['name']}: ${app['description']}'),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _darkMode
                  ? Colors.white.withValues(alpha: 0.06)
                  : Colors.black.withValues(alpha: 0.05),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: _darkMode ? 0.25 : 0.04),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [color.withValues(alpha: 0.78), color],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  app['icon'] as IconData,
                  color: Colors.white,
                  size: 26,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                app['name'] as String,
                style: TextStyle(
                  color: _textColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                app['category'] as String,
                style: TextStyle(
                  color: _subTextColor,
                  fontSize: 10,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRecentHistory() {
    final recent = _history.reversed.take(10).toList();
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Recent History',
                style: TextStyle(
                  color: _textColor,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              TextButton.icon(
                onPressed: () {
                  setState(() => _history.clear());
                  _showSnack('History cleared', isSuccess: true);
                },
                icon: Icon(Icons.clear_all, size: 18, color: _subTextColor),
                label: Text('Clear', style: TextStyle(color: _subTextColor)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 76,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: recent.length,
              itemBuilder: (context, index) {
                final item = recent[index];
                final title = item['title'] ?? item['url'] ?? '';
                final url = item['url'] ?? '';
                return GestureDetector(
                  onTap: () => _loadUrl(url),
                  child: Container(
                    width: 175,
                    margin: const EdgeInsets.only(right: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _surfaceColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _darkMode
                            ? Colors.white.withValues(alpha: 0.06)
                            : Colors.black.withValues(alpha: 0.06),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.history, color: Colors.blue, size: 14),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                title,
                                style: TextStyle(
                                  color: _textColor,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          url,
                          style: TextStyle(color: _subTextColor, fontSize: 10),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUrlBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: _surfaceColor,
        border: Border(
          bottom: BorderSide(
            color: _darkMode
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.08),
          ),
        ),
      ),
      child: Row(
        children: [
          _toolbarIconBtn(
            icon: Icons.arrow_back_ios_new_rounded,
            enabled: _canGoBack,
            tooltip: 'Back',
            onPressed: () async {
              await _controller?.goBack();
              HapticFeedback.lightImpact();
            },
          ),
          const SizedBox(width: 4),
          _toolbarIconBtn(
            icon: Icons.arrow_forward_ios_rounded,
            enabled: _canGoForward,
            tooltip: 'Forward',
            onPressed: () async {
              await _controller?.goForward();
              HapticFeedback.lightImpact();
            },
          ),
          const SizedBox(width: 4),
          _toolbarIconBtn(
            icon: Icons.home_rounded,
            enabled: true,
            tooltip: 'Home',
            onPressed: _goHome,
          ),
          Expanded(
            child: Container(
              height: 40,
              margin: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: _bgColor,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: _urlFocusNode.hasFocus
                      ? Colors.blue
                      : (_darkMode
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.black.withValues(alpha: 0.08)),
                ),
              ),
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 10, right: 4),
                    child: Icon(
                      _currentUrl.startsWith('https://')
                          ? Icons.lock_rounded
                          : Icons.public_rounded,
                      size: 15,
                      color: _currentUrl.startsWith('https://')
                          ? Colors.green
                          : _subTextColor,
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _urlController,
                      focusNode: _urlFocusNode,
                      style: TextStyle(color: _textColor, fontSize: 13.5),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        hintText: 'Search or enter URL',
                        hintStyle: TextStyle(
                          color: _subTextColor,
                          fontSize: 13.5,
                        ),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 8,
                        ),
                      ),
                      maxLines: 1,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.go,
                      onChanged: (val) => setState(() => _searchQuery = val),
                      onSubmitted: _loadUrl,
                    ),
                  ),
                  if (_urlFocusNode.hasFocus && _urlController.text.isNotEmpty)
                    IconButton(
                      icon: Icon(Icons.close, size: 16, color: _subTextColor),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 28,
                        minHeight: 28,
                      ),
                      onPressed: () {
                        _urlController.clear();
                        setState(() => _searchQuery = '');
                      },
                    )
                  else
                    IconButton(
                      icon: Icon(
                        _isCurrentPageBookmarked
                            ? Icons.bookmark_rounded
                            : Icons.bookmark_border_rounded,
                        size: 18,
                        color: _isCurrentPageBookmarked
                            ? Colors.orange
                            : _subTextColor,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      onPressed: _toggleBookmark,
                    ),
                ],
              ),
            ),
          ),
          _toolbarIconBtn(
            icon: _isLoading ? Icons.close_rounded : Icons.refresh_rounded,
            enabled: true,
            tooltip: _isLoading ? 'Stop' : 'Refresh',
            onPressed: () {
              if (_isLoading) {
                _stopLoading();
              } else {
                _controller?.reload();
              }
            },
          ),
          const SizedBox(width: 4),
          _toolbarIconBtn(
            icon: Icons.more_vert_rounded,
            enabled: true,
            tooltip: 'Menu',
            onPressed: _showMainMenu,
          ),
        ],
      ),
    );
  }

  Widget _toolbarIconBtn({
    required IconData icon,
    required bool enabled,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      width: 34,
      height: 34,
      child: IconButton(
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        icon: Icon(
          icon,
          size: 18,
          color: enabled
              ? _textColor
              : _subTextColor.withValues(alpha: 0.35),
        ),
        onPressed: enabled ? onPressed : null,
      ),
    );
  }

  Widget _buildWebErrorOverlay() {
    return Container(
      color: _bgColor,
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.wifi_off_rounded,
              size: 64,
              color: Colors.blue.withValues(alpha: 0.8),
            ),
            const SizedBox(height: 16),
            Text(
              'Page could not be loaded',
              style: TextStyle(
                color: _textColor,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _webErrorMessage ?? 'Check your internet connection or URL.',
              style: TextStyle(color: _subTextColor, fontSize: 13),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton.icon(
                  onPressed: _goHome,
                  icon: const Icon(Icons.home_rounded),
                  label: const Text('Home'),
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  onPressed: () {
                    setState(() => _webErrorMessage = null);
                    _controller?.reload();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Try Again'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSuggestionsOverlay() {
    final query = _searchQuery.trim().toLowerCase();
    final matchingApps = _quickApps.where((app) {
      if (query.isEmpty) return true;
      return (app['name'] as String).toLowerCase().contains(query) ||
          (app['url'] as String).toLowerCase().contains(query);
    }).take(5).toList();

    final matchingHistory = _history.reversed.where((item) {
      if (query.isEmpty) return false;
      final url = (item['url'] ?? '').toLowerCase();
      final title = (item['title'] ?? '').toLowerCase();
      return url.contains(query) || title.contains(query);
    }).take(4).toList();

    return Positioned.fill(
      child: GestureDetector(
        onTap: () {
          FocusManager.instance.primaryFocus?.unfocus();
          setState(() => _showSearchSuggestions = false);
        },
        child: Container(
          color: Colors.black.withValues(alpha: 0.45),
          alignment: Alignment.topCenter,
          child: GestureDetector(
            onTap: () {},
            child: Container(
              margin: const EdgeInsets.all(12),
              constraints: const BoxConstraints(maxHeight: 380),
              decoration: BoxDecoration(
                color: _surfaceColor,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.28),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: _darkMode
                              ? Colors.white.withValues(alpha: 0.08)
                              : Colors.black.withValues(alpha: 0.08),
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.search, size: 18, color: _subTextColor),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            query.isNotEmpty
                                ? 'Search "${_searchQuery.trim()}" with ${_searchEngines[_defaultSearchEngine]!['name']}'
                                : 'Quick Suggestions (${_searchEngines[_defaultSearchEngine]!['name']})',
                            style: TextStyle(
                              color: _textColor,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.close, size: 18, color: _subTextColor),
                          onPressed: () {
                            FocusManager.instance.primaryFocus?.unfocus();
                            setState(() => _showSearchSuggestions = false);
                          },
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      children: [
                        if (query.isNotEmpty)
                          ListTile(
                            leading: const CircleAvatar(
                              radius: 16,
                              backgroundColor: Colors.blue,
                              child: Icon(
                                Icons.search,
                                color: Colors.white,
                                size: 16,
                              ),
                            ),
                            title: Text(
                              _searchQuery.trim(),
                              style: TextStyle(
                                color: _textColor,
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                            subtitle: Text(
                              'Search or open URL',
                              style: TextStyle(
                                color: _subTextColor,
                                fontSize: 11,
                              ),
                            ),
                            onTap: () => _loadUrl(_searchQuery),
                          ),
                        ...matchingHistory.map(
                          (item) => ListTile(
                            leading: Icon(Icons.history, color: _subTextColor),
                            title: Text(
                              item['title'] ?? item['url'] ?? '',
                              style: TextStyle(color: _textColor, fontSize: 14),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              item['url'] ?? '',
                              style: TextStyle(
                                color: _subTextColor,
                                fontSize: 11,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => _loadUrl(item['url'] ?? ''),
                          ),
                        ),
                        ...matchingApps.map(
                          (app) => ListTile(
                            leading: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: app['color'] as Color,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(
                                app['icon'] as IconData,
                                color: Colors.white,
                                size: 18,
                              ),
                            ),
                            title: Text(
                              app['name'] as String,
                              style: TextStyle(
                                color: _textColor,
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            subtitle: Text(
                              app['description'] as String,
                              style: TextStyle(
                                color: _subTextColor,
                                fontSize: 11,
                              ),
                            ),
                            trailing: Icon(
                              Icons.north_west_rounded,
                              size: 16,
                              color: _subTextColor,
                            ),
                            onTap: () => _loadUrl(app['url'] as String),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBannerAd() {
    if (kIsWeb || !_showAds || !_isBannerAdLoaded || _bannerAd == null) {
      return const SizedBox.shrink();
    }

    return Container(
      width: _bannerAd!.size.width.toDouble(),
      height: _bannerAd!.size.height.toDouble(),
      alignment: Alignment.center,
      color: _bgColor,
      child: AdWidget(ad: _bannerAd!),
    );
  }

  void _showMainMenu() {
    showModalBottomSheet(
      context: context,
      backgroundColor: _surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      isScrollControlled: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            return SafeArea(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        color: _darkMode ? Colors.grey[700] : Colors.grey[300],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                      child: Row(
                        children: [
                          const Icon(Icons.public, color: Colors.blue, size: 28),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'ArinaCave Browser',
                                  style: TextStyle(
                                    color: _textColor,
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  !_showHomepage && _currentTitle.isNotEmpty
                                      ? _currentTitle
                                      : 'Home Page',
                                  style: TextStyle(
                                    color: _subTextColor,
                                    fontSize: 12,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: GridView.count(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: 4,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                        children: [
                          _buildMenuButton(
                            icon: Icons.bookmarks_rounded,
                            label: 'Bookmarks',
                            color: Colors.orange,
                            onTap: () {
                              Navigator.pop(sheetCtx);
                              _showBookmarks();
                            },
                          ),
                          _buildMenuButton(
                            icon: Icons.history_rounded,
                            label: 'History',
                            color: Colors.blue,
                            onTap: () {
                              Navigator.pop(sheetCtx);
                              _showHistory();
                            },
                          ),
                          _buildMenuButton(
                            icon: Icons.copy_rounded,
                            label: 'Copy URL',
                            color: Colors.purple,
                            onTap: () {
                              Navigator.pop(sheetCtx);
                              _sharePage();
                            },
                          ),
                          _buildMenuButton(
                            icon: Icons.translate_rounded,
                            label: 'Translate',
                            color: Colors.indigo,
                            onTap: () {
                              Navigator.pop(sheetCtx);
                              _translatePage();
                            },
                          ),
                          _buildMenuButton(
                            icon: Icons.home_rounded,
                            label: 'Home',
                            color: Colors.teal,
                            onTap: () {
                              Navigator.pop(sheetCtx);
                              _goHome();
                            },
                          ),
                          _buildMenuButton(
                            icon: _darkMode
                                ? Icons.light_mode_rounded
                                : Icons.dark_mode_rounded,
                            label: _darkMode ? 'Light UI' : 'Dark UI',
                            color: Colors.deepPurple,
                            onTap: () {
                              setState(() => _darkMode = !_darkMode);
                              setSheetState(() {});
                            },
                          ),
                          _buildMenuButton(
                            icon: Icons.settings_rounded,
                            label: 'Settings',
                            color: Colors.blueGrey,
                            onTap: () {
                              Navigator.pop(sheetCtx);
                              _showSettings();
                            },
                          ),
                          _buildMenuButton(
                            icon: Icons.info_outline_rounded,
                            label: 'About',
                            color: Colors.green,
                            onTap: () {
                              Navigator.pop(sheetCtx);
                              _showAboutDialog();
                            },
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              'Desktop Mode',
                              style: TextStyle(color: _textColor, fontSize: 14),
                            ),
                            subtitle: Text(
                              'Request desktop version of websites',
                              style: TextStyle(
                                color: _subTextColor,
                                fontSize: 12,
                              ),
                            ),
                            value: _desktopMode,
                            activeTrackColor: Colors.blue,
                            onChanged: (value) async {
                              setState(() => _desktopMode = value);
                              setSheetState(() {});
                              await _controller?.setUserAgent(
                                value ? _desktopUserAgent : _mobileUserAgent,
                              );
                              if (!_showHomepage) {
                                await _controller?.reload();
                              }
                            },
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              'Ad Block',
                              style: TextStyle(color: _textColor, fontSize: 14),
                            ),
                            subtitle: Text(
                              'Block intrusive web ads & trackers',
                              style: TextStyle(
                                color: _subTextColor,
                                fontSize: 12,
                              ),
                            ),
                            value: _enableAdBlock,
                            activeTrackColor: Colors.blue,
                            onChanged: (value) {
                              setState(() => _enableAdBlock = value);
                              setSheetState(() {});
                              if (!_showHomepage) {
                                _controller?.reload();
                              }
                            },
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              'Show App Ads',
                              style: TextStyle(color: _textColor, fontSize: 14),
                            ),
                            subtitle: Text(
                              'Support ArinaCave Browser',
                              style: TextStyle(
                                color: _subTextColor,
                                fontSize: 12,
                              ),
                            ),
                            value: _showAds,
                            activeTrackColor: Colors.blue,
                            onChanged: (value) {
                              setState(() {
                                _showAds = value;
                                if (value) {
                                  _initializeAds();
                                } else {
                                  _disposeAds();
                                }
                              });
                              setSheetState(() {});
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildMenuButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(color: _textColor, fontSize: 11),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  void _showBookmarks() {
    showModalBottomSheet(
      context: context,
      backgroundColor: _surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Bookmarks',
                        style: TextStyle(
                          color: _textColor,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (!_showHomepage && _currentUrl.isNotEmpty)
                        TextButton.icon(
                          onPressed: () {
                            _toggleBookmark();
                            setSheetState(() {});
                          },
                          icon: Icon(
                            _isCurrentPageBookmarked
                                ? Icons.bookmark_remove
                                : Icons.bookmark_add,
                          ),
                          label: Text(
                            _isCurrentPageBookmarked
                                ? 'Remove Current'
                                : 'Add Current',
                          ),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                if (_bookmarks.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      'No bookmarks yet. Tap the bookmark icon on any page to save it.',
                      style: TextStyle(color: _subTextColor, fontSize: 13),
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: _bookmarks.length,
                      itemBuilder: (context, index) {
                        final item = _bookmarks[index];
                        return ListTile(
                          leading: const Icon(
                            Icons.bookmark_rounded,
                            color: Colors.orange,
                          ),
                          title: Text(
                            item['title'] ?? '',
                            style: TextStyle(color: _textColor, fontSize: 14),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            item['url'] ?? '',
                            style: TextStyle(color: _subTextColor, fontSize: 11),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: IconButton(
                            icon: Icon(
                              Icons.delete_outline,
                              color: _subTextColor,
                              size: 20,
                            ),
                            onPressed: () {
                              setState(() => _bookmarks.removeAt(index));
                              setSheetState(() {});
                            },
                          ),
                          onTap: () {
                            Navigator.pop(ctx);
                            _loadUrl(item['url'] ?? '');
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showHistory() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _surfaceColor,
        title: Text('Browser History', style: TextStyle(color: _textColor)),
        content: SizedBox(
          width: double.maxFinite,
          height: 320,
          child: _history.isEmpty
              ? Center(
                  child: Text(
                    'No history yet',
                    style: TextStyle(color: _subTextColor),
                  ),
                )
              : ListView.builder(
                  itemCount: _history.length,
                  itemBuilder: (context, index) {
                    final item = _history.reversed.toList()[index];
                    final url = item['url'] ?? '';
                    final title = item['title'] ?? url;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.history, size: 20, color: _subTextColor),
                      title: Text(
                        title,
                        style: TextStyle(color: _textColor, fontSize: 13),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        url,
                        style: TextStyle(color: _subTextColor, fontSize: 11),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        _loadUrl(url);
                      },
                    );
                  },
                ),
        ),
        actions: [
          if (_history.isNotEmpty)
            TextButton(
              onPressed: () {
                setState(() => _history.clear());
                Navigator.pop(ctx);
                _showSnack('History cleared', isSuccess: true);
              },
              child: const Text(
                'Clear All',
                style: TextStyle(color: Colors.red),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Close', style: TextStyle(color: _textColor)),
          ),
        ],
      ),
    );
  }

  void _sharePage() {
    if (!_showHomepage && _currentUrl.isNotEmpty) {
      Clipboard.setData(ClipboardData(text: _currentUrl));
      _showSnack('URL copied to clipboard', isSuccess: true);
    } else {
      _showSnack('Open a webpage first to copy its URL');
    }
  }

  void _translatePage() {
    if (!_showHomepage && _currentUrl.isNotEmpty) {
      final translateUrl =
          'https://translate.google.com/translate?hl=en&sl=auto&tl=en&u=${Uri.encodeComponent(_currentUrl)}';
      _loadUrl(translateUrl);
    } else {
      _showSnack('Open a webpage first to translate it');
    }
  }

  void _showSettings() {
    showModalBottomSheet(
      context: context,
      backgroundColor: _surfaceColor,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Browser Settings',
                        style: TextStyle(
                          color: _textColor,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Default Search Engine',
                        style: TextStyle(
                          color: _textColor,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      DropdownButton<String>(
                        value: _defaultSearchEngine,
                        isExpanded: true,
                        dropdownColor: _surfaceColor,
                        items: _searchEngines.entries.map((entry) {
                          return DropdownMenuItem(
                            value: entry.key,
                            child: Row(
                              children: [
                                Icon(
                                  entry.value['icon'] as IconData,
                                  color: entry.value['color'] as Color,
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  entry.value['name'] as String,
                                  style: TextStyle(color: _textColor),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                        onChanged: (value) {
                          if (value == null) return;
                          setState(() => _defaultSearchEngine = value);
                          setSheetState(() {});
                        },
                      ),
                      const SizedBox(height: 12),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'Enable JavaScript',
                          style: TextStyle(color: _textColor),
                        ),
                        value: _javascriptEnabled,
                        activeTrackColor: Colors.blue,
                        onChanged: (value) async {
                          setState(() => _javascriptEnabled = value);
                          setSheetState(() {});
                          await _controller?.setJavaScriptMode(
                            value
                                ? JavaScriptMode.unrestricted
                                : JavaScriptMode.disabled,
                          );
                        },
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'Enable Ad Block',
                          style: TextStyle(color: _textColor),
                        ),
                        value: _enableAdBlock,
                        activeTrackColor: Colors.blue,
                        onChanged: (value) {
                          setState(() => _enableAdBlock = value);
                          setSheetState(() {});
                        },
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Interstitial Ad Frequency (every $_adFrequency pages)',
                        style: TextStyle(
                          color: _textColor,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Slider(
                        value: _adFrequency.toDouble(),
                        min: 3,
                        max: 10,
                        divisions: 7,
                        label: '$_adFrequency',
                        activeColor: Colors.blue,
                        onChanged: (value) {
                          setState(() => _adFrequency = value.toInt());
                          setSheetState(() {});
                        },
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.delete_sweep_rounded,
                          color: Colors.redAccent,
                        ),
                        title: Text(
                          'Clear Browser Data',
                          style: TextStyle(color: _textColor),
                        ),
                        onTap: () {
                          showDialog(
                            context: context,
                            builder: (dlgCtx) => AlertDialog(
                              backgroundColor: _surfaceColor,
                              title: Text(
                                'Clear Browser Data',
                                style: TextStyle(color: _textColor),
                              ),
                              content: Text(
                                'This clears browsing history and WebView cache. Continue?',
                                style: TextStyle(color: _subTextColor),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(dlgCtx),
                                  child: Text(
                                    'Cancel',
                                    style: TextStyle(color: _textColor),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () async {
                                    setState(() => _history.clear());
                                    await _controller?.clearCache();
                                    if (!dlgCtx.mounted || !ctx.mounted) return;
                                    Navigator.pop(dlgCtx);
                                    Navigator.pop(ctx);
                                    _showSnack(
                                      'Browser data cleared',
                                      isSuccess: true,
                                    );
                                  },
                                  child: const Text(
                                    'Clear',
                                    style: TextStyle(color: Colors.red),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _showSnack('Settings saved', isSuccess: true);
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.blue,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('Done'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showAboutDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _surfaceColor,
        title: Row(
          children: [
            const Icon(Icons.public, color: Colors.blue, size: 28),
            const SizedBox(width: 10),
            Text(
              'ArinaCave Browser',
              style: TextStyle(
                color: _textColor,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        content: Text(
          'Version 2.0.0\n\nA fast, secure, and lightweight mobile browser with Desktop Mode, Ad Block, Bookmarks, and Dark UI.',
          style: TextStyle(color: _subTextColor, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Close', style: TextStyle(color: _textColor)),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _urlFocusNode.removeListener(_handleUrlFocusChange);
    _homeSearchFocusNode.removeListener(_handleHomeFocusChange);
    _urlController.dispose();
    _urlFocusNode.dispose();
    _homeSearchController.dispose();
    _homeSearchFocusNode.dispose();
    _disposeAds();
    super.dispose();
  }
}