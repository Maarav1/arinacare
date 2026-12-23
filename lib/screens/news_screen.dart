import 'dart:async';

import 'package:arina_cave/services/ad_service.dart';
import 'package:arina_cave/widgets/ad_banner.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';
import 'package:rss_dart/dart_rss.dart';
import 'package:shimmer/shimmer.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

class ArinaNewsScreen extends StatefulWidget {
  const ArinaNewsScreen({super.key});

  @override
  State<ArinaNewsScreen> createState() => _ArinaNewsScreenState();
}

class _ArinaNewsScreenState extends State<ArinaNewsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final RefreshController _refreshController = RefreshController();
  List<NewsArticle> _breakingNews = [];
  bool _isLoadingBreakingNews = true;
  bool _hasBreakingError = false;
  int _articleViewCount = 0;
  late NewsSource _selectedDailySource;

  final List<NewsSource> _newsSources = [
    NewsSource(
      name: 'BBC News',
      url: 'https://www.bbc.com/news',
      rssUrl: 'https://feeds.bbci.co.uk/news/rss.xml',
      icon: Icons.public,
      color: Colors.blue,
    ),
    NewsSource(
      name: 'Al Jazeera',
      url: 'https://www.aljazeera.com/news/',
      rssUrl: 'https://www.aljazeera.com/xml/rss/all.xml',
      icon: Icons.language,
      color: Colors.green,
    ),
    NewsSource(
      name: 'France 24',
      url: 'https://www.france24.com/en/live',
      rssUrl: 'https://www.france24.com/en/rss',
      icon: Icons.public,
      color: Colors.blueAccent,
    ),
    NewsSource(
      name: 'NHK World',
      url: 'https://www3.nhk.or.jp/nhkworld/en/live/',
      rssUrl: 'https://www3.nhk.or.jp/nhkworld/en/news/list/index.xml',
      icon: Icons.circle,
      color: Colors.deepPurpleAccent,
    ),
    NewsSource(
      name: 'Sky News',
      url: 'https://news.sky.com/watch-live',
      rssUrl: 'https://feeds.skynews.com/feeds/rss/world.xml',
      icon: Icons.cloud,
      color: Colors.blue,
    ),
    NewsSource(
      name: 'CNA',
      url: 'https://www.channelnewsasia.com/watch',
      rssUrl:
          'https://www.channelnewsasia.com/api/v1/rss-outbound-feed?_format=xml',
      icon: Icons.trending_up,
      color: Colors.blue,
    ),
    NewsSource(
      name: 'BBC Africa',
      url: 'https://www.bbc.com/news/world/africa',
      rssUrl: 'https://feeds.bbci.co.uk/news/world/africa/rss.xml',
      icon: Icons.public_outlined,
      color: Colors.brown,
    ),
    NewsSource(
      name: 'DW News',
      url: 'https://www.dw.com/en/live-tv/channel-english',
      rssUrl: 'https://rss.dw.com/rdf/rss-en-all',
      icon: Icons.newspaper,
      color: Colors.deepPurpleAccent,
    ),
    // Kenyan Sources
    NewsSource(
      name: 'Nation Kenya',
      url: 'https://nation.africa/kenya',
      rssUrl: 'https://nation.africa/kenya.rss',
      icon: Icons.flag,
      color: Colors.lightBlueAccent,
      isLocal: true,
    ),
    NewsSource(
      name: 'Citizen Digital',
      url: 'https://citizen.digital',
      rssUrl: 'https://citizen.digital/rss',
      icon: Icons.tv,
      color: Colors.blue,
      isLocal: true,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _selectedDailySource = _newsSources.first;
    _tabController = TabController(length: 3, vsync: this);
    _fetchBreakingNews();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _refreshController.dispose();
    super.dispose();
  }

  void _showInterstitialIfNeeded() {
    if (kIsWeb) return;
    _articleViewCount++;
    if (_articleViewCount % 5 == 0) {
      AdService.instance.showInterstitialAd();
    }
  }

  Future<void> _fetchBreakingNews() async {
    if (mounted) {
      setState(() {
        _isLoadingBreakingNews = true;
        _hasBreakingError = false;
      });
    }

    try {
      final articles = await _fetchRealNewsFromRss();
      if (!mounted) return;
      setState(() {
        _breakingNews = articles;
        _hasBreakingError = articles.isEmpty;
        _isLoadingBreakingNews = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _breakingNews = [];
        _hasBreakingError = true;
        _isLoadingBreakingNews = false;
      });
    }
  }

  Future<List<NewsArticle>> _fetchRealNewsFromRss() async {
    final feeds = [
      ('https://feeds.bbci.co.uk/news/rss.xml', 'BBC News'),
      ('https://www.aljazeera.com/xml/rss/all.xml', 'Al Jazeera'),
      ('https://feeds.skynews.com/feeds/rss/world.xml', 'Sky News'),
    ];

    for (final (feedUrl, sourceName) in feeds) {
      try {
        final response = await http
            .get(Uri.parse(feedUrl))
            .timeout(const Duration(seconds: 12));

        if (response.statusCode == 200 && response.body.isNotEmpty) {
          final parsed = _parseRssFeedWithPackage(response.body, sourceName);
          if (parsed.isNotEmpty) {
            return parsed;
          }
        }
      } catch (_) {}
    }

    return [];
  }

  List<NewsArticle> _parseRssFeedWithPackage(String xml, String sourceName) {
    final articles = <NewsArticle>[];

    try {
      final channel = RssFeed.parse(xml);

      for (final item in channel.items.take(20)) {
        String? imageUrl;

        if (item.media != null && item.media!.contents.isNotEmpty) {
          imageUrl = item.media!.contents.first.url;
        } else if (item.enclosure != null) {
          imageUrl = item.enclosure!.url;
        } else if (item.description != null) {
          final imgMatch = RegExp(
            r'<img[^>]+src="([^"]+)"',
          ).firstMatch(item.description!);
          if (imgMatch != null) {
            imageUrl = imgMatch.group(1);
          }
        }

        final title = _cleanHtml(item.title ?? '').trim();
        if (title.isEmpty) continue;

        final description = _cleanHtml(item.description ?? '');
        final link = item.link?.trim() ?? '';
        final pubDate =
            item.pubDate?.trim() ?? DateTime.now().toIso8601String();

        articles.add(
          NewsArticle(
            title: title.length > 110 ? '${title.substring(0, 110)}...' : title,
            description: description.length > 160
                ? '${description.substring(0, 160)}...'
                : description,
            url: link,
            imageUrl: _isValidHttpUrl(imageUrl) ? imageUrl! : '',
            source: sourceName,
            publishedAt: pubDate,
          ),
        );
      }
    } catch (_) {}

    return articles;
  }

  bool _isValidHttpUrl(String? url) {
    if (url == null || url.trim().isEmpty) return false;
    final uri = Uri.tryParse(url.trim());
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  String _cleanHtml(String html) {
    return html
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .trim();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'ArinaCave News',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(Icons.today), text: 'Daily'),
            Tab(icon: Icon(Icons.new_releases), text: 'Breaking'),
            Tab(icon: Icon(Icons.source), text: 'Sources'),
          ],
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(
              children: [
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildDailyNewsTab(),
                      _buildBreakingNewsTab(),
                      _buildSourcesTab(),
                    ],
                  ),
                ),
                if (!kIsWeb) const AdBanner(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // TAB 1: Daily News (Embedded WebView on Mobile, Web launcher on Web)
  Widget _buildDailyNewsTab() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              Icon(Icons.source, size: 18, color: Colors.grey.shade600),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButton<NewsSource>(
                  value: _selectedDailySource,
                  isExpanded: true,
                  underline: const SizedBox.shrink(),
                  items: _newsSources.map((source) {
                    return DropdownMenuItem<NewsSource>(
                      value: source,
                      child: Text(
                        source.name,
                        style: TextStyle(
                          color: source.isLocal ? Colors.green.shade700 : null,
                          fontWeight: source.isLocal ? FontWeight.bold : null,
                        ),
                      ),
                    );
                  }).toList(),
                  onChanged: (source) {
                    if (source != null) {
                      setState(() => _selectedDailySource = source);
                    }
                  },
                ),
              ),
              IconButton(
                icon: const Icon(Icons.open_in_new, size: 20),
                tooltip: 'Open full screen',
                onPressed: () => _openNewsSource(_selectedDailySource),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: kIsWeb
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _selectedDailySource.icon,
                          size: 64,
                          color: _selectedDailySource.color,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _selectedDailySource.name,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Open ${_selectedDailySource.name} directly in your browser.',
                          style: TextStyle(color: Colors.grey.shade600),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: () => _launchURL(_selectedDailySource.url),
                          icon: const Icon(Icons.open_in_new),
                          label: Text('Open ${_selectedDailySource.name}'),
                        ),
                      ],
                    ),
                  ),
                )
              : WebViewScreen(
                  key: ValueKey(_selectedDailySource.url),
                  source: _selectedDailySource,
                  embedded: true,
                ),
        ),
      ],
    );
  }

  // TAB 2: Breaking News
  Widget _buildBreakingNewsTab() {
    return SmartRefresher(
      controller: _refreshController,
      enablePullDown: true,
      enablePullUp: false,
      header: const ClassicHeader(),
      onRefresh: () async {
        await _fetchBreakingNews();
        _refreshController.refreshCompleted();
      },
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            color: Colors.red.shade50,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(Icons.new_releases, color: Colors.red.shade700),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Live Breaking News',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: Colors.red.shade800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Latest headlines from trusted broadcasters',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _showBreakingNewsInfo,
                    icon: Icon(Icons.info_outline, color: Colors.blue.shade700),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (_isLoadingBreakingNews)
            _buildNewsShimmer()
          else if (_hasBreakingError || _breakingNews.isEmpty)
            _buildNewsFallback()
          else
            ..._breakingNews.asMap().entries.map(
                  (entry) => _buildNewsArticleCard(entry.value, entry.key == 0),
                ),
        ],
      ),
    );
  }

  // TAB 3: All News Sources
  Widget _buildSourcesTab() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Curated News Sources',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(
            kIsWeb
                ? 'Tap any source to open in a new tab'
                : 'Tap any source to open in full-screen reader',
            style: TextStyle(color: Colors.grey.shade600),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth > 600 ? 3 : 2;
                return GridView.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 1.2,
                  ),
                  itemCount: _newsSources.length,
                  itemBuilder: (context, index) {
                    return _buildSourceCard(_newsSources[index]);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSourceCard(NewsSource source) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        onTap: () => _openNewsSource(source),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: source.color.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(source.icon, color: source.color, size: 26),
              ),
              const SizedBox(height: 10),
              Text(
                source.name,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (source.isLocal) ...[
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.green.shade100,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Local',
                    style: TextStyle(
                      color: Colors.green.shade800,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNewsShimmer() {
    return Column(
      children: List.generate(5, (index) {
        return Shimmer.fromColors(
          baseColor: Colors.grey[300]!,
          highlightColor: Colors.grey[100]!,
          child: Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: double.infinity,
                        height: 16,
                        color: Colors.white,
                      ),
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        height: 14,
                        color: Colors.white,
                      ),
                      const SizedBox(height: 8),
                      Container(width: 100, height: 12, color: Colors.white),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _buildNewsFallback() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        children: [
          Icon(Icons.wifi_off, size: 64, color: Colors.grey.shade400),
          const SizedBox(height: 16),
          const Text(
            'Could not load breaking news',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(
            'Check your internet connection or try a quick link below',
            style: TextStyle(color: Colors.grey.shade600),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _fetchBreakingNews,
            icon: const Icon(Icons.refresh),
            label: const Text('Try Again'),
          ),
          const SizedBox(height: 24),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Quick News Links:',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 8),
          _buildQuickNewsLinks(),
        ],
      ),
    );
  }

  Widget _buildQuickNewsLinks() {
    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.open_in_new, size: 20),
          title: const Text('BBC Breaking News'),
          onTap: () => _launchURL('https://www.bbc.com/news'),
        ),
        ListTile(
          leading: const Icon(Icons.open_in_new, size: 20),
          title: const Text('Al Jazeera Latest'),
          onTap: () => _launchURL('https://www.aljazeera.com/news/'),
        ),
        ListTile(
          leading: const Icon(Icons.open_in_new, size: 20),
          title: const Text('Nation Africa Kenya'),
          onTap: () => _launchURL('https://nation.africa/kenya'),
        ),
      ],
    );
  }

  Widget _buildNewsArticleCard(NewsArticle article, bool isTop) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: isTop ? 2 : 1,
      color: isTop ? Colors.red.shade50 : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        onTap: () => _openArticle(article),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  color: Colors.grey.shade200,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: article.imageUrl.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: article.imageUrl,
                          fit: BoxFit.cover,
                          placeholder: (context, url) =>
                              Container(color: Colors.grey.shade200),
                          errorWidget: (context, url, error) =>
                              _buildPlaceholderIcon(),
                        )
                      : _buildPlaceholderIcon(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isTop)
                      Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.red,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          'TOP STORY',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    Text(
                      article.title,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: isTop ? FontWeight.bold : FontWeight.w600,
                        color: isTop ? Colors.red.shade900 : null,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    if (article.description.isNotEmpty)
                      Text(
                        article.description,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Colors.grey.shade700,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          article.source,
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.blue.shade700,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '• ${_formatArticleDate(article.publishedAt)}',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.grey.shade600,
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
      ),
    );
  }

  Widget _buildPlaceholderIcon() {
    return Container(
      color: Colors.grey.shade200,
      child: Icon(Icons.article, size: 32, color: Colors.grey.shade400),
    );
  }

  void _openNewsSource(NewsSource source) {
    _showInterstitialIfNeeded();
    if (kIsWeb) {
      _launchURL(source.url);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => WebViewScreen(source: source)),
    );
  }

  void _openArticle(NewsArticle article) {
    _showInterstitialIfNeeded();
    if (_isValidHttpUrl(article.url)) {
      _launchURL(article.url);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Article link not available')),
      );
    }
  }

  Future<void> _launchURL(String url) async {
    try {
      final uri = Uri.tryParse(url);
      if (uri == null) throw 'Invalid URL';
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        throw 'No app available to open link';
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open article link')),
        );
      }
    }
  }

  DateTime? _parseRssDate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final iso = DateTime.tryParse(trimmed);
    if (iso != null) return iso;

    // Parse standard RSS RFC-1123 dates (e.g. "Wed, 23 Dec 2026 08:30:00 GMT")
    final formats = [
      'EEE, dd MMM yyyy HH:mm:ss',
      'dd MMM yyyy HH:mm:ss',
      'EEE, d MMM yyyy HH:mm:ss',
    ];
    final cleaned =
        trimmed.replaceAll(RegExp(r'\s+(GMT|UTC|[+-]\d{4})$'), '').trim();

    for (final fmt in formats) {
      try {
        return DateFormat(fmt, 'en_US').parseUtc(cleaned).toLocal();
      } catch (_) {}
    }
    return null;
  }

  String _formatArticleDate(String dateString) {
    final date = _parseRssDate(dateString);
    if (date == null) return 'Recently';

    final difference = DateTime.now().difference(date);
    if (difference.inMinutes < 1) return 'Just now';
    if (difference.inMinutes < 60) return '${difference.inMinutes}m ago';
    if (difference.inHours < 24) return '${difference.inHours}h ago';
    if (difference.inDays < 7) return '${difference.inDays}d ago';
    return DateFormat('MMM d, y').format(date);
  }

  void _showBreakingNewsInfo() {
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
                  'Breaking News Info',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                const Text(
                  'We fetch breaking news headlines directly from trusted public RSS feeds without altering publisher content.',
                  style: TextStyle(color: Colors.grey),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Features:',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                _buildFeatureItem(
                  Icons.refresh,
                  'Pull to refresh for latest news',
                ),
                _buildFeatureItem(
                  Icons.open_in_new,
                  'Tap any article to read full story',
                ),
                _buildFeatureItem(
                  Icons.web,
                  'Built-in reader for supported news sites',
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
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

  Widget _buildFeatureItem(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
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

class WebViewScreen extends StatefulWidget {
  final NewsSource source;
  final bool embedded;

  const WebViewScreen({
    super.key,
    required this.source,
    this.embedded = false,
  });

  @override
  State<WebViewScreen> createState() => _WebViewScreenState();
}

class _WebViewScreenState extends State<WebViewScreen> {
  WebViewController? _controller;
  bool _isLoading = true;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _initController();
  }

  void _initController() {
    if (kIsWeb) {
      _isLoading = false;
      return;
    }

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (String url) {
            if (!mounted) return;
            setState(() {
              _isLoading = true;
              _hasError = false;
            });
          },
          onPageFinished: (String url) {
            if (!mounted) return;
            setState(() => _isLoading = false);
          },
          onWebResourceError: (WebResourceError error) {
            if (!mounted) return;
            if (error.isForMainFrame ?? true) {
              setState(() {
                _isLoading = false;
                _hasError = true;
              });
            }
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
      ..loadRequest(Uri.parse(widget.source.url));
  }

  Widget _buildWebViewContent() {
    if (_controller == null) {
      return const Center(child: Text('WebView is unavailable on Web.'));
    }

    return Stack(
      children: [
        WebViewWidget(controller: _controller!),
        if (_hasError)
          Container(
            color: Colors.white,
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.wifi_off, size: 56, color: Colors.grey),
                  const SizedBox(height: 12),
                  Text(
                    'Could not load ${widget.source.name}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () {
                      setState(() => _hasError = false);
                      _controller?.reload();
                    },
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry'),
                  ),
                ],
              ),
            ),
          )
        else if (_isLoading)
          Container(
            color: Colors.white,
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(color: widget.source.color),
                  const SizedBox(height: 16),
                  Text(
                    'Loading ${widget.source.name}...',
                    style: TextStyle(color: widget.source.color),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) {
      return _buildWebViewContent();
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (_controller != null && await _controller!.canGoBack()) {
          await _controller!.goBack();
        } else if (context.mounted) {
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.source.name),
          backgroundColor: widget.source.color,
          foregroundColor: Colors.white,
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () => _controller?.reload(),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(child: _buildWebViewContent()),
              const AdBanner(),
            ],
          ),
        ),
      ),
    );
  }
}

class NewsSource {
  final String name;
  final String url;
  final String rssUrl;
  final IconData icon;
  final Color color;
  final bool isLocal;

  NewsSource({
    required this.name,
    required this.url,
    required this.rssUrl,
    required this.icon,
    required this.color,
    this.isLocal = false,
  });
}

class NewsArticle {
  final String title;
  final String description;
  final String url;
  final String imageUrl;
  final String source;
  final String publishedAt;

  NewsArticle({
    required this.title,
    required this.description,
    required this.url,
    required this.imageUrl,
    required this.source,
    required this.publishedAt,
  });
}
