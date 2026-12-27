import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:arina_cave/hive_models.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

// flutter_adsense is web-only; guard it so mobile builds don't break.
// ignore: avoid_web_libraries_in_flutter
import 'adsense_stub.dart' if (dart.library.js_interop) 'adsense_real.dart';

class AIScreen extends StatefulWidget {
  const AIScreen({super.key});

  @override
  State<AIScreen> createState() => _AIScreenState();
}

class _AIScreenState extends State<AIScreen>
    with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  late final WebViewController _controller;
  bool _isLoading = false;
  bool _showPlatformSelection = true;
  bool _usingGeminiAPI = false;
  FocusNode? _inputFocusNode;

  BannerAd? _bannerAd;
  InterstitialAd? _interstitialAd;
  bool _isBannerAdLoaded = false;
  bool _isInterstitialAdLoaded = false;
  Timer? _interstitialTimer;

  late Box<ChatMessageHive> _chatBox;
  late Box<ConversationHive> _conversationBox;
  late Box<UserProfileHive> _userProfileBox;

  String _geminiApiKey = '';
  final TextEditingController _messageController = TextEditingController();
  final List<ChatMessage> _messages = [];
  bool _geminiInitialized = false;
  bool _isSendingMessage = false;

  bool _enableThinking = false;
  bool _enableReporting = false;
  bool _enableDeleteMessages = false;
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _interestsController = TextEditingController();
  final ValueNotifier<bool> _hasTextOrImages = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _isSendingNotifier = ValueNotifier<bool>(false);

  final ValueNotifier<int> _profileVersion = ValueNotifier<int>(0);

  String _currentTopic = '';
  bool _inputExpanded = false;

  Timer? _headerRotateTimer;
  int _headerRotation = 0;
  static const int _headerChipCount = 10;

  bool _forceNewConversation = false;
  String? _activeConversationId;
  bool _isSavingConversation = false;
  bool _needsResave = false;
  int _historyLoadToken = 0;
  int _activeRequestId = 0;

  String _currentStreamText = '';
  StreamSubscription<String>? _streamSubscription;
  bool _isStreaming = false;
  late ScrollController _scrollController;
  bool _isHiveLoading = true;

  String _lastIncompleteResponse = '';
  bool _isContinuingResponse = false;

  int _retryCount = 0;
  static const int _maxRetries = 5;
  String? _lastFailedPrompt;
  List<Uint8List>? _lastFailedImages;
  bool _hasPartialResponse = false;
  String _partialResponseOnError = '';

  String _selectedModel = 'gemini-2.5-flash-lite';
  final List<GeminiModel> _availableModels = [
    GeminiModel(
      id: 'gemini-2.5-flash-lite',
      name: 'Gemini 2.5 Flash-Lite',
      description: 'Fast & cheap with Free Tier Google Search',
      priority: 'Recommended',
      bestFor: 'Real-time news & daily chat',
      isRecommended: true,
      provider: 'gemini',
    ),
    GeminiModel(
      id: 'gemini-robotics-er-2-preview',
      name: 'Gemini Robotics ER 2',
      description: 'Vision & robotics preview with Google Search',
      priority: 'Search+VLM',
      bestFor: 'Spatial reasoning & live search',
      isRecommended: false,
      provider: 'gemini',
    ),
    GeminiModel(
      id: 'openai/gpt-oss-120b',
      name: 'GPT OSS 120B (Groq)',
      description: 'OpenAI open-weight flagship + Web Search',
      priority: 'Fast+Search',
      bestFor: 'Reasoning, coding & live search',
      isRecommended: false,
      provider: 'groq',
    ),
    GeminiModel(
      id: 'openai/gpt-oss-20b',
      name: 'GPT OSS 20B (Groq)',
      description: 'Compact open-weight + Web Search, ultra-low cost',
      priority: 'Budget',
      bestFor: 'Fast search & simple tasks',
      isRecommended: false,
      provider: 'groq',
    ),
    GeminiModel(
      id: 'gemini-3.5-flash-lite',
      name: 'Gemini 3.5 Flash-Lite',
      description: 'High-RPM (~15 RPM) 2.5 successor (No free Search)',
      priority: 'High-RPM',
      bestFor: 'Fast non-search chatting',
      isRecommended: false,
      provider: 'gemini',
    ),
    GeminiModel(
      id: 'gemini-3.1-flash-lite',
      name: 'Gemini 3.1 Flash-Lite',
      description: 'Lightweight high-RPM backup (No free Search)',
      priority: 'Backup',
      bestFor: 'Backup fast chatting',
      isRecommended: false,
      provider: 'gemini',
    ),
    GeminiModel(
      id: 'gemini-3.6-flash',
      name: 'Gemini 3.6 Flash',
      description: 'Balanced 3.x Flash for daily chat (No free Search)',
      priority: 'Balanced',
      bestFor: 'General multimodal chat',
      isRecommended: false,
      provider: 'gemini',
    ),
    GeminiModel(
      id: 'gemini-3.8-flash',
      name: 'Gemini 3.8 Flash',
      description: 'Strongest 3.x Flash (~5 RPM, no free Search)',
      priority: 'Coding',
      bestFor: 'Complex coding & tasks',
      isRecommended: false,
      provider: 'gemini',
    ),
    GeminiModel(
      id: 'gemini-4-hydrogen',
      name: 'Gemini 4 Hydrogen',
      description: 'Smartest Free Tier Gemini 4 (Tight limits, no free Search)',
      priority: 'Frontier',
      bestFor: 'Hard reasoning & coding',
      isRecommended: false,
      provider: 'gemini',
    ),
  ];

  final List<GlobalKey> _messageKeys = [];

  final List<AIPlatform> _aiPlatforms = [
    AIPlatform(
      name: 'ChatGPT',
      url: 'https://chat.openai.com/',
      icon: Icons.smart_toy,
      color: Colors.green,
      description: 'OpenAI\'s conversational AI',
    ),
    AIPlatform(
      name: 'Gemini API',
      url: 'gemini://api',
      icon: Icons.auto_awesome,
      color: Colors.orange,
      description: 'Google\'s AI (Direct API)',
    ),
    AIPlatform(
      name: 'Gemini Web',
      url: 'https://gemini.google.com/',
      icon: Icons.language,
      color: Colors.blue,
      description: 'Google Gemini Web Version',
    ),
    AIPlatform(
      name: 'Claude',
      url: 'https://claude.ai/',
      icon: Icons.face,
      color: Colors.purple,
      description: 'Anthropic\'s Constitutional AI',
    ),
    AIPlatform(
      name: 'DeepSeek',
      url: 'https://chat.deepseek.com/',
      icon: Icons.psychology,
      color: Colors.blue,
      description: 'Free advanced AI model',
    ),
    AIPlatform(
      name: 'Blackbox',
      url: 'https://blackbox.ai/',
      icon: Icons.search,
      color: Colors.white,
      description: 'AI-powered search engine',
    ),
  ];

  final ImagePicker _picker = ImagePicker();
  final List<Uint8List> _selectedImages = [];

  final bool _enableAutoScroll = true;
  final bool _enableStreaming = true;
  final bool _enableImageUpload = true;
  final bool _enableHistory = true;
  double _temperature = 0.2;

  int _maxContextMessages = 30;
  final bool _enableSmartContext = true;

  bool _alwaysSearchForAccuracy = true;
  bool _paidTierSearchForNewModels = false;

  final Stopwatch _thinkingStopwatch = Stopwatch();
  String _currentThinkingProcess = '';
  bool _isThinkingComplete = false;
  bool _isThinkingPhase = false;
  String _currentActivityLabel = '🧠 Thinking...';
  bool _hasWebSearchGrounding = false;

  DateTime? _thinkingPhaseStartedAt;

  final bool _enableWebSearch = false;

  Timer? _autoScrollTimer;
  Timer? _scrollButtonTimer;
  bool _showScrollButton = false;
  bool _userScrolledUp = false;
  bool _isRetryCancelled = false;

  int _currentVisibleTurn = 1;
  int? _activeErrorIndex;

  bool get _isMobile => !kIsWeb;

  @override
  bool get wantKeepAlive => true;

  bool _modelSupportsSearchOnCurrentTier(String modelId, String provider) {
    if (provider == 'groq') return true;
    if (modelId == 'gemini-2.5-flash-lite' ||
        modelId == 'gemini-robotics-er-2-preview') {
      return true;
    }
    return _paidTierSearchForNewModels;
  }

  bool _willUseSearchForModel(String modelId, String provider) {
    return (_alwaysSearchForAccuracy || _enableWebSearch) &&
        _modelSupportsSearchOnCurrentTier(modelId, provider);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scrollController = ScrollController();
    _scrollController.addListener(_onScroll);
    _messageController.addListener(_updateSendButtonState);

    _initializeHive();
    _initializeApiKey();
    _initializeWebView();
    _initializeFocusNode();

    if (_isMobile) {
      MobileAds.instance.initialize();
      _loadBannerAd();
      _loadInterstitialAd();
      _startInterstitialTimer();
    }

    _headerRotateTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      if (!mounted) return;
      setState(() {
        _headerRotation = (_headerRotation + 1) % _headerChipCount;
      });
    });
  }

  void _updateSendButtonState() {
    final hasText = _messageController.text.trim().isNotEmpty;
    final hasImages = _selectedImages.isNotEmpty;
    _hasTextOrImages.value = hasText || hasImages;
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;

    final isNearBottom =
        _scrollController.offset >=
        _scrollController.position.maxScrollExtent - 150;

    if (!isNearBottom) {
      if (!_showScrollButton) {
        setState(() {
          _showScrollButton = true;
          _userScrolledUp = true;
        });
        _resetScrollButtonTimer();
      }
    } else {
      if (_userScrolledUp) {
        setState(() {
          _userScrolledUp = false;
          _showScrollButton = false;
        });
      }
    }

    _recalculateVisibleTurn();
  }

  void _recalculateVisibleTurn() {
    if (!_scrollController.hasClients) return;
    if (_messages.isEmpty) {
      if (_currentVisibleTurn != 1) {
        setState(() => _currentVisibleTurn = 1);
      }
      return;
    }

    int visibleTurn = 1;
    int userCount = 0;
    for (int i = 0; i < _messages.length; i++) {
      if (!_messages[i].isUser) continue;
      userCount++;
      if (i >= _messageKeys.length) continue;
      final ctx = _messageKeys[i].currentContext;
      if (ctx == null) continue;
      final box = ctx.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final pos = box.localToGlobal(Offset.zero);

      const topThreshold = 60.0;
      if (pos.dy < topThreshold) {
        visibleTurn = userCount;
      } else {
        break;
      }
    }
    if (visibleTurn != _currentVisibleTurn) {
      setState(() => _currentVisibleTurn = visibleTurn);
    }
  }

  String _topicForTurn(int turn) {
    if (turn < 1) turn = 1;
    int userCount = 0;
    for (final m in _messages) {
      if (!m.isUser) continue;
      userCount++;
      if (userCount == turn) {
        final words = m.text.trim().split(RegExp(r'\s+'));
        final take = words.length >= 3 ? 3 : words.length;
        return words.take(take).join(' ');
      }
    }
    return _currentTopic.isNotEmpty ? _currentTopic : 'Chat';
  }

  void _resetScrollButtonTimer() {
    _scrollButtonTimer?.cancel();
    _scrollButtonTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) {
        setState(() {
          _showScrollButton = false;
        });
      }
    });
  }

  void _initializeFocusNode() {
    _inputFocusNode = FocusNode();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.paused) {
      _saveConversation();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cleanupResourcesSync();
    super.dispose();
  }

  void _cleanupResourcesSync() {
    _interstitialTimer?.cancel();
    _interstitialTimer = null;
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    _scrollButtonTimer?.cancel();
    _scrollButtonTimer = null;
    _headerRotateTimer?.cancel();
    _headerRotateTimer = null;

    _streamSubscription?.cancel();
    _streamSubscription = null;

    _scrollController.removeListener(_onScroll);
    _messageController.removeListener(_updateSendButtonState);
    _messageController.dispose();
    _nameController.dispose();
    _interestsController.dispose();
    _inputFocusNode?.dispose();
    _scrollController.dispose();
    _hasTextOrImages.dispose();
    _isSendingNotifier.dispose();
    _profileVersion.dispose();

    if (_isMobile) {
      _bannerAd?.dispose();
      _bannerAd = null;
      _interstitialAd?.dispose();
      _interstitialAd = null;
    }
  }

  Future<void> _initializeHive() async {
    try {
      _chatBox = await Hive.openBox<ChatMessageHive>('chat_messages');
      _conversationBox = await Hive.openBox<ConversationHive>('conversations');
      _userProfileBox = await Hive.openBox<UserProfileHive>('user_profile');

      await _loadUserProfile();
      await _loadChatHistoryForModel(_selectedModel, allowDuringInit: true);
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() {
          _isHiveLoading = false;
        });
      } else {
        _isHiveLoading = false;
      }
    }
  }

  void _initializeApiKey() {
    _geminiApiKey = 'proxy';
    _geminiInitialized = true;
  }

  void _loadBannerAd() {
    final banner = BannerAd(
      size: AdSize.banner,
      adUnitId: 'ca-app-pub-1472609237394607/7118264698',
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (!mounted) {
            ad.dispose();
            return;
          }
          setState(() {
            _isBannerAdLoaded = true;
          });
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          _bannerAd = null;
          if (!mounted) return;
          setState(() {
            _isBannerAdLoaded = false;
          });
        },
      ),
      request: const AdRequest(),
    );
    _bannerAd = banner;
    banner.load();
  }

  void _loadInterstitialAd() {
    InterstitialAd.load(
      adUnitId: 'ca-app-pub-1472609237394607/5863485201',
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
        _interstitialAd = null;
        _isInterstitialAdLoaded = false;
        if (mounted) {
          _loadInterstitialAd();
        }
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        ad.dispose();
        _interstitialAd = null;
        _isInterstitialAdLoaded = false;
        if (mounted) {
          _loadInterstitialAd();
        }
      },
    );
  }

  void _startInterstitialTimer() {
    _interstitialTimer?.cancel();
    _interstitialTimer = Timer.periodic(const Duration(minutes: 5), (timer) {
      if (_isInterstitialAdLoaded && _interstitialAd != null) {
        _showInterstitialAd();
      }
    });
  }

  void _showInterstitialAd() {
    final ad = _interstitialAd;
    if (ad != null && _isInterstitialAdLoaded) {
      _interstitialAd = null;
      _isInterstitialAdLoaded = false;
      try {
        ad.show();
      } catch (_) {
        ad.dispose();
        _loadInterstitialAd();
      }
      _interstitialTimer?.cancel();
      _startInterstitialTimer();
    }
  }

  Widget _buildBannerAd() {
    if (kIsWeb) return const SizedBox.shrink();
    if (!_isBannerAdLoaded || _bannerAd == null) {
      return const SizedBox.shrink();
    }
    return Container(
      height: 50,
      margin: const EdgeInsets.only(bottom: 8),
      child: AdWidget(ad: _bannerAd!),
    );
  }

  Future<void> _pickImage() async {
    if (!_enableImageUpload) return;
    try {
      final XFile? image = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1024,
      );
      if (image != null) {
        final bytes = await image.readAsBytes();
        if (mounted) {
          setState(() {
            _selectedImages.add(bytes);
            _updateSendButtonState();
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _removeImage(int index) async {
    if (mounted && index >= 0 && index < _selectedImages.length) {
      setState(() {
        _selectedImages.removeAt(index);
        _updateSendButtonState();
      });
    }
  }

  Future<void> _changeModel(String newModel) async {
    await _saveConversation();
    await _cancelCurrentStream();

    if (!mounted) return;

    setState(() {
      _selectedModel = newModel;
      _messages.clear();
      _messageKeys.clear();
      _activeErrorIndex = null;
      _currentStreamText = '';
      _isStreaming = false;
      _selectedImages.clear();
      _updateSendButtonState();
      _currentThinkingProcess = '';
      _isThinkingComplete = false;
      _isThinkingPhase = false;
      _lastIncompleteResponse = '';
      _retryCount = 0;
      _lastFailedPrompt = null;
      _lastFailedImages = null;
      _hasPartialResponse = false;
      _partialResponseOnError = '';
      _activeConversationId = null;
      _currentTopic = '';
      _currentVisibleTurn = 1;
    });

    await _loadChatHistoryForModel(newModel);

    if (!mounted) return;
    final modelObj = _availableModels.firstWhere(
      (m) => m.id == newModel,
      orElse: () => _availableModels.first,
    );
    final searchActive = _willUseSearchForModel(modelObj.id, modelObj.provider);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Switched to: ${modelObj.name} (${searchActive ? "Search ON" : "No Free Search"})',
        ),
        backgroundColor: Colors.orange,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  String _getConversationPreview(String conversationId) {
    if (!Hive.isBoxOpen('chat_messages')) return 'Untitled chat';
    final messages =
        _chatBox.values
            .where((m) => m.conversationId == conversationId)
            .toList()
          ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    final firstUserMessage =
        messages.where((m) => m.isUser).isNotEmpty
            ? messages.firstWhere((m) => m.isUser)
            : null;
    final text = firstUserMessage?.text.trim() ?? 'Untitled chat';
    if (text.length <= 80) return text;
    return '${text.substring(0, 80)}...';
  }

  Future<void> _deleteEmptyActiveConversation() async {
    final convId = _activeConversationId;
    if (convId == null ||
        !Hive.isBoxOpen('chat_messages') ||
        !Hive.isBoxOpen('conversations')) {
      return;
    }
    try {
      final msgKeys =
          _chatBox.values
              .where((m) => m.conversationId == convId)
              .map((m) => m.key)
              .toList();
      if (msgKeys.isNotEmpty) {
        await _chatBox.deleteAll(msgKeys);
      }
      final convKeys =
          _conversationBox.values
              .where((c) => c.id == convId)
              .map((c) => c.key)
              .toList();
      if (convKeys.isNotEmpty) {
        await _conversationBox.deleteAll(convKeys);
      }
    } catch (_) {}
  }

  Future<bool> _deleteConversation(String conversationId) async {
    if (!Hive.isBoxOpen('chat_messages') || !Hive.isBoxOpen('conversations')) {
      return false;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Delete Conversation'),
            content: const Text(
              'Are you sure you want to delete this conversation? This cannot be undone.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text(
                  'Delete',
                  style: TextStyle(color: Colors.red),
                ),
              ),
            ],
          ),
    );

    if (confirmed != true) return false;

    try {
      final msgKeys =
          _chatBox.values
              .where((msg) => msg.conversationId == conversationId)
              .map((msg) => msg.key)
              .toList();
      if (msgKeys.isNotEmpty) {
        await _chatBox.deleteAll(msgKeys);
      }

      final convKeys =
          _conversationBox.values
              .where((conv) => conv.id == conversationId)
              .map((conv) => conv.key)
              .toList();
      if (convKeys.isNotEmpty) {
        await _conversationBox.deleteAll(convKeys);
      }

      if (_activeConversationId == conversationId && mounted) {
        setState(() {
          _messages.clear();
          _messageKeys.clear();
          _activeErrorIndex = null;
          _activeConversationId = null;
          _currentStreamText = '';
          _currentThinkingProcess = '';
          _isThinkingComplete = false;
          _isThinkingPhase = false;
          _currentTopic = '';
          _currentVisibleTurn = 1;
          _lastIncompleteResponse = '';
        });
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Conversation deleted'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 2),
          ),
        );
      }
      return true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Failed to delete conversation'),
            backgroundColor: Colors.red,
            duration: Duration(seconds: 2),
          ),
        );
      }
      return false;
    }
  }

  List<ChatMessage> _deduplicateHiveMessages(List<ChatMessageHive> raw) {
    final sorted = List<ChatMessageHive>.from(raw)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final result = <ChatMessage>[];
    for (final msg in sorted) {
      final isDuplicateOfPrev =
          result.isNotEmpty &&
          result.last.isUser == msg.isUser &&
          result.last.isError == msg.isError &&
          result.last.text == msg.text &&
          (result.last.timestamp.difference(msg.timestamp).inSeconds).abs() <=
              2;

      if (isDuplicateOfPrev) continue;

      result.add(
        ChatMessage(
          text: msg.text,
          isUser: msg.isUser,
          timestamp: msg.timestamp,
          isLoading: false,
          isError: msg.isError,
          thinkingProcess: msg.thinkingProcess,
          thinkingTime:
              msg.thinkingTimeMs != null
                  ? Duration(milliseconds: msg.thinkingTimeMs!)
                  : null,
          images: msg.imageBytes,
          isIncomplete: msg.isIncomplete ?? false,
        ),
      );
    }
    return result;
  }

  Future<void> _loadChatHistoryForModel(
    String modelId, {
    bool allowDuringInit = false,
  }) async {
    if (!_enableHistory) return;
    if ((!allowDuringInit && _isHiveLoading) ||
        !Hive.isBoxOpen('conversations') ||
        !Hive.isBoxOpen('chat_messages')) {
      return;
    }

    final int loadToken = ++_historyLoadToken;

    try {
      final conversations =
          _conversationBox.values
              .where((conv) => conv.modelUsed == modelId)
              .toList()
            ..sort(
              (a, b) =>
                  b.lastMessageTimestamp.compareTo(a.lastMessageTimestamp),
            );

      if (loadToken != _historyLoadToken || modelId != _selectedModel) return;

      if (conversations.isNotEmpty) {
        final latestConversation = conversations.first;
        final rawMessages =
            _chatBox.values
                .where((msg) => msg.conversationId == latestConversation.id)
                .toList();
        final deduped = _deduplicateHiveMessages(rawMessages);
        final hadDuplicates = deduped.length != rawMessages.length;

        if (!mounted ||
            loadToken != _historyLoadToken ||
            modelId != _selectedModel) {
          return;
        }

        setState(() {
          _messages.clear();
          _messageKeys.clear();
          _activeErrorIndex = null;
          for (final msg in deduped) {
            _messages.add(msg);
            _messageKeys.add(GlobalKey());
          }
          _activeConversationId = latestConversation.id;
          _currentTopic = latestConversation.title ?? '';
          _currentVisibleTurn = 1;
        });

        if (hadDuplicates) {
          await _saveConversation();
        }

        final lastAiMsg = _messages.lastWhere(
          (m) => !m.isUser && m.isIncomplete && !m.isError,
          orElse:
              () => ChatMessage(
                text: '',
                isUser: false,
                timestamp: DateTime.now(),
              ),
        );
        _lastIncompleteResponse = lastAiMsg.text;
      } else {
        if (mounted) {
          setState(() {
            _activeErrorIndex = null;
            _activeConversationId = null;
            _currentTopic = '';
            _currentVisibleTurn = 1;
            _lastIncompleteResponse = '';
          });
        }
      }
    } catch (_) {}
  }

  bool _isTimeSensitiveQuery(String query) {
    if (_alwaysSearchForAccuracy) return true;
    final keywords = [
      'today',
      'now',
      'current',
      'latest',
      'recent',
      'breaking',
      'news',
      '2024',
      '2025',
      '2026',
      'update',
      'happening now',
      'just happened',
      'this week',
      'this month',
      'this year',
    ];
    final lowerQuery = query.toLowerCase();
    return keywords.any((keyword) => lowerQuery.contains(keyword));
  }

  bool _checkIfResponseIncomplete(String response) {
    if (response.isEmpty) return false;
    final trimmedResponse = response.trim();
    if (trimmedResponse.contains('```') &&
        (trimmedResponse.split('```').length - 1) % 2 != 0) {
      return true;
    }
    final incompleteIndicators = [
      '...',
      '..',
      '--',
      '…',
      'etc.',
      'and',
      'but',
      'however',
      'therefore',
      'moreover',
      'furthermore',
      'in addition',
    ];
    final lastSentence = trimmedResponse.split('\n').last.toLowerCase();
    for (final indicator in incompleteIndicators) {
      if (lastSentence.endsWith(indicator.toLowerCase()) ||
          lastSentence.endsWith('${indicator.toLowerCase()}.')) {
        return true;
      }
    }
    final lines = trimmedResponse.split('\n');
    if (lines.isNotEmpty) {
      final lastLine = lines.last.trim();
      if ((lastLine.startsWith('- ') ||
              lastLine.startsWith('* ') ||
              lastLine.startsWith('+ ')) &&
          !lastLine.endsWith('.') &&
          !lastLine.endsWith('!') &&
          !lastLine.endsWith('?')) {
        return true;
      }
      if (RegExp(r'^\d+\.\s').hasMatch(lastLine) &&
          !lastLine.endsWith('.') &&
          !lastLine.endsWith('!') &&
          !lastLine.endsWith('?')) {
        return true;
      }
    }
    return false;
  }

  List<Map<String, dynamic>> _buildSmartContext(
    String currentPrompt,
    List<Uint8List>? currentImages, {
    bool useSearchGrounding = true,
  }) {
    final List<Map<String, dynamic>> contents = [];
    final bool hasProfileBox = Hive.isBoxOpen('user_profile');
    final userProfiles =
        hasProfileBox ? _userProfileBox.values : const <UserProfileHive>[];
    final hasUserInfo = userProfiles.isNotEmpty;
    final userName = hasUserInfo ? userProfiles.first.name : '';
    final userInterests = hasUserInfo ? userProfiles.first.interests : '';

    final now = DateTime.now();
    final dateFormatter = DateFormat('MMMM dd, yyyy');
    final timeFormatter = DateFormat('HH:mm');
    final currentDate = dateFormatter.format(now);
    final currentTime = timeFormatter.format(now);
    final currentYear = now.year;

    String systemPrompt = '''You are a helpful AI assistant.

CRITICAL INSTRUCTIONS:
1. Answer the user's CURRENT/LATEST message as the main task
2. The previous messages are provided so you have real memory of this conversation
3. Do not pretend you have no memory of earlier turns in this same conversation
4. Do not repeat earlier turns back verbatim unless asked
5. Keep your response focused on what was JUST asked

Current Date: $currentDate
Current Time: $currentTime
Current Year: $currentYear''';

    if (hasUserInfo && userName.isNotEmpty) {
      systemPrompt += '\n\nUser\'s name: $userName';
      if (userInterests.isNotEmpty) {
        systemPrompt += '\nUser interests: $userInterests';
      }
    }

    systemPrompt += '''

PRE-RESPONSE QUALITY REVIEW (MANDATORY):
- Before emitting the first response token, privately prepare and check the answer.
- Verify that it answers the user's latest request and follows all stated constraints.
- Check factual claims, calculations, code syntax, spelling, grammar, and logical consistency.
- Correct mistakes in the draft before producing the final response.
- Output only the corrected final answer. Never output drafts, private analysis, hidden chain-of-thought, or notes to yourself.
- If uncertain, state the uncertainty clearly. Never invent names, versions, dates, or citations.

TABLE FORMATTING:
- Use proper Markdown tables (| header | header | with separator |---|---|).
- NEVER use dots, ellipses, or placeholder text for a table.

MATH FORMATTING:
- Use plain text, not LaTeX.
- Use Cin, Cout, AND, OR, XOR, NOT in words where applicable.
- Use * or × for multiplication and / for division.
- Do not wrap formulas in dollar-sign delimiters.
''';

    if (useSearchGrounding) {
      systemPrompt += '''

GROUNDING & ACCURACY (MANDATORY):
- You have live Web/Google Search grounding enabled. ALWAYS use it to verify any fact that could have changed over time or involves recent news.
- NEVER say "as of my knowledge cutoff", "I don't have information about X", "X does not exist", or "the latest is Y" without checking search results first.
- If the user names something you don't recognise, DO NOT claim it doesn't exist. Search first.
- If search and memory disagree, trust search.''';

      if (!_enableWebSearch) {
        systemPrompt +=
            '\n\nNote: For time-sensitive info, acknowledge your knowledge cutoff ONLY if search results are unavailable.';
      }
    } else {
      final isTimeSensitive = _isTimeSensitiveQuery(currentPrompt);
      if (isTimeSensitive && !_enableWebSearch) {
        systemPrompt +=
            '\n\nNote: Live web search is disabled on this Free Tier model (switch to Gemini 2.5 Flash-Lite, Robotics ER 2, or Groq for live Google/Web search). Acknowledge your knowledge cutoff for current events.';
      }
    }

    final bool isFirstTurn =
        _messages.where((m) => m.isUser).length <= 1 && _currentTopic.isEmpty;
    if (isFirstTurn) {
      systemPrompt += '''

At the very start of your reply, output a topic tag on its own line in this exact format: [TOPIC: up to 3 words]. Then continue with your normal reply on the next line.''';
    }

    if (_enableThinking) {
      systemPrompt +=
          '\n\nOUTPUT FORMAT (STRICT): Begin your reply with the literal token THINKING_START. Then write a DETAILED user-facing explanation of your approach: how you understand the request, your plan, the steps you will take, and the checks you will run. This may be several paragraphs and should be as long as the task needs. Then write the literal token THINKING_END. Immediately after THINKING_END, write the COMPLETE final answer (explanations, calculations, equations, examples, tables, conclusions). Never put the final answer inside the thinking block. The thinking block is a user-facing approach summary, not private chain-of-thought — do not include raw internal deliberation, only a clear explanation of what you are doing and why.';
    }

    contents.add({
      'role': 'user',
      'parts': [
        {'text': systemPrompt},
      ],
    });

    contents.add({
      'role': 'model',
      'parts': [
        {
          'text':
              'Understood. I will use the full conversation history as real memory.${hasUserInfo && userName.isNotEmpty ? ' I know your name is $userName.' : ''} Current date: $currentDate.${useSearchGrounding ? ' I will verify with live Search before answering.' : ''} I will think deeply and review my draft before responding.${_enableThinking ? ' I will use the thinking format.' : ''} I will follow the formatting rules: no LaTeX, math in plain text, Cout/Cin not C_{out}/C_{in}, AND/OR/XOR/NOT in words.',
        },
      ],
    });

    if (_messages.isNotEmpty) {
      final chatMessages =
          _messages
              .where(
                (msg) =>
                    !msg.isError &&
                    !msg.text.contains('I understand') &&
                    !msg.text.contains('Understood'),
              )
              .toList();

      for (int i = chatMessages.length - 1; i >= 0; i--) {
        if (chatMessages[i].isUser &&
            chatMessages[i].text.trim() == currentPrompt.trim()) {
          chatMessages.removeAt(i);
          break;
        }
      }

      List<ChatMessage> contextMessages;

      if (chatMessages.length <= _maxContextMessages) {
        contextMessages = chatMessages;
      } else {
        contextMessages = [
          ...chatMessages.take(2),
          ...chatMessages.skip(chatMessages.length - (_maxContextMessages - 2)),
        ];

        contents.add({
          'role': 'user',
          'parts': [
            {'text': '[Earlier conversation history omitted for brevity]'},
          ],
        });

        contents.add({
          'role': 'model',
          'parts': [
            {'text': 'Noted. I\'ll keep that context in mind.'},
          ],
        });
      }

      for (final msg in contextMessages) {
        contents.add({
          'role': msg.isUser ? 'user' : 'model',
          'parts': [
            {'text': msg.text},
          ],
        });
      }
    }

    final List<Map<String, dynamic>> currentParts = [
      {'text': currentPrompt},
    ];

    if (currentImages != null && currentImages.isNotEmpty) {
      for (var imageBytes in currentImages) {
        String mimeType = 'image/jpeg';
        if (imageBytes.length > 8) {
          final firstBytes = imageBytes.sublist(0, 8);
          if (firstBytes[0] == 0x89 &&
              firstBytes[1] == 0x50 &&
              firstBytes[2] == 0x4E &&
              firstBytes[3] == 0x47) {
            mimeType = 'image/png';
          } else if (firstBytes[0] == 0x47 &&
              firstBytes[1] == 0x49 &&
              firstBytes[2] == 0x46) {
            mimeType = 'image/gif';
          } else if (firstBytes[0] == 0x52 &&
              firstBytes[1] == 0x49 &&
              firstBytes[2] == 0x46 &&
              firstBytes[3] == 0x46) {
            mimeType = 'image/webp';
          } else if (firstBytes[0] == 0x42 && firstBytes[1] == 0x4D) {
            mimeType = 'image/bmp';
          }
        }
        currentParts.add({
          'inline_data': {
            'mime_type': mimeType,
            'data': base64Encode(imageBytes),
          },
        });
      }
    }

    contents.add({'role': 'user', 'parts': currentParts});
    return contents;
  }

  String _stripTopicTag(String text) {
    return text.replaceFirst(RegExp(r'^\s*\[TOPIC:[^\]]*\]\s*\n?'), '');
  }

  String _extractUpstreamMessage(String raw) {
    String extracted = raw;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final err = decoded['error'];
        if (err is Map) {
          final nestedMsg = err['message']?.toString() ?? '';
          try {
            final nestedDecoded = jsonDecode(nestedMsg);
            if (nestedDecoded is Map && nestedDecoded['error'] is Map) {
              extracted =
                  nestedDecoded['error']['message']?.toString() ?? nestedMsg;
            } else {
              extracted = nestedMsg;
            }
          } catch (_) {
            extracted = nestedMsg.isNotEmpty ? nestedMsg : raw;
          }
        } else if (err != null) {
          extracted = err.toString();
        }
      }
    } catch (_) {}
    return extracted.trim();
  }

  String _formatFriendlyApiError(Object error) {
    if (error is _ApiException) {
      final code = error.statusCode;
      final detail = error.cleanMessage;
      final lower = detail.toLowerCase();

      if (code == 429 ||
          lower.contains('resource_exhausted') ||
          lower.contains('quota') ||
          lower.contains('rate limit')) {
        return '⚠️ Quota or Rate Limit Exceeded (HTTP $code)\n\n'
            'You hit the free-tier request or token limit for $_selectedModel.\n\n'
            'Details: $detail';
      }
      if (code == 404 ||
          lower.contains('not_found') ||
          lower.contains('is not found')) {
        return '🔍 Model Not Found or Retired (HTTP $code)\n\n'
            'The model ID "$_selectedModel" is not recognized by the API.\n\n'
            'Details: $detail';
      }
      if (code == 401 ||
          code == 403 ||
          lower.contains('permission_denied') ||
          lower.contains('api key') ||
          lower.contains('billing') ||
          lower.contains('paid tier')) {
        return '🔒 Access / Tier Restriction (HTTP $code)\n\n'
            'Your API key does not have permission for this model or feature (for example, Paid Tier required).\n\n'
            'Details: $detail';
      }
      if (code == 400) {
        return '⚠️ Invalid Request for $_selectedModel (HTTP 400)\n\n'
            'Details: $detail';
      }
      if (code == 503 ||
          code == 500 ||
          code == 502 ||
          code == 504 ||
          lower.contains('unavailable') ||
          lower.contains('overloaded') ||
          lower.contains('demand')) {
        return '🔥 Server Temporarily Overloaded (HTTP $code)\n\n'
            'The provider is experiencing high demand for $_selectedModel. Switch to Gemini 2.5 Flash-Lite, 3.5 Flash-Lite, or Groq, or try again.\n\n'
            'Details: $detail';
      }
      return '❌ API Error (HTTP ${code ?? "unknown"})\n\n$detail';
    }

    final raw = error.toString().replaceFirst('Exception: ', '');
    final lower = raw.toLowerCase();

    if (error is TimeoutException || lower.contains('timed out')) {
      return '⏱️ Request Timed Out\n\n'
          '$_selectedModel took too long to respond (overloaded or deep thinking). Try Gemini 2.5 Flash-Lite, 3.5 Flash-Lite, or Groq.\n\n'
          'Details: $raw';
    }
    if (lower.contains('socketexception') ||
        lower.contains('clientexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('network is unreachable') ||
        lower.contains('connection refused') ||
        lower.contains('connection reset') ||
        lower.contains('connection closed') ||
        lower.contains('xmlhttprequest error') ||
        lower.contains('failed to fetch')) {
      return '📡 Network Error\n\n'
          'Could not reach the server. Check your Wi-Fi or mobile data connection.\n\n'
          'Details: $raw';
    }
    if (lower.contains('safety') ||
        lower.contains('prohibited_content') ||
        lower.contains('recitation') ||
        lower.contains('blocked')) {
      return '🛡️ Response Blocked\n\n$raw';
    }

    return '❌ Error\n\n$raw';
  }

  String? _fastThinkingLevelForModel(String modelId) {
    if (_enableThinking) return null;
    if (modelId == 'gemini-3.5-flash-lite' ||
        modelId == 'gemini-3.1-flash-lite' ||
        modelId == 'gemini-3.6-flash') {
      return 'minimal';
    }
    if (modelId == 'gemini-3.8-flash' || modelId == 'gemini-4-hydrogen') {
      return 'low';
    }
    return null;
  }

  Stream<String> _streamGeminiResponse(
    String prompt, {
    List<Uint8List>? images,
    void Function(String label)? onActivity,
  }) async* {
    final bool streamMode = _enableStreaming;
    final modelObj = _availableModels.firstWhere(
      (m) => m.id == _selectedModel,
      orElse: () => _availableModels.first,
    );
    final provider = modelObj.provider;
    final String url =
        'https://us-central1-lifematters-c466d.cloudfunctions.net/aiProxy'
        '?model=$_selectedModel&streaming=true&provider=$provider';
    final headers = {'Content-Type': 'application/json'};

    final bool wantSearchTool = _willUseSearchForModel(
      _selectedModel,
      provider,
    );
    const int maxOutTokens = 65536;
    final String? fastThinkingLevel =
        provider == 'gemini'
            ? _fastThinkingLevelForModel(_selectedModel)
            : null;

    final client = http.Client();

    Stream<String> runAttempt(bool includeSearchTool) async* {
      final requestStopwatch = Stopwatch()..start();
      final contents = _buildSmartContext(
        prompt,
        images,
        useSearchGrounding: includeSearchTool,
      );

      final generationConfig = <String, dynamic>{
        'temperature': _temperature,
        'topK': 40,
        'topP': 0.95,
        'maxOutputTokens': maxOutTokens,
        if (fastThinkingLevel != null)
          'thinkingConfig': {'thinkingLevel': fastThinkingLevel},
      };

      final requestBody = <String, dynamic>{
        'contents': contents,
        'generationConfig': generationConfig,
        'safetySettings': [
          {
            'category': 'HARM_CATEGORY_HARASSMENT',
            'threshold': 'BLOCK_ONLY_HIGH',
          },
          {
            'category': 'HARM_CATEGORY_HATE_SPEECH',
            'threshold': 'BLOCK_ONLY_HIGH',
          },
          {
            'category': 'HARM_CATEGORY_SEXUALLY_EXPLICIT',
            'threshold': 'BLOCK_ONLY_HIGH',
          },
          {
            'category': 'HARM_CATEGORY_DANGEROUS_CONTENT',
            'threshold': 'BLOCK_ONLY_HIGH',
          },
        ],
        if (includeSearchTool)
          'tools': [
            {'google_search': {}},
          ],
      };

      final request = http.Request('POST', Uri.parse(url));
      request.headers.addAll(headers);
      request.body = jsonEncode(requestBody);

      final streamedResponse = await client
          .send(request)
          .timeout(
            const Duration(seconds: 180),
            onTimeout: () {
              throw TimeoutException('Request timed out after 180 seconds');
            },
          );

      if (streamedResponse.statusCode != 200) {
        final errorBody = await streamedResponse.stream.bytesToString();
        throw _ApiException(
          statusCode: streamedResponse.statusCode,
          rawBody: errorBody,
          cleanMessage: _extractUpstreamMessage(errorBody),
        );
      }

      String buffer = '';
      String fullBufferedText = '';
      String? blockOrFinishReason;
      bool receivedAnyText = false;

      await for (final chunk in streamedResponse.stream
          .timeout(const Duration(seconds: 180))
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        if (requestStopwatch.elapsed > const Duration(minutes: 5)) {
          throw TimeoutException(
            'The response exceeded the 5-minute time limit.',
          );
        }
        if (chunk.trim().isEmpty) continue;

        if (chunk.startsWith('data: ')) {
          final jsonString = chunk.substring(6).trim();
          if (jsonString == '[DONE]') break;

          try {
            final jsonData = jsonDecode(jsonString);
            if (jsonData['error'] != null) {
              throw _ApiException(
                statusCode:
                    jsonData['error']['code'] is int
                        ? jsonData['error']['code'] as int
                        : null,
                rawBody: jsonString,
                cleanMessage: _extractUpstreamMessage(jsonString),
              );
            }

            if (jsonData['promptFeedback'] != null &&
                jsonData['promptFeedback']['blockReason'] != null) {
              blockOrFinishReason =
                  'Prompt blocked: ${jsonData['promptFeedback']['blockReason']}';
            }

            if (jsonData['candidates'] != null &&
                jsonData['candidates'].isNotEmpty) {
              final candidate = jsonData['candidates'][0];
              if (candidate['finishReason'] != null) {
                final fr = candidate['finishReason'].toString();
                if (fr != 'STOP' && fr != 'MAX_TOKENS') {
                  blockOrFinishReason = 'Stopped by API ($fr)';
                }
              }
              if (candidate['groundingMetadata'] != null) {
                onActivity?.call('🌐 Reviewing web search results...');
              }
              if (candidate['content'] != null &&
                  candidate['content']['parts'] != null) {
                final parts = candidate['content']['parts'];
                final text =
                    parts
                        .where((part) => part is Map && part['text'] is String)
                        .map((part) => part['text'] as String)
                        .join();
                if (text.isNotEmpty) {
                  receivedAnyText = true;
                  buffer += text;

                  if (streamMode) {
                    final drip = buffer;
                    buffer = '';
                    const chunkSize = 56;
                    for (int i = 0; i < drip.length; i += chunkSize) {
                      final end = (i + chunkSize).clamp(0, drip.length);
                      yield drip.substring(i, end);
                      await Future.delayed(const Duration(milliseconds: 1));
                    }
                  } else {
                    fullBufferedText += buffer;
                    buffer = '';
                  }
                }
              }
            }
          } catch (e) {
            if (e is _ApiException) rethrow;
          }
        }
      }

      if (!receivedAnyText && blockOrFinishReason != null) {
        throw Exception(blockOrFinishReason);
      }

      if (!streamMode) yield fullBufferedText;
    }

    bool yieldedAnyChunk = false;
    try {
      await for (final chunk in runAttempt(wantSearchTool)) {
        yieldedAnyChunk = true;
        yield chunk;
      }
    } on _ApiException catch (e) {
      final lower = '${e.cleanMessage} ${e.rawBody}'.toLowerCase();
      final isSearchError =
          e.statusCode == 400 ||
          e.statusCode == 403 ||
          (e.statusCode == 429 &&
              (lower.contains('grounding') ||
                  lower.contains('google_search') ||
                  lower.contains('search') ||
                  _paidTierSearchForNewModels));

      if (!wantSearchTool || yieldedAnyChunk || !isSearchError) {
        rethrow;
      }

      onActivity?.call('⚡ Retrying without Search grounding...');
      await for (final chunk in runAttempt(false)) {
        yield chunk;
      }
    } finally {
      client.close();
    }
  }

  void _showErrorBubble(String errorText, {bool canRetry = true}) {
    if (!mounted) return;
    setState(() {
      if (_activeErrorIndex != null &&
          _activeErrorIndex! < _messages.length &&
          _messages[_activeErrorIndex!].isError) {
        _messages[_activeErrorIndex!] = ChatMessage(
          text: errorText,
          isUser: false,
          timestamp: DateTime.now(),
          isError: true,
          canRetry: canRetry,
        );
      } else {
        _messages.add(
          ChatMessage(
            text: errorText,
            isUser: false,
            timestamp: DateTime.now(),
            isError: true,
            canRetry: canRetry,
          ),
        );
        _messageKeys.add(GlobalKey());
        _activeErrorIndex = _messages.length - 1;
      }
    });
  }

  Future<void> _deleteMessageAt(int index) async {
    if (_isStreaming || _isSendingMessage) return;
    if (index < 0 || index >= _messages.length) return;

    final deletedMsg = _messages[index];
    final deletedKey =
        index < _messageKeys.length ? _messageKeys[index] : GlobalKey();

    setState(() {
      _messages.removeAt(index);
      if (index < _messageKeys.length) {
        _messageKeys.removeAt(index);
      }

      if (_activeErrorIndex != null) {
        if (_activeErrorIndex == index) {
          _activeErrorIndex = null;
        } else if (_activeErrorIndex! > index) {
          _activeErrorIndex = _activeErrorIndex! - 1;
        }
      }

      final lastIncomplete = _messages.lastWhere(
        (m) => !m.isUser && m.isIncomplete && !m.isError,
        orElse:
            () =>
                ChatMessage(text: '', isUser: false, timestamp: DateTime.now()),
      );
      _lastIncompleteResponse = lastIncomplete.text;

      final totalTurns = _messages.where((m) => m.isUser).length;
      if (_currentVisibleTurn > totalTurns) {
        _currentVisibleTurn = totalTurns > 0 ? totalTurns : 1;
      }
    });

    if (_messages.isEmpty) {
      await _deleteEmptyActiveConversation();
    } else {
      await _saveConversation();
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Message deleted'),
        backgroundColor: Colors.grey.shade900,
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: 'UNDO',
          textColor: Colors.orange,
          onPressed: () async {
            if (!mounted) return;
            final insertAt = index.clamp(0, _messages.length);
            setState(() {
              _messages.insert(insertAt, deletedMsg);
              _messageKeys.insert(insertAt, deletedKey);
              if (deletedMsg.isError) {
                _activeErrorIndex = insertAt;
              }
            });
            await _saveConversation();
          },
        ),
      ),
    );
  }

  Future<void> _retryFailedRequest() async {
    if (_isSendingMessage) return;
    _isRetryCancelled = false;
    if (_lastFailedPrompt == null) {
      final lastUser = _messages.lastWhere(
        (m) => m.isUser,
        orElse:
            () =>
                ChatMessage(text: '', isUser: true, timestamp: DateTime.now()),
      );
      if (lastUser.text.isNotEmpty) {
        _lastFailedPrompt = lastUser.text;
        _lastFailedImages = lastUser.images;
      } else {
        return;
      }
    }
    if (_retryCount >= _maxRetries) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Maximum retry attempts reached'),
            backgroundColor: Colors.red,
            duration: Duration(seconds: 3),
          ),
        );
      }
      return;
    }
    _retryCount++;

    await _sendGeminiMessageInternal(
      _lastFailedPrompt!,
      images: _lastFailedImages,
      isRetry: true,
    );
  }

  void _cancelRetry() {
    _isRetryCancelled = true;
    _cancelCurrentStream();
    if (mounted) {
      setState(() {
        _isSendingMessage = false;
        _isSendingNotifier.value = false;
        _isStreaming = false;
        _currentStreamText = '';
      });
      _showErrorBubble('⚠️ Cancelled. Please try again.', canRetry: true);
    }
  }

  Future<void> _continueIncompleteResponse() async {
    if (_lastIncompleteResponse.isEmpty) {
      final lastIncomplete = _messages.lastWhere(
        (m) => !m.isUser && m.isIncomplete && !m.isError,
        orElse:
            () =>
                ChatMessage(text: '', isUser: false, timestamp: DateTime.now()),
      );
      if (lastIncomplete.text.isNotEmpty) {
        _lastIncompleteResponse = lastIncomplete.text;
      }
    }
    if (_isContinuingResponse ||
        _isSendingMessage ||
        _lastIncompleteResponse.isEmpty) {
      return;
    }

    List<Uint8List>? carryImages;
    if (_messages.isNotEmpty) {
      final lastUser = _messages.lastWhere(
        (m) => m.isUser,
        orElse:
            () =>
                ChatMessage(text: '', isUser: true, timestamp: DateTime.now()),
      );
      if (lastUser.images != null && lastUser.images!.isNotEmpty) {
        carryImages = lastUser.images;
      }
    }

    final int requestId = ++_activeRequestId;

    setState(() {
      _isContinuingResponse = true;
      _isSendingMessage = true;
      _isSendingNotifier.value = true;
      _isStreaming = true;
      _currentThinkingProcess = '';
      _isThinkingComplete = false;
      _isThinkingPhase = false;
      _currentActivityLabel = '🧠 Thinking...';
      _hasWebSearchGrounding = false;
      _currentStreamText = '';
    });

    final String incompleteSnapshot = _lastIncompleteResponse;
    bool streamFailed = false;

    try {
      String accumulatedResponse = '';
      _streamSubscription = _streamGeminiResponse(
        "Continue the response below from exactly where it stopped. Do not repeat, paraphrase, or restart the existing text. Begin with the next new sentence and finish the response naturally.\n\nExisting incomplete response:\n$incompleteSnapshot",
        images: carryImages,
        onActivity: (label) {
          if (!mounted || requestId != _activeRequestId) return;
          setState(() {
            _hasWebSearchGrounding = !label.contains('without Search');
            _currentActivityLabel = label;
          });
        },
      ).listen(
        (chunk) {
          if (!mounted || requestId != _activeRequestId) return;
          setState(() {
            accumulatedResponse += chunk;
            _currentStreamText = _stripTopicTag(accumulatedResponse);
          });
          _scheduleAutoScroll();
        },
        cancelOnError: true,
        onError: (error) {
          streamFailed = true;
          if (!mounted || requestId != _activeRequestId) return;
          final reason = _formatFriendlyApiError(error);
          _showErrorBubble(reason);
          setState(() {
            _resetContinueState();
          });
        },
        onDone: () async {
          if (!mounted || streamFailed || requestId != _activeRequestId) return;
          String continuation = accumulatedResponse;
          final overlapLen = _findOverlapLength(
            incompleteSnapshot,
            continuation,
          );
          if (overlapLen > 0) {
            continuation = continuation.substring(overlapLen);
          }
          final continuedResponse = incompleteSnapshot + continuation;
          final bool stillIncomplete = _checkIfResponseIncomplete(
            continuedResponse,
          );

          setState(() {
            final idx = _messages.lastIndexWhere(
              (msg) => !msg.isUser && msg.text == incompleteSnapshot,
            );
            final updatedMsg = ChatMessage(
              text: continuedResponse,
              isUser: false,
              timestamp: DateTime.now(),
              thinkingProcess:
                  idx != -1 ? _messages[idx].thinkingProcess : null,
              thinkingTime: idx != -1 ? _messages[idx].thinkingTime : null,
              isIncomplete: stillIncomplete,
            );
            if (idx != -1) {
              _messages[idx] = updatedMsg;
            } else {
              _messages.add(updatedMsg);
              _messageKeys.add(GlobalKey());
            }
            _resetContinueState();
            _lastIncompleteResponse = stillIncomplete ? continuedResponse : '';
          });
          await _saveConversation();
        },
      );
    } catch (e) {
      if (!mounted || requestId != _activeRequestId) return;
      _showErrorBubble(_formatFriendlyApiError(e));
      setState(() {
        _resetContinueState();
      });
    }
  }

  int _findOverlapLength(String original, String continuation) {
    final int maxCheck = original.length < 400 ? original.length : 400;
    for (int len = maxCheck; len > 0; len--) {
      final suffix = original.substring(original.length - len);
      if (continuation.startsWith(suffix)) {
        return len;
      }
    }
    return 0;
  }

  void _resetContinueState() {
    _isContinuingResponse = false;
    _isSendingMessage = false;
    _isSendingNotifier.value = false;
    _isStreaming = false;
    _currentStreamText = '';
    _currentThinkingProcess = '';
    _isThinkingComplete = false;
    _isThinkingPhase = false;
    _currentActivityLabel = '🧠 Thinking...';
    _hasWebSearchGrounding = false;
  }

  _ParsedResponse _parseThinkingResponse(
    String fullResponse, {
    bool isFinal = false,
  }) {
    if (!_enableThinking) {
      return _ParsedResponse(thinkingProcess: '', finalResponse: fullResponse);
    }

    if (fullResponse.contains('THINKING_START')) {
      return _parseMarkedThinking(fullResponse, isFinal: isFinal);
    }

    final unmarked = _splitUnmarkedReasoning(fullResponse, isFinal: isFinal);
    if (unmarked != null) return unmarked;

    return _ParsedResponse(thinkingProcess: '', finalResponse: fullResponse);
  }

  _ParsedResponse _parseMarkedThinking(
    String fullResponse, {
    required bool isFinal,
  }) {
    const thinkingStartMarker = 'THINKING_START';
    const thinkingEndMarker = 'THINKING_END';

    final thinkingParts = <String>[];
    final visibleResponse = StringBuffer();
    var cursor = 0;

    while (cursor < fullResponse.length) {
      final start = fullResponse.indexOf(thinkingStartMarker, cursor);
      if (start == -1) {
        visibleResponse.write(fullResponse.substring(cursor));
        break;
      }

      visibleResponse.write(fullResponse.substring(cursor, start));
      final contentStart = start + thinkingStartMarker.length;
      final end = fullResponse.indexOf(thinkingEndMarker, contentStart);

      if (end == -1) {
        final unclosedContent = fullResponse.substring(contentStart).trim();
        if (unclosedContent.isNotEmpty) thinkingParts.add(unclosedContent);
        cursor = fullResponse.length;
        break;
      }

      final summary = fullResponse.substring(contentStart, end).trim();
      if (summary.isNotEmpty) thinkingParts.add(summary);
      cursor = end + thinkingEndMarker.length;
    }

    var finalText = visibleResponse.toString().trim();
    final thinkingText = thinkingParts.join('\n\n').trim();
    final finalTextWithoutTopic =
        finalText
            .replaceFirst(RegExp(r'^\s*\[TOPIC:[^\]]*\]\s*\n?'), '')
            .trim();

    if (isFinal && finalTextWithoutTopic.isEmpty && thinkingText.isNotEmpty) {
      finalText = [
        finalText,
        thinkingText,
      ].where((part) => part.trim().isNotEmpty).join('\n\n');
      return _ParsedResponse(thinkingProcess: '', finalResponse: finalText);
    }

    return _ParsedResponse(
      thinkingProcess: thinkingText,
      finalResponse: finalText,
    );
  }

  _ParsedResponse? _splitUnmarkedReasoning(
    String text, {
    required bool isFinal,
  }) {
    if (text.trim().isEmpty) return null;

    final head = text.length > 400 ? text.substring(0, 400) : text;
    final hasPlanMarkers =
        head.contains('**Plan:**') ||
        head.contains('**Pre-computation') ||
        head.contains('**Search Queries:**') ||
        head.startsWith('The user is asking') ||
        head.startsWith('The user wants') ||
        head.startsWith('Let me ') ||
        head.startsWith('I need to ');

    if (!hasPlanMarkers) return null;

    int? cut;

    final topicMatch = RegExp(
      r'(^|\n)\s*\[TOPIC:',
      multiLine: true,
    ).firstMatch(text);
    if (topicMatch != null) {
      cut = topicMatch.start;
      if (text[cut] == '\n') cut += 1;
    }

    if (cut == null) {
      final headingMatch = RegExp(r'\n#{1,4}\s').firstMatch(text);
      if (headingMatch != null) cut = headingMatch.start;
    }

    if (cut == null && isFinal) {
      final idx = text.lastIndexOf('\n\n');
      if (idx > 0 && text.length - idx > 200) cut = idx;
    }

    if (cut == null || cut <= 0) return null;

    final thinking = text.substring(0, cut).trim();
    final answer = text.substring(cut).trim();
    if (thinking.isEmpty) return null;

    if (answer.isEmpty) {
      return _ParsedResponse(thinkingProcess: thinking, finalResponse: '');
    }

    return _ParsedResponse(thinkingProcess: thinking, finalResponse: answer);
  }

  String _thinkingPhaseLabel(String thinkingTextSoFar) {
    if (_hasWebSearchGrounding) {
      return '🌐 Searching the web...';
    }
    if (thinkingTextSoFar.trim().isEmpty) {
      return '🧠 Thinking...';
    }
    return '🧠 Working through your request...';
  }

  Future<ConversationHive> _resolveCurrentConversation() async {
    if (_forceNewConversation || _activeConversationId == null) {
      final conversationId =
          '${DateTime.now().millisecondsSinceEpoch}_${_conversationBox.length}';
      final conversation =
          ConversationHive()
            ..id = conversationId
            ..lastMessageTimestamp = DateTime.now()
            ..messageCount = _messages.length
            ..modelUsed = _selectedModel;
      if (_currentTopic.isNotEmpty) {
        conversation.title = _currentTopic;
      }
      await _conversationBox.add(conversation);
      _forceNewConversation = false;
      _activeConversationId = conversationId;
      return conversation;
    }

    final existing = _conversationBox.values.firstWhere(
      (c) => c.id == _activeConversationId,
      orElse:
          () =>
              ConversationHive()
                ..id = _activeConversationId!
                ..lastMessageTimestamp = DateTime.now()
                ..messageCount = 0
                ..modelUsed = _selectedModel,
    );
    if (_currentTopic.isNotEmpty) {
      existing.title = _currentTopic;
    }
    if (!_conversationBox.values.any((c) => c.id == _activeConversationId)) {
      await _conversationBox.add(existing);
    }
    return existing;
  }

  Future<void> _saveConversation() async {
    if (!_enableHistory || _messages.isEmpty) return;
    if (_isHiveLoading ||
        !Hive.isBoxOpen('conversations') ||
        !Hive.isBoxOpen('chat_messages')) {
      return;
    }
    if (_isSavingConversation) {
      _needsResave = true;
      return;
    }
    _isSavingConversation = true;
    try {
      final currentConversation = await _resolveCurrentConversation();
      currentConversation.lastMessageTimestamp = DateTime.now();
      currentConversation.messageCount = _messages.length;
      if (_currentTopic.isNotEmpty) {
        currentConversation.title = _currentTopic;
      }
      await currentConversation.save();

      final finalConversationId = currentConversation.id;
      final snapshotMessages = List<ChatMessage>.from(_messages);

      final oldKeys =
          _chatBox.values
              .where((msg) => msg.conversationId == finalConversationId)
              .map((msg) => msg.key)
              .toList();

      final newEntries =
          snapshotMessages
              .map(
                (message) => ChatMessageHive(
                  text: message.text,
                  isUser: message.isUser,
                  timestamp: message.timestamp,
                  isError: message.isError,
                  modelUsed: _selectedModel,
                  conversationId: finalConversationId,
                  thinkingProcess: message.thinkingProcess,
                  thinkingTimeMs: message.thinkingTime?.inMilliseconds,
                  imageBytes: message.images,
                  isIncomplete: message.isIncomplete,
                ),
              )
              .toList();

      if (oldKeys.isNotEmpty) {
        await _chatBox.deleteAll(oldKeys);
      }
      if (newEntries.isNotEmpty) {
        await _chatBox.addAll(newEntries);
      }
    } catch (_) {
    } finally {
      _isSavingConversation = false;
      if (_needsResave) {
        _needsResave = false;
        await _saveConversation();
      }
    }
  }

  Future<void> _startNewChat() async {
    await _cancelCurrentStream();
    await _saveConversation();
    if (!mounted) return;
    setState(() {
      _messages.clear();
      _messageKeys.clear();
      _activeErrorIndex = null;
      _currentStreamText = '';
      _isStreaming = false;
      _selectedImages.clear();
      _updateSendButtonState();
      _currentThinkingProcess = '';
      _isThinkingComplete = false;
      _isThinkingPhase = false;
      _lastIncompleteResponse = '';
      _retryCount = 0;
      _lastFailedPrompt = null;
      _lastFailedImages = null;
      _hasPartialResponse = false;
      _partialResponseOnError = '';
      _forceNewConversation = true;
      _activeConversationId = null;
      _currentTopic = '';
      _currentVisibleTurn = 1;
      _inputExpanded = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Started a new chat'),
        backgroundColor: Colors.green,
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _loadSpecificConversation(String conversationId) async {
    if (!Hive.isBoxOpen('chat_messages') || !Hive.isBoxOpen('conversations')) {
      return;
    }
    await _cancelCurrentStream();
    await _saveConversation();
    try {
      final rawMessages =
          _chatBox.values
              .where((msg) => msg.conversationId == conversationId)
              .toList();
      final deduped = _deduplicateHiveMessages(rawMessages);
      if (!mounted) return;

      final conv = _conversationBox.values.firstWhere(
        (c) => c.id == conversationId,
        orElse: () => ConversationHive()..id = conversationId,
      );

      setState(() {
        _messages.clear();
        _messageKeys.clear();
        _activeErrorIndex = null;
        _isStreaming = false;
        _currentStreamText = '';
        for (final msg in deduped) {
          _messages.add(msg);
          _messageKeys.add(GlobalKey());
        }
        _forceNewConversation = false;
        _activeConversationId = conversationId;
        _userScrolledUp = false;
        _showScrollButton = false;
        _currentTopic = conv.title ?? '';
        _currentVisibleTurn = 1;
      });

      if (deduped.length != rawMessages.length) {
        await _saveConversation();
      }

      final lastAiMsg = _messages.lastWhere(
        (m) => !m.isUser && m.isIncomplete && !m.isError,
        orElse:
            () =>
                ChatMessage(text: '', isUser: false, timestamp: DateTime.now()),
      );
      _lastIncompleteResponse = lastAiMsg.text;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scrollController.hasClients) {
          _scrollController.jumpTo(0);
        }
      });
    } catch (_) {}
  }

  Future<void> _sendGeminiMessage() async {
    final String message = _messageController.text.trim();
    final List<Uint8List> images = List.from(_selectedImages);
    if (message.isEmpty && images.isEmpty) return;
    if (_isSendingMessage) return;

    _messageController.clear();
    if (_inputExpanded) {
      setState(() {
        _inputExpanded = false;
      });
    }

    if (mounted) {
      setState(() {
        _selectedImages.clear();
        _isSendingMessage = true;
        _isSendingNotifier.value = true;
        _updateSendButtonState();
      });
    }

    List<Uint8List>? compressedImages;
    try {
      if (images.isNotEmpty) {
        compressedImages = await _compressImages(images);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isSendingMessage = false;
          _isSendingNotifier.value = false;
        });
        _showErrorBubble(
          'Could not prepare the selected image. Please try again.',
        );
      }
      return;
    }

    await _sendGeminiMessageInternal(
      message.isEmpty ? "[Image analysis request]" : message,
      images: compressedImages,
      isRetry: false,
    );
  }

  Future<void> _sendGeminiMessageInternal(
    String prompt, {
    List<Uint8List>? images,
    required bool isRetry,
  }) async {
    if (!isRetry) {
      _retryCount = 0;
      _lastFailedPrompt = prompt;
      _lastFailedImages = images;
      _hasPartialResponse = false;
      _partialResponseOnError = '';
      _isRetryCancelled = false;
    }

    await _cancelCurrentStream();
    final int requestId = ++_activeRequestId;

    final modelObj = _availableModels.firstWhere(
      (m) => m.id == _selectedModel,
      orElse: () => _availableModels.first,
    );
    final bool searchActiveForTurn = _willUseSearchForModel(
      modelObj.id,
      modelObj.provider,
    );

    if (mounted) {
      setState(() {
        _isSendingMessage = true;
        _isSendingNotifier.value = true;
        _isStreaming = true;
        _currentThinkingProcess = '';
        _isThinkingComplete = false;
        _isThinkingPhase = false;
        _currentActivityLabel =
            searchActiveForTurn
                ? '🌐 Searching & thinking...'
                : '🧠 Thinking...';
        _hasWebSearchGrounding = false;
        _currentStreamText = '';
        _thinkingPhaseStartedAt = null;

        if (!isRetry) {
          _userScrolledUp = false;
          _showScrollButton = false;
          _messages.add(
            ChatMessage(
              text: prompt,
              isUser: true,
              timestamp: DateTime.now(),
              images: images?.isNotEmpty == true ? List.from(images!) : null,
            ),
          );
          _messageKeys.add(GlobalKey());
          _activeErrorIndex = null;
          _currentVisibleTurn = _messages.where((m) => m.isUser).length;
        }
      });
    }

    _thinkingStopwatch.reset();
    _thinkingStopwatch.start();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _inputFocusNode?.requestFocus();
    });

    _startAutoScrollTimer();

    bool streamFailed = false;

    try {
      String accumulatedResponse = '';
      _streamSubscription = _streamGeminiResponse(
        prompt,
        images: images,
        onActivity: (label) {
          if (!mounted || requestId != _activeRequestId) return;
          setState(() {
            _hasWebSearchGrounding = !label.contains('without Search');
            _currentActivityLabel = label;
          });
        },
      ).listen(
        (chunk) {
          try {
            if (!mounted || requestId != _activeRequestId) return;
            setState(() {
              accumulatedResponse += chunk;
              _partialResponseOnError = accumulatedResponse;
              _hasPartialResponse = true;

              if (_enableThinking) {
                final parsed = _parseThinkingResponse(accumulatedResponse);
                if (parsed.thinkingProcess.isNotEmpty) {
                  _currentThinkingProcess = parsed.thinkingProcess;
                  if (!_hasWebSearchGrounding) {
                    _currentActivityLabel = _thinkingPhaseLabel(
                      parsed.thinkingProcess,
                    );
                  }
                } else {
                  _currentThinkingProcess = '';
                }

                final hasThinkingStart = accumulatedResponse.contains(
                  'THINKING_START',
                );
                final hasThinkingEnd = accumulatedResponse.contains(
                  'THINKING_END',
                );
                final hasReasoningToShow = _currentThinkingProcess.isNotEmpty;

                if (hasThinkingStart && !hasThinkingEnd) {
                  _isThinkingPhase = true;
                  _thinkingPhaseStartedAt ??= DateTime.now();
                } else if (hasThinkingEnd) {
                  if (!_isThinkingComplete && _thinkingStopwatch.isRunning) {
                    _thinkingStopwatch.stop();
                  }
                  _isThinkingComplete = true;
                  _isThinkingPhase = false;
                  if (!_hasWebSearchGrounding) {
                    _currentActivityLabel = '✨ Finalizing the answer...';
                  }
                } else if (hasReasoningToShow && parsed.finalResponse.isEmpty) {
                  _isThinkingPhase = true;
                  _thinkingPhaseStartedAt ??= DateTime.now();
                } else if (parsed.finalResponse.isNotEmpty) {
                  if (!_isThinkingComplete && _thinkingStopwatch.isRunning) {
                    _thinkingStopwatch.stop();
                  }
                  _isThinkingComplete = true;
                  _isThinkingPhase = false;
                }

                _currentStreamText = _stripTopicTag(parsed.finalResponse);
              } else {
                _currentStreamText = _stripTopicTag(accumulatedResponse);
              }
            });
            _scheduleAutoScroll();
          } catch (_) {}
        },
        cancelOnError: true,
        onError: (error) async {
          streamFailed = true;
          if (!mounted || requestId != _activeRequestId) return;
          if (_isRetryCancelled) {
            setState(() {
              _resetMessageState();
              _isRetryCancelled = false;
            });
            return;
          }

          final errorText = _formatFriendlyApiError(error);
          _showErrorBubble(errorText);
          setState(() {
            _resetMessageState();
          });
        },
        onDone: () async {
          if (!mounted || streamFailed || requestId != _activeRequestId) return;

          if (accumulatedResponse.trim().isEmpty &&
              _currentStreamText.trim().isEmpty) {
            _showErrorBubble(
              '⚠️ Empty API response (HTTP 200, no text returned).\n\n'
              'The connection succeeded, but $_selectedModel emitted zero text chunks.\n'
              'Try switching models or tap Retry.',
            );
            setState(() {
              _resetMessageState();
            });
            return;
          }

          final parsedResponse = _parseThinkingResponse(
            accumulatedResponse,
            isFinal: true,
          );
          final thinkingText =
              parsedResponse.thinkingProcess.isNotEmpty
                  ? parsedResponse.thinkingProcess
                  : null;

          String finalOutput =
              parsedResponse.finalResponse.isNotEmpty
                  ? parsedResponse.finalResponse
                  : _currentStreamText;
          finalOutput = finalOutput.trim();

          final topicRegex = RegExp(r'^\s*\[TOPIC:\s*(.+?)\]\s*\n?');
          final topicMatch = topicRegex.firstMatch(finalOutput);
          if (topicMatch != null) {
            final rawTopic = topicMatch.group(1)?.trim() ?? '';
            if (rawTopic.isNotEmpty) {
              final words = rawTopic.split(RegExp(r'\s+'));
              _currentTopic = words.take(3).join(' ');
            }
            finalOutput = finalOutput.replaceFirst(topicRegex, '').trimLeft();
          } else if (_currentTopic.isEmpty) {
            final firstUser = _messages.firstWhere(
              (m) => m.isUser && m.text.trim().isNotEmpty,
              orElse:
                  () => ChatMessage(
                    text: '',
                    isUser: true,
                    timestamp: DateTime.now(),
                  ),
            );
            if (firstUser.text.isNotEmpty) {
              final words = firstUser.text.trim().split(RegExp(r'\s+'));
              _currentTopic = words.take(3).join(' ');
            }
          }

          final bool seemsIncomplete = _checkIfResponseIncomplete(finalOutput);

          setState(() {
            if (_activeErrorIndex != null &&
                _activeErrorIndex! < _messages.length &&
                _messages[_activeErrorIndex!].isError) {
              _messages.removeAt(_activeErrorIndex!);
              if (_activeErrorIndex! < _messageKeys.length) {
                _messageKeys.removeAt(_activeErrorIndex!);
              }
            }
            _activeErrorIndex = null;

            if (seemsIncomplete) {
              _lastIncompleteResponse = finalOutput;
              _messages.add(
                ChatMessage(
                  text: finalOutput,
                  isUser: false,
                  timestamp: DateTime.now(),
                  thinkingProcess: thinkingText,
                  thinkingTime:
                      thinkingText != null ? _thinkingStopwatch.elapsed : null,
                  isIncomplete: true,
                ),
              );
            } else {
              _messages.add(
                ChatMessage(
                  text: finalOutput,
                  isUser: false,
                  timestamp: DateTime.now(),
                  thinkingProcess: thinkingText,
                  thinkingTime:
                      thinkingText != null ? _thinkingStopwatch.elapsed : null,
                ),
              );
            }
            _messageKeys.add(GlobalKey());
            _resetMessageState();
            _retryCount = 0;
            _lastFailedPrompt = null;
            _lastFailedImages = null;
          });

          await _saveConversation();
          _scheduleAutoScroll();
        },
      );
    } catch (e) {
      if (!mounted || requestId != _activeRequestId) return;
      final partialText = _partialResponseOnError;
      final hasPartial = _hasPartialResponse && partialText.isNotEmpty;
      setState(() {
        if (hasPartial) {
          _messages.add(
            ChatMessage(
              text: partialText,
              isUser: false,
              timestamp: DateTime.now(),
              isIncomplete: true,
            ),
          );
          _messageKeys.add(GlobalKey());
        }
      });
      final errorText = _formatFriendlyApiError(e);
      _showErrorBubble(errorText, canRetry: _retryCount < _maxRetries);
      setState(() {
        _resetMessageState();
      });
    }
  }

  Future<List<Uint8List>> _compressImages(List<Uint8List> images) async {
    final List<Uint8List> compressed = [];
    for (var image in images) {
      ui.Codec? codec;
      ui.Image? decodedImage;
      try {
        codec = await ui.instantiateImageCodec(image, targetWidth: 1024);
        final frame = await codec.getNextFrame();
        decodedImage = frame.image;
        final byteData = await decodedImage.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (byteData != null) {
          compressed.add(byteData.buffer.asUint8List());
        } else {
          compressed.add(image);
        }
      } catch (_) {
        compressed.add(image);
      } finally {
        decodedImage?.dispose();
        codec?.dispose();
      }
    }
    return compressed;
  }

  void _resetMessageState() {
    _isSendingMessage = false;
    _isSendingNotifier.value = false;
    _isStreaming = false;
    _currentStreamText = '';
    _currentThinkingProcess = '';
    _isThinkingComplete = false;
    _isThinkingPhase = false;
    _currentActivityLabel = '🧠 Thinking...';
    _hasWebSearchGrounding = false;
    _thinkingPhaseStartedAt = null;
    _thinkingStopwatch.reset();
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
  }

  void _startAutoScrollTimer() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
  }

  void _scheduleAutoScroll() {
    if (!_enableAutoScroll || _userScrolledUp) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients || _userScrolledUp) return;
      final position = _scrollController.position;
      if (position.isScrollingNotifier.value) return;
      try {
        _scrollController.jumpTo(position.maxScrollExtent);
      } catch (_) {}
    });
  }

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    void jumpOnce() {
      if (!mounted || !_scrollController.hasClients) return;
      final max = _scrollController.position.maxScrollExtent;
      _scrollController.animateTo(
        max,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
    }

    jumpOnce();
    Future.delayed(const Duration(milliseconds: 150), jumpOnce);
    Future.delayed(const Duration(milliseconds: 350), jumpOnce);
    setState(() {
      _showScrollButton = false;
      _userScrolledUp = false;
    });
  }

  Widget _buildScrollToBottomButton() {
    if (!_showScrollButton) return const SizedBox.shrink();
    return Positioned(
      bottom: 80,
      left: 12,
      child: GestureDetector(
        onTap: _scrollToBottom,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: Colors.green,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withAlpha(100),
                blurRadius: 8,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: const Icon(
            Icons.arrow_downward,
            color: Colors.white,
            size: 20,
          ),
        ),
      ),
    );
  }

  Future<void> _loadUserProfile() async {
    if (!Hive.isBoxOpen('user_profile')) return;
    try {
      final profiles = _userProfileBox.values.toList();
      if (profiles.isNotEmpty) {
        final profile = profiles.first;
        _nameController.text = profile.name;
        _interestsController.text = profile.interests;
      }
    } catch (_) {}
  }

  Future<void> _saveUserProfile() async {
    if (!Hive.isBoxOpen('user_profile')) return;
    try {
      await _userProfileBox.clear();
      final profile =
          UserProfileHive()
            ..name = _nameController.text.trim()
            ..interests = _interestsController.text.trim()
            ..createdAt = DateTime.now()
            ..updatedAt = DateTime.now();
      await _userProfileBox.add(profile);
      _profileVersion.value = _profileVersion.value + 1;
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Profile saved successfully!'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 2),
          ),
        );
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Failed to save profile'),
            backgroundColor: Colors.red,
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Future<void> _cancelCurrentStream() async {
    _activeRequestId++;
    await _streamSubscription?.cancel();
    _streamSubscription = null;
    _thinkingStopwatch.reset();
    _currentThinkingProcess = '';
    _isThinkingComplete = false;
    _isThinkingPhase = false;
    _thinkingPhaseStartedAt = null;
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    if ((_isSendingMessage || _isStreaming) && mounted) {
      setState(() {
        _isSendingMessage = false;
        _isSendingNotifier.value = false;
        _isStreaming = false;
      });
    } else {
      _isSendingMessage = false;
      _isSendingNotifier.value = false;
      _isStreaming = false;
    }
  }

  void _stopGenerating() {
    final partial = _currentStreamText.trim();
    final partialThinking = _currentThinkingProcess.trim();
    final elapsedThinking =
        partialThinking.isNotEmpty ? _thinkingStopwatch.elapsed : null;

    _cancelCurrentStream();

    if (!mounted) return;

    setState(() {
      _isStreaming = false;
      _isSendingMessage = false;
      _isSendingNotifier.value = false;

      if (partial.isNotEmpty) {
        _lastIncompleteResponse = partial;

        _messages.add(
          ChatMessage(
            text: partial,
            isUser: false,
            timestamp: DateTime.now(),
            thinkingProcess:
                partialThinking.isNotEmpty ? partialThinking : null,
            thinkingTime: elapsedThinking,
            isIncomplete: true,
          ),
        );

        _messageKeys.add(GlobalKey());
      }

      _currentStreamText = '';
      _currentThinkingProcess = '';
      _isThinkingComplete = false;
      _isThinkingPhase = false;
    });

    _saveConversation();
  }

  Future<void> _showPlatformSelectionScreen() async {
    await _cancelCurrentStream();
    await _saveConversation();
    if (mounted) {
      setState(() {
        _showPlatformSelection = true;
        _usingGeminiAPI = false;
        _currentStreamText = '';
        _isStreaming = false;
        _selectedImages.clear();
        _updateSendButtonState();
        _currentThinkingProcess = '';
        _isThinkingComplete = false;
        _isThinkingPhase = false;
        _lastIncompleteResponse = '';
        _retryCount = 0;
        _lastFailedPrompt = null;
        _lastFailedImages = null;
        _activeErrorIndex = null;
      });
    }
  }

  void _openChatHistory() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (context) =>
                _ChatHistoryScreen(buildHistory: _buildChatHistoryScreen),
        fullscreenDialog: true,
      ),
    );
  }

  Widget _buildChatHistoryScreen(VoidCallback onRefresh) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Chat History'),
      ),
      body: SafeArea(
        child: FutureBuilder<List<ConversationHive>>(
          future: _loadUniqueConversations(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(
                child: CircularProgressIndicator(color: Colors.orange),
              );
            }
            final conversations = snapshot.data ?? const <ConversationHive>[];
            if (conversations.isEmpty) {
              return Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.history, color: Colors.grey.shade700, size: 56),
                    const SizedBox(height: 12),
                    Text(
                      'No saved chats for this model yet',
                      style: TextStyle(
                        color: Colors.grey.shade500,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              );
            }

            return ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              itemCount: conversations.length,
              itemBuilder: (context, index) {
                final conversation = conversations[index];
                final preview = _getConversationPreview(conversation.id);
                final title =
                    conversation.title?.isNotEmpty == true
                        ? conversation.title!
                        : preview;

                return Card(
                  color: Colors.grey.shade900,
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    leading: const CircleAvatar(
                      backgroundColor: Colors.blueGrey,
                      radius: 17,
                      child: Icon(
                        Icons.chat_bubble_outline,
                        color: Colors.white,
                        size: 16,
                      ),
                    ),
                    title: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '${conversation.messageCount} messages • ${DateFormat('MMM d, HH:mm').format(conversation.lastMessageTimestamp)}',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(
                            Icons.delete_outline,
                            color: Colors.redAccent,
                            size: 18,
                          ),
                          onPressed: () async {
                            final deleted = await _deleteConversation(
                              conversation.id,
                            );
                            if (deleted) {
                              onRefresh();
                            }
                          },
                        ),
                        const Icon(
                          Icons.arrow_forward_ios,
                          color: Colors.white38,
                          size: 14,
                        ),
                      ],
                    ),
                    onTap: () async {
                      Navigator.of(context).pop();
                      await _loadSpecificConversation(conversation.id);
                    },
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Future<List<ConversationHive>> _loadUniqueConversations() async {
    if (!Hive.isBoxOpen('conversations')) return const <ConversationHive>[];
    final allConversations =
        _conversationBox.values
            .where((c) => c.modelUsed == _selectedModel)
            .toList()
          ..sort(
            (a, b) => b.lastMessageTimestamp.compareTo(a.lastMessageTimestamp),
          );

    final uniqueById = <String, ConversationHive>{};
    for (final conv in allConversations) {
      uniqueById.putIfAbsent(conv.id, () => conv);
    }

    return uniqueById.values.toList()..sort(
      (a, b) => b.lastMessageTimestamp.compareTo(a.lastMessageTimestamp),
    );
  }

  void _showSettings() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.black,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder:
          (context) => StatefulBuilder(
            builder: (context, sheetSetState) {
              return SafeArea(
                child: Container(
                  padding: const EdgeInsets.all(20),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '⚙️ Settings',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 20),

                        _buildSettingsSection(
                          title: '🎯 Model & Thinking',
                          children: [
                            ListTile(
                              title: const Text(
                                'Model',
                                style: TextStyle(color: Colors.white),
                              ),
                              subtitle: Text(
                                _availableModels
                                    .firstWhere(
                                      (m) => m.id == _selectedModel,
                                      orElse: () => _availableModels.first,
                                    )
                                    .name,
                                style: const TextStyle(color: Colors.orange),
                              ),
                              trailing: const Icon(
                                Icons.arrow_forward_ios,
                                color: Colors.white54,
                                size: 16,
                              ),
                              onTap: () => Navigator.pop(context),
                            ),
                            SwitchListTile(
                              title: const Text(
                                '🧠 Thinking Mode',
                                style: TextStyle(color: Colors.white),
                              ),
                              subtitle: const Text(
                                'Show step-by-step reasoning',
                                style: TextStyle(color: Colors.white54),
                              ),
                              value: _enableThinking,
                              activeTrackColor: Colors.orange,
                              onChanged: (value) {
                                sheetSetState(() => _enableThinking = value);
                                if (mounted) {
                                  setState(() => _enableThinking = value);
                                }
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        _buildSettingsSection(
                          title: '🌡️ Temperature Presets',
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              child: Column(
                                children: [
                                  Row(
                                    children: [
                                      const Text(
                                        '🎯 Precise',
                                        style: TextStyle(
                                          color: Colors.white54,
                                          fontSize: 12,
                                        ),
                                      ),
                                      const Spacer(),
                                      Text(
                                        _temperature.toStringAsFixed(1),
                                        style: const TextStyle(
                                          color: Colors.orange,
                                          fontSize: 14,
                                        ),
                                      ),
                                      const Text(
                                        ' 🎨 Creative',
                                        style: TextStyle(
                                          color: Colors.white54,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Slider(
                                    value: _temperature,
                                    min: 0.0,
                                    max: 1.0,
                                    divisions: 10,
                                    activeColor: Colors.orange,
                                    inactiveColor: Colors.grey.shade700,
                                    onChanged: (value) {
                                      sheetSetState(() => _temperature = value);
                                      if (mounted) {
                                        setState(() => _temperature = value);
                                      }
                                    },
                                  ),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceEvenly,
                                    children: [
                                      _buildPresetChip(
                                        'Precise',
                                        0.1,
                                        sheetSetState,
                                      ),
                                      _buildPresetChip(
                                        'Balanced',
                                        0.5,
                                        sheetSetState,
                                      ),
                                      _buildPresetChip(
                                        'Creative',
                                        0.8,
                                        sheetSetState,
                                      ),
                                      _buildPresetChip(
                                        'Wild',
                                        1.0,
                                        sheetSetState,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        _buildSettingsSection(
                          title: '🌐 Accuracy & Search',
                          children: [
                            SwitchListTile(
                              title: const Text(
                                'Always Search for Accuracy',
                                style: TextStyle(color: Colors.white),
                              ),
                              subtitle: const Text(
                                'Live search on Gemini 2.5 Flash-Lite, Robotics ER 2 & Groq.',
                                style: TextStyle(color: Colors.white54),
                              ),
                              value: _alwaysSearchForAccuracy,
                              activeTrackColor: Colors.green,
                              onChanged: (value) {
                                sheetSetState(
                                  () => _alwaysSearchForAccuracy = value,
                                );
                                if (mounted) {
                                  setState(
                                    () => _alwaysSearchForAccuracy = value,
                                  );
                                }
                              },
                            ),
                            SwitchListTile(
                              title: const Text(
                                'Search on Gemini 3 & 4 (Paid Tier)',
                                style: TextStyle(color: Colors.white),
                              ),
                              subtitle: const Text(
                                'Keep OFF on Free Tier so 3.x & 4 models work without 429.',
                                style: TextStyle(color: Colors.white54),
                              ),
                              value: _paidTierSearchForNewModels,
                              activeTrackColor: Colors.orange,
                              onChanged: (value) {
                                sheetSetState(
                                  () => _paidTierSearchForNewModels = value,
                                );
                                if (mounted) {
                                  setState(
                                    () => _paidTierSearchForNewModels = value,
                                  );
                                }
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        _buildSettingsSection(
                          title: 'Context Settings',
                          children: [
                            ListTile(
                              title: const Text(
                                'Context Window Size',
                                style: TextStyle(color: Colors.white),
                              ),
                              subtitle: Text(
                                '$_maxContextMessages messages sent to the AI',
                                style: const TextStyle(color: Colors.white54),
                              ),
                              trailing: SizedBox(
                                width: 150,
                                child: Slider(
                                  value: _maxContextMessages.toDouble(),
                                  min: 5,
                                  max: 100,
                                  divisions: 19,
                                  activeColor: Colors.green,
                                  inactiveColor: Colors.grey.shade700,
                                  onChanged: (value) {
                                    sheetSetState(
                                      () => _maxContextMessages = value.toInt(),
                                    );
                                    if (mounted) {
                                      setState(
                                        () =>
                                            _maxContextMessages = value.toInt(),
                                      );
                                    }
                                  },
                                ),
                              ),
                            ),
                            SwitchListTile(
                              title: const Text(
                                '🗑️ Show Delete Button',
                                style: TextStyle(color: Colors.white),
                              ),
                              subtitle: const Text(
                                'Allow deleting individual messages or errors',
                                style: TextStyle(color: Colors.white54),
                              ),
                              value: _enableDeleteMessages,
                              activeTrackColor: Colors.green,
                              onChanged: (value) {
                                sheetSetState(
                                  () => _enableDeleteMessages = value,
                                );
                                if (mounted) {
                                  setState(() => _enableDeleteMessages = value);
                                }
                              },
                            ),
                            SwitchListTile(
                              title: const Text(
                                '🚩 Show Report Button',
                                style: TextStyle(color: Colors.white),
                              ),
                              subtitle: const Text(
                                'Allow reporting AI responses',
                                style: TextStyle(color: Colors.white54),
                              ),
                              value: _enableReporting,
                              activeTrackColor: Colors.green,
                              onChanged: (value) {
                                sheetSetState(() => _enableReporting = value);
                                if (mounted) {
                                  setState(() => _enableReporting = value);
                                }
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton(
                                onPressed: () => Navigator.pop(context),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.grey.shade900,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: const Text(
                                  'Close',
                                  style: TextStyle(color: Colors.white),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
    );
  }

  Widget _buildPresetChip(
    String label,
    double value,
    void Function(void Function()) sheetSetState,
  ) {
    final isActive = (_temperature - value).abs() < 0.05;
    return GestureDetector(
      onTap: () {
        sheetSetState(() => _temperature = value);
        if (mounted) setState(() => _temperature = value);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: isActive ? Colors.orange.withAlpha(50) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isActive ? Colors.orange : Colors.grey.shade700,
            width: isActive ? 2 : 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isActive ? Colors.orange : Colors.white54,
            fontSize: 11,
            fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  Widget _buildSettingsSection({
    required String title,
    required List<Widget> children,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 16,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: Colors.grey.shade900,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(children: children),
        ),
      ],
    );
  }

  void _showProfileDialog() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => _buildUserProfileScreen(),
        fullscreenDialog: true,
      ),
    );
  }

  Future<void> _loadUrl(String url) async {
    await _cancelCurrentStream();
    if (url == 'gemini://api') {
      if (!_geminiInitialized || _geminiApiKey != 'proxy') {
        _showApiErrorDialog();
        return;
      }
      if (mounted) {
        setState(() {
          _showPlatformSelection = false;
          _usingGeminiAPI = true;
          _selectedImages.clear();
          _currentThinkingProcess = '';
          _isThinkingComplete = false;
          _isThinkingPhase = false;
          _lastIncompleteResponse = '';
          _retryCount = 0;
          _lastFailedPrompt = null;
          _lastFailedImages = null;
          _activeErrorIndex = null;
          _updateSendButtonState();
        });
      }
    } else {
      if (mounted) {
        setState(() {
          _showPlatformSelection = false;
          _usingGeminiAPI = false;
          _currentStreamText = '';
          _selectedImages.clear();
          _currentThinkingProcess = '';
          _isThinkingComplete = false;
          _isThinkingPhase = false;
          _lastIncompleteResponse = '';
          _isLoading = _isMobile;
          _updateSendButtonState();
        });
      }
      if (_isMobile) {
        await _controller.loadRequest(Uri.parse(url));
      }
    }
  }

  void _showApiErrorDialog() {
    showDialog(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Gemini API Not Available'),
            content: const Text(
              'The Gemini API proxy is not available. Please check your internet connection or try again later.',
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  _showPlatformSelectionScreen();
                },
                child: const Text('OK'),
              ),
            ],
          ),
    );
  }

  Widget _buildUserProfileScreen() {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Your Profile'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          TextButton(
            onPressed: _saveUserProfile,
            child: const Text(
              'Save',
              style: TextStyle(color: Colors.orange, fontSize: 16),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Personalize Your AI Experience',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Help me get to know you better!',
                style: TextStyle(fontSize: 14, color: Colors.grey),
              ),
              const SizedBox(height: 30),
              const Text(
                'Your Name',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _nameController,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'What should I call you?',
                  hintStyle: const TextStyle(color: Colors.grey),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Colors.grey.shade700),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Colors.orange),
                  ),
                  filled: true,
                  fillColor: Colors.grey.shade900,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'Your Interests',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _interestsController,
                style: const TextStyle(color: Colors.white),
                maxLines: null,
                keyboardType: TextInputType.multiline,
                decoration: InputDecoration(
                  hintText: 'What topics are you interested in?',
                  hintStyle: const TextStyle(color: Colors.grey, fontSize: 13),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Colors.grey.shade700),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Colors.orange),
                  ),
                  filled: true,
                  fillColor: Colors.grey.shade900,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                ),
              ),
              const SizedBox(height: 50),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.grey.shade900,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.lightGreen.withAlpha(100)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.info, color: Colors.orange, size: 20),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'This information is stored locally on your device. It is never sent to any external servers.',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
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

  void _initializeWebView() {
    if (kIsWeb) {
      _controller = WebViewController();
      return;
    }

    late final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }

    final WebViewController controller =
        WebViewController.fromPlatformCreationParams(params);

    controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    controller.setBackgroundColor(const Color(0x00000000));

    controller.setNavigationDelegate(
      NavigationDelegate(
        onProgress: (int progress) {
          if (mounted) setState(() => _isLoading = progress < 100);
        },
        onPageStarted: (String url) {
          if (mounted) setState(() => _isLoading = true);
        },
        onPageFinished: (String url) {
          if (mounted) setState(() => _isLoading = false);
          _applyAccuracySettings(url);
        },
        onWebResourceError: (WebResourceError error) {
          if (mounted) setState(() => _isLoading = false);
        },
        onNavigationRequest: (NavigationRequest request) {
          return _shouldStayInWebView(request.url)
              ? NavigationDecision.navigate
              : NavigationDecision.prevent;
        },
      ),
    );

    if (controller.platform is AndroidWebViewController) {
      (controller.platform as AndroidWebViewController)
          .setMediaPlaybackRequiresUserGesture(false);
    }

    _controller = controller;
    _setUserAgent();
  }

  bool _shouldStayInWebView(String url) {
    try {
      final uri = Uri.parse(url);
      final host = uri.host.toLowerCase();
      const allowed = <String>[
        'chat.openai.com',
        'chatgpt.com',
        'gemini.google.com',
        'claude.ai',
        'chat.deepseek.com',
        'blackbox.ai',
        'google.com',
        'accounts.google.com',
        'appleid.apple.com',
        'login.microsoftonline.com',
        'openai.com',
        'anthropic.com',
        'deepseek.com',
      ];
      return allowed.any(
        (domain) => host == domain || host.endsWith('.$domain'),
      );
    } catch (_) {
      return true;
    }
  }

  void _applyAccuracySettings(String url) {
    if (kIsWeb) return;
    const jsCode = """
    (function() {
      function setAccuracySettings() {
        if (!document.body) return;
        if (document.body.style.backgroundColor !== 'rgb(0, 0, 0)') {
          document.body.style.backgroundColor = '#000000';
        }
        if (document.body.style.color !== 'rgb(255, 255, 255)') {
          document.body.style.color = '#ffffff';
        }
      }
      setAccuracySettings();
      if (!window.__accuracyObserverInstalled && document.body) {
        window.__accuracyObserverInstalled = true;
        const observer = new MutationObserver(setAccuracySettings);
        observer.observe(document.body, {
          attributes: true,
          attributeFilter: ['style'],
        });
      }
    })();
  """;
    try {
      _controller.runJavaScript(jsCode);
    } catch (_) {}
  }

  void _setUserAgent() async {
    if (kIsWeb) return;
    const desktopUserAgent =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';
    try {
      await _controller.setUserAgent(desktopUserAgent);
    } catch (_) {}
  }

  Widget _buildPlatformSelection() {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Choose AI Platform'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: _showSettings,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(16.0),
              child: Text(
                'Select an AI Platform',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.all(16),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 16,
                  mainAxisSpacing: 16,
                  childAspectRatio: 1.2,
                ),
                itemCount: _aiPlatforms.length,
                itemBuilder: (context, index) {
                  final platform = _aiPlatforms[index];
                  return Card(
                    color: Colors.grey.shade900,
                    elevation: 4,
                    child: InkWell(
                      onTap: () => _loadUrl(platform.url),
                      borderRadius: BorderRadius.circular(12),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(platform.icon, size: 40, color: platform.color),
                          const SizedBox(height: 8),
                          Text(
                            platform.name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          if (platform.name == 'Gemini API')
                            const Padding(
                              padding: EdgeInsets.only(top: 4.0),
                              child: Text(
                                'API Mode',
                                style: TextStyle(
                                  color: Colors.orange,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                          if (platform.name == 'Gemini Web')
                            const Padding(
                              padding: EdgeInsets.only(top: 4.0),
                              child: Text(
                                'Web Version',
                                style: TextStyle(
                                  color: Colors.blue,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            _buildBannerAd(),
          ],
        ),
      ),
    );
  }

  Widget _webCentered(Widget child) {
    if (!kIsWeb) return child;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: child,
      ),
    );
  }

  Future<void> _showJumpToTurnDialog() async {
    final controller = TextEditingController();
    final userTurns = <int, String>{};
    int turn = 0;
    for (final m in _messages) {
      if (m.isUser) {
        turn++;
        final preview =
            m.text.trim().length > 40
                ? '${m.text.trim().substring(0, 40)}...'
                : m.text.trim();
        userTurns[turn] = preview;
      }
    }

    if (userTurns.isEmpty) {
      controller.dispose();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No turns yet'),
          backgroundColor: Colors.blueGrey,
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    final result = await showDialog<int>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, dialogSetState) {
            final query = controller.text.trim();
            final filtered = <int, String>{};
            if (query.isEmpty) {
              filtered.addAll(userTurns);
            } else {
              for (final entry in userTurns.entries) {
                if (entry.key.toString().startsWith(query) ||
                    entry.value.toLowerCase().contains(query.toLowerCase())) {
                  filtered[entry.key] = entry.value;
                }
              }
            }

            return AlertDialog(
              backgroundColor: Colors.grey.shade900,
              title: const Text(
                'Jump to turn',
                style: TextStyle(color: Colors.white),
              ),
              content: SizedBox(
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: controller,
                      autofocus: true,
                      style: const TextStyle(color: Colors.white),
                      decoration: const InputDecoration(
                        hintText: 'Type a number or keyword...',
                        hintStyle: TextStyle(color: Colors.white54),
                        enabledBorder: UnderlineInputBorder(
                          borderSide: BorderSide(color: Colors.white24),
                        ),
                        focusedBorder: UnderlineInputBorder(
                          borderSide: BorderSide(color: Colors.orange),
                        ),
                      ),
                      onChanged: (_) => dialogSetState(() {}),
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child:
                          filtered.isEmpty
                              ? const Padding(
                                padding: EdgeInsets.all(8.0),
                                child: Text(
                                  'No matching turns',
                                  style: TextStyle(color: Colors.white54),
                                ),
                              )
                              : ListView.builder(
                                shrinkWrap: true,
                                itemCount: filtered.length,
                                itemBuilder: (context, index) {
                                  final entry = filtered.entries.elementAt(
                                    index,
                                  );
                                  return ListTile(
                                    dense: true,
                                    leading: CircleAvatar(
                                      radius: 14,
                                      backgroundColor: Colors.lightBlue,
                                      child: Text(
                                        '${entry.key}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    title: Text(
                                      entry.value,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                      ),
                                    ),
                                    onTap:
                                        () => Navigator.pop(context, entry.key),
                                  );
                                },
                              ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(color: Colors.white70),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    Future.delayed(const Duration(milliseconds: 300), controller.dispose);

    if (!mounted || result == null) return;
    await _jumpToTurn(result);
  }

  Future<void> _jumpToTurn(int turnNumber) async {
    if (turnNumber < 1 || _messages.isEmpty) return;

    var targetIndex = -1;
    var seen = 0;
    for (var i = 0; i < _messages.length; i++) {
      if (!_messages[i].isUser) continue;
      seen++;
      if (seen == turnNumber) {
        targetIndex = i;
        break;
      }
    }
    if (targetIndex < 0 || !_scrollController.hasClients) return;

    _userScrolledUp = false;
    _showScrollButton = false;

    final measuredHeights = <int, double>{};
    var measuredTotal = 0.0;
    for (var i = 0; i < _messageKeys.length && i < _messages.length; i++) {
      final ctx = _messageKeys[i].currentContext;
      final renderObject = ctx?.findRenderObject();
      if (renderObject is RenderBox && renderObject.hasSize) {
        final height = renderObject.size.height;
        if (height > 0) {
          measuredHeights[i] = height;
          measuredTotal += height;
        }
      }
    }
    final averageHeight =
        measuredHeights.isEmpty
            ? 150.0
            : measuredTotal / measuredHeights.length;
    var estimatedOffset = 0.0;
    for (var i = 0; i < targetIndex; i++) {
      estimatedOffset += measuredHeights[i] ?? averageHeight;
    }

    final maxExtent = _scrollController.position.maxScrollExtent;
    final firstOffset = estimatedOffset.clamp(0.0, maxExtent).toDouble();
    await _scrollController.animateTo(
      firstOffset,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );

    for (var attempt = 0; attempt < 4; attempt++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final ctx =
          targetIndex < _messageKeys.length
              ? _messageKeys[targetIndex].currentContext
              : null;
      if (ctx != null) {
        if (!ctx.mounted) return;
        await Scrollable.ensureVisible(
          ctx,
          alignment: 0.02,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
        if (mounted) setState(() => _currentVisibleTurn = turnNumber);
        return;
      }

      if (!_scrollController.hasClients) return;
      int? firstBuiltIndex;
      int? lastBuiltIndex;
      for (var i = 0; i < _messageKeys.length; i++) {
        if (_messageKeys[i].currentContext == null) continue;
        firstBuiltIndex ??= i;
        lastBuiltIndex = i;
      }

      var nextOffset = _scrollController.position.pixels;
      if (firstBuiltIndex != null && lastBuiltIndex != null) {
        if (targetIndex < firstBuiltIndex) {
          nextOffset -= averageHeight * (firstBuiltIndex - targetIndex);
        } else if (targetIndex > lastBuiltIndex) {
          nextOffset += averageHeight * (targetIndex - lastBuiltIndex);
        } else {
          await WidgetsBinding.instance.endOfFrame;
          continue;
        }
      } else {
        nextOffset = firstOffset + averageHeight * (attempt + 1);
      }
      nextOffset =
          nextOffset
              .clamp(0.0, _scrollController.position.maxScrollExtent)
              .toDouble();
      await _scrollController.animateTo(
        nextOffset,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
      );
    }

    if (mounted) setState(() => _currentVisibleTurn = turnNumber);
  }

  Widget _buildHeaderChip({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color.withAlpha(20),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color, width: 1),
        ),
        child: Row(
          children: [
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeaderStrip() {
    final modelName =
        _availableModels
            .firstWhere(
              (m) => m.id == _selectedModel,
              orElse: () => _availableModels.first,
            )
            .name;
    final topicLabel = _topicForTurn(_currentVisibleTurn);

    final chips = <Widget>[
      _buildHeaderChip(
        icon: Icons.model_training,
        label: modelName,
        color: Colors.orange,
        onTap: () {},
      ),
      _buildHeaderChip(
        icon: Icons.topic_outlined,
        label: topicLabel,
        color: Colors.amberAccent,
        onTap: _showJumpToTurnDialog,
      ),
      _buildHeaderChip(
        icon: _enableThinking ? Icons.psychology : Icons.flash_on,
        label: _enableThinking ? 'Thinking' : 'Fast',
        color: _enableThinking ? Colors.deepOrange : Colors.blue,
        onTap: () {
          setState(() => _enableThinking = !_enableThinking);
        },
      ),
      _buildHeaderChip(
        icon: Icons.thermostat,
        label: 'T:${_temperature.toStringAsFixed(1)}',
        color: Colors.lightBlue,
        onTap: _showSettings,
      ),
      _buildHeaderChip(
        icon: Icons.memory,
        label: 'Ctx:$_maxContextMessages',
        color: Colors.green,
        onTap: _showSettings,
      ),
      _buildHeaderChip(
        icon: Icons.add_comment_outlined,
        label: 'New',
        color: Colors.greenAccent,
        onTap: _startNewChat,
      ),
      _buildHeaderChip(
        icon: Icons.search,
        label: 'Jump',
        color: Colors.tealAccent,
        onTap: _showJumpToTurnDialog,
      ),
      _buildHeaderChip(
        icon: Icons.history,
        label: 'History',
        color: Colors.purpleAccent,
        onTap: _openChatHistory,
      ),
      _buildHeaderChip(
        icon: Icons.settings,
        label: 'Settings',
        color: Colors.brown,
        onTap: _showSettings,
      ),
      _buildHeaderChip(
        icon: Icons.person,
        label: 'Profile',
        color: Colors.lightGreen,
        onTap: _showProfileDialog,
      ),
    ];

    final rotated = <Widget>[];
    for (int i = 0; i < chips.length; i++) {
      rotated.add(chips[(_headerRotation + i) % chips.length]);
    }

    return Container(
      height: 34,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
      color: Colors.grey.shade900,
      child: ListView(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        children: rotated,
      ),
    );
  }

  Future<void> _confirmClearCurrentChat() async {
    if (_messages.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Clear this chat?'),
            content: const Text(
              'This clears the current conversation only. Other saved chats remain untouched.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Clear', style: TextStyle(color: Colors.red)),
              ),
            ],
          ),
    );
    if (confirmed != true) return;
    await _startNewChat();
  }

  Widget _buildGeminiAPIChat() {
    final currentModel = _availableModels.firstWhere(
      (m) => m.id == _selectedModel,
      orElse: () => _availableModels.first,
    );
    final bool liveSearchActive = _willUseSearchForModel(
      currentModel.id,
      currentModel.provider,
    );

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Gemini AI (API Mode)'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: _showPlatformSelectionScreen,
        ),
        actions: [
          if (_isStreaming)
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
          PopupMenuButton<String>(
            icon: const Icon(Icons.model_training, color: Colors.orange),
            tooltip: 'Change Model',
            itemBuilder: (context) {
              return [
                PopupMenuItem<String>(
                  value: 'header',
                  enabled: false,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 4,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'CURRENTLY ACTIVE:',
                          style: TextStyle(
                            color: Colors.lightGreenAccent,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          currentModel.name,
                          style: const TextStyle(
                            color: Colors.green,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          currentModel.description,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const PopupMenuDivider(),
                ..._availableModels.map((model) {
                  final isActive = _selectedModel == model.id;
                  return PopupMenuItem<String>(
                    value: model.id,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: BoxDecoration(
                        color:
                            isActive
                                ? Colors.orange.withAlpha(50)
                                : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isActive
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            color: isActive ? Colors.white : Colors.blue,
                            size: 16,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        model.name,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color:
                                              isActive
                                                  ? Colors.white
                                                  : Colors.green,
                                          fontSize: 14,
                                          fontWeight:
                                              isActive
                                                  ? FontWeight.bold
                                                  : FontWeight.normal,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    if (model.isRecommended)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.orange,
                                          borderRadius: BorderRadius.circular(
                                            3,
                                          ),
                                        ),
                                        child: const Text(
                                          'BEST',
                                          style: TextStyle(
                                            fontSize: 8,
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                Text(
                                  model.description,
                                  style: TextStyle(
                                    color:
                                        isActive
                                            ? Colors.white70
                                            : Colors.green,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
                const PopupMenuDivider(),
                const PopupMenuItem<String>(
                  value: 'newchat',
                  child: ListTile(
                    leading: Icon(
                      Icons.add_comment_outlined,
                      color: Colors.white,
                    ),
                    title: Text(
                      'New Chat',
                      style: TextStyle(color: Colors.greenAccent),
                    ),
                  ),
                ),
                const PopupMenuItem<String>(
                  value: 'jump',
                  child: ListTile(
                    leading: Icon(Icons.search, color: Colors.white),
                    title: Text(
                      'Jump to turn',
                      style: TextStyle(color: Colors.tealAccent),
                    ),
                  ),
                ),
                const PopupMenuItem<String>(
                  value: 'history',
                  child: ListTile(
                    leading: Icon(Icons.history, color: Colors.white),
                    title: Text(
                      'Chat History',
                      style: TextStyle(color: Colors.blueAccent),
                    ),
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem<String>(
                  value: 'settings',
                  child: ListTile(
                    leading: Icon(Icons.settings, color: Colors.white),
                    title: Text(
                      'Settings',
                      style: TextStyle(color: Colors.brown),
                    ),
                  ),
                ),
                const PopupMenuItem<String>(
                  value: 'profile',
                  child: ListTile(
                    leading: Icon(Icons.person, color: Colors.white),
                    title: Text(
                      'Edit Profile',
                      style: TextStyle(color: Colors.green),
                    ),
                  ),
                ),
              ];
            },
            onSelected: (value) {
              if (value == 'settings') {
                _showSettings();
              } else if (value == 'profile') {
                _showProfileDialog();
              } else if (value == 'clear') {
                _confirmClearCurrentChat();
              } else if (value == 'newchat') {
                _startNewChat();
              } else if (value == 'jump') {
                _showJumpToTurnDialog();
              } else if (value == 'history') {
                _openChatHistory();
              } else if (_availableModels.any((m) => m.id == value)) {
                _changeModel(value);
              }
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Row(
          children: [
            if (kIsWeb)
              Container(
                width: 280,
                color: Colors.grey.shade900,
                child: Column(
                  children: [
                    const SizedBox(height: 24),
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 12),
                      height: 250,
                      decoration: BoxDecoration(
                        color: Colors.black,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.blueAccent.withValues(alpha: 0.4),
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: const AdsenseWidget(
                          adClient: 'ca-pub-1472609237394607',
                          adSlot: '1318293971',
                          adFormat: 'auto',
                          fullWidthResponsive: true,
                          width: 280,
                          height: 250,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'Support ArinaCave',
                      style: TextStyle(color: Colors.white38, fontSize: 12),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: GestureDetector(
                onTap: () => FocusScope.of(context).unfocus(),
                child: Stack(
                  children: [
                    _webCentered(
                      Column(
                        children: [
                          _buildHeaderStrip(),
                          Expanded(
                            child:
                                _messages.isEmpty &&
                                        _currentStreamText.isEmpty &&
                                        !_isStreaming
                                    ? Center(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          const Icon(
                                            Icons.auto_awesome,
                                            size: 64,
                                            color: Colors.orange,
                                          ),
                                          const SizedBox(height: 16),
                                          Text(
                                            'Welcome to ${currentModel.name}',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 20,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            'Smart Context: ${_enableSmartContext ? "ON" : "OFF"} | Window: $_maxContextMessages msgs',
                                            style: const TextStyle(
                                              color: Colors.green,
                                              fontSize: 12,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'Live Search: ${liveSearchActive ? "ON" : "OFF (Free Tier)"} | Streaming: ${_enableStreaming ? "Enabled" : "Disabled"}',
                                            style: TextStyle(
                                              color:
                                                  liveSearchActive
                                                      ? Colors.tealAccent
                                                      : Colors.orangeAccent,
                                              fontSize: 12,
                                            ),
                                          ),
                                          const SizedBox(height: 16),
                                          ValueListenableBuilder<int>(
                                            valueListenable: _profileVersion,
                                            builder: (context, _, __) {
                                              if (!Hive.isBoxOpen(
                                                    'user_profile',
                                                  ) ||
                                                  _userProfileBox
                                                      .values
                                                      .isEmpty) {
                                                return GestureDetector(
                                                  onTap: _showProfileDialog,
                                                  child: Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 16,
                                                          vertical: 8,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: Colors.green
                                                          .withAlpha(30),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            20,
                                                          ),
                                                      border: Border.all(
                                                        color: Colors.green,
                                                      ),
                                                    ),
                                                    child: const Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                          Icons.person_add,
                                                          color: Colors.green,
                                                          size: 16,
                                                        ),
                                                        SizedBox(width: 8),
                                                        Text(
                                                          'Set up your profile',
                                                          style: TextStyle(
                                                            color: Colors.green,
                                                            fontSize: 12,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                );
                                              }
                                              return const SizedBox.shrink();
                                            },
                                          ),
                                        ],
                                      ),
                                    )
                                    : ListView.builder(
                                      controller: _scrollController,
                                      physics: const BouncingScrollPhysics(),
                                      padding: const EdgeInsets.only(
                                        top: 4,
                                        bottom: 100,
                                        left: 2,
                                        right: 2,
                                      ),
                                      itemCount:
                                          _messages.length +
                                          (_currentStreamText.isNotEmpty ||
                                                  _isThinkingPhase ||
                                                  (_isStreaming &&
                                                      _messages.isNotEmpty)
                                              ? 1
                                              : 0),
                                      itemBuilder: (context, index) {
                                        if (index < _messages.length) {
                                          int turnNumber = 0;
                                          for (int i = 0; i <= index; i++) {
                                            if (_messages[i].isUser) {
                                              turnNumber++;
                                            }
                                          }
                                          String? promptForThisMsg;
                                          if (!_messages[index].isUser) {
                                            for (
                                              int k = index - 1;
                                              k >= 0;
                                              k--
                                            ) {
                                              if (_messages[k].isUser) {
                                                promptForThisMsg =
                                                    _messages[k].text;
                                                break;
                                              }
                                            }
                                          }

                                          final msg = _messages[index];
                                          return ChatBubbleWithThinking(
                                            key:
                                                index < _messageKeys.length
                                                    ? _messageKeys[index]
                                                    : null,
                                            message: msg,
                                            enableAutoScroll: _enableAutoScroll,
                                            turnNumber:
                                                msg.isUser ? turnNumber : 0,
                                            originalPrompt: promptForThisMsg,
                                            modelName: currentModel.name,
                                            showReportButton: _enableReporting,
                                            showDeleteButton:
                                                _enableDeleteMessages &&
                                                !_isStreaming &&
                                                !_isSendingMessage,
                                            onDeletePressed:
                                                () => _deleteMessageAt(index),
                                            onContinuePressed:
                                                msg.isIncomplete
                                                    ? _continueIncompleteResponse
                                                    : null,
                                            onRetryPressed: msg.canRetry
                                              ? _retryFailedRequest
                                              : null,
                                            onCancelPressed: _cancelRetry,
                                          );
                                        } else {
                                          return Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (_isStreaming)
                                                Container(
                                                  margin:
                                                      const EdgeInsets.symmetric(
                                                        vertical: 8,
                                                        horizontal: 4,
                                                      ),
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 14,
                                                        vertical: 12,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: Colors.grey.shade900,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          12,
                                                        ),
                                                    border: Border.all(
                                                      color: Colors.purpleAccent
                                                          .withAlpha(60),
                                                    ),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                        _currentActivityLabel
                                                                .contains('web')
                                                            ? Icons.language
                                                            : Icons.psychology,
                                                        color:
                                                            Colors.purpleAccent,
                                                        size: 18,
                                                      ),
                                                      const SizedBox(width: 10),
                                                      Flexible(
                                                        child: Text(
                                                          _currentActivityLabel,
                                                          style: const TextStyle(
                                                            color:
                                                                Colors.white70,
                                                            fontSize: 13,
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 10),
                                                      const SizedBox(
                                                        width: 14,
                                                        height: 14,
                                                        child: CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                          valueColor:
                                                              AlwaysStoppedAnimation<
                                                                Color
                                                              >(
                                                                Colors
                                                                    .purpleAccent,
                                                              ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              if (_currentStreamText.isNotEmpty)
                                                ChatBubbleWithThinking(
                                                  message: ChatMessage(
                                                    text: _currentStreamText,
                                                    isUser: false,
                                                    timestamp: DateTime.now(),
                                                    isLoading: _isStreaming,
                                                  ),
                                                  enableAutoScroll:
                                                      _enableAutoScroll,
                                                  turnNumber: 0,
                                                  modelName: currentModel.name,
                                                  onContinuePressed: null,
                                                  onRetryPressed: null,
                                                  onCancelPressed: _cancelRetry,
                                                ),
                                            ],
                                          );
                                        }
                                      },
                                    ),
                          ),
                          _buildBannerAd(),
                          if (_selectedImages.isNotEmpty)
                            Container(
                              height: 80,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              color: Colors.grey.shade900,
                              child: ListView.builder(
                                scrollDirection: Axis.horizontal,
                                itemCount: _selectedImages.length,
                                itemBuilder: (context, index) {
                                  return Stack(
                                    children: [
                                      Container(
                                        width: 70,
                                        height: 70,
                                        margin: const EdgeInsets.only(right: 6),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                          image: DecorationImage(
                                            image: MemoryImage(
                                              _selectedImages[index],
                                            ),
                                            fit: BoxFit.cover,
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        top: 0,
                                        right: 0,
                                        child: GestureDetector(
                                          onTap: () => _removeImage(index),
                                          child: Container(
                                            padding: const EdgeInsets.all(2),
                                            decoration: const BoxDecoration(
                                              color: Colors.red,
                                              shape: BoxShape.circle,
                                            ),
                                            child: const Icon(
                                              Icons.close,
                                              size: 12,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ),
                          Container(
                            padding: const EdgeInsets.all(7),
                            color: Colors.grey.shade900,
                            child: Column(
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    if (_enableImageUpload)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 6,
                                        ),
                                        child: IconButton(
                                          icon: Icon(
                                            Icons.image,
                                            color:
                                                _selectedImages.isNotEmpty
                                                    ? Colors.orange
                                                    : Colors.white,
                                            size: 20,
                                          ),
                                          onPressed: () async {
                                            await _pickImage();
                                            if (_inputFocusNode?.hasFocus ==
                                                false) {
                                              _inputFocusNode?.requestFocus();
                                            }
                                          },
                                        ),
                                      ),
                                    Expanded(
                                      child: Container(
                                        constraints: BoxConstraints(
                                          maxHeight: _inputExpanded ? 140 : 76,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.grey.shade800,
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                        ),
                                        child: TextField(
                                          controller: _messageController,
                                          focusNode: _inputFocusNode,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 14,
                                          ),
                                          maxLines: _inputExpanded ? null : 3,
                                          minLines: 2,
                                          keyboardType: TextInputType.multiline,
                                          textInputAction:
                                              TextInputAction.newline,
                                          decoration: InputDecoration(
                                            hintText: 'Type your message...',
                                            hintStyle: const TextStyle(
                                              color: Colors.white54,
                                              fontSize: 14,
                                            ),
                                            border: InputBorder.none,
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                  horizontal: 14,
                                                  vertical: 12,
                                                ),
                                            suffixIcon:
                                                _isStreaming
                                                    ? IconButton(
                                                      icon: const Icon(
                                                        Icons.stop,
                                                        color: Colors.red,
                                                        size: 18,
                                                      ),
                                                      onPressed:
                                                          _stopGenerating,
                                                    )
                                                    : null,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: IconButton(
                                        icon: Icon(
                                          _inputExpanded
                                              ? Icons.expand_more
                                              : Icons.expand_less,
                                          color: Colors.white70,
                                          size: 20,
                                        ),
                                        onPressed: () {
                                          setState(() {
                                            _inputExpanded = !_inputExpanded;
                                          });
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    ValueListenableBuilder<bool>(
                                      valueListenable: _hasTextOrImages,
                                      builder: (context, hasContent, child) {
                                        return ValueListenableBuilder<bool>(
                                          valueListenable: _isSendingNotifier,
                                          builder: (context, isSending, child) {
                                            return Container(
                                              margin: const EdgeInsets.only(
                                                bottom: 6,
                                              ),
                                              decoration: BoxDecoration(
                                                color:
                                                    isSending || !hasContent
                                                        ? Colors.grey.shade700
                                                        : Colors.lightBlue,
                                                shape: BoxShape.circle,
                                              ),
                                              child: IconButton(
                                                icon:
                                                    isSending
                                                        ? const SizedBox(
                                                          width: 18,
                                                          height: 18,
                                                          child: CircularProgressIndicator(
                                                            strokeWidth: 2,
                                                            valueColor:
                                                                AlwaysStoppedAnimation<
                                                                  Color
                                                                >(Colors.white),
                                                          ),
                                                        )
                                                        : const Icon(
                                                          Icons.send,
                                                          color: Colors.white,
                                                          size: 20,
                                                        ),
                                                onPressed: () async {
                                                  if (!isSending &&
                                                      hasContent) {
                                                    if (_isMobile) {
                                                      HapticFeedback.lightImpact();
                                                    }
                                                    await _sendGeminiMessage();
                                                  }
                                                },
                                              ),
                                            );
                                          },
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    _buildScrollToBottomButton(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWebView() {
    if (kIsWeb) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Text(
            'WebView is not supported on web. Please use Gemini API mode.',
            style: TextStyle(color: Colors.white),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('AI Assistant'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: _showPlatformSelectionScreen,
        ),
        actions: [
          if (_isLoading)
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
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => _controller.reload(),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: _showSettings,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: WebViewWidget(controller: _controller)),
            _buildBannerAd(),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    Widget screen;
    if (_isHiveLoading) {
      screen = const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 40,
                height: 40,
                child: CircularProgressIndicator(
                  color: Colors.orange,
                  strokeWidth: 3,
                ),
              ),
              SizedBox(height: 16),
              Text(
                'Loading...',
                style: TextStyle(color: Colors.white, fontSize: 16),
              ),
            ],
          ),
        ),
      );
    } else if (_showPlatformSelection) {
      screen = _buildPlatformSelection();
    } else if (_usingGeminiAPI) {
      screen = _buildGeminiAPIChat();
    } else {
      screen = _buildWebView();
    }

    return PopScope(
      canPop: _showPlatformSelection,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (!_showPlatformSelection && !_usingGeminiAPI && !kIsWeb) {
          if (await _controller.canGoBack()) {
            await _controller.goBack();
            return;
          }
        }
        await _showPlatformSelectionScreen();
      },
      child: screen,
    );
  }
}

class _ChatHistoryScreen extends StatefulWidget {
  final Widget Function(VoidCallback onRefresh) buildHistory;
  const _ChatHistoryScreen({required this.buildHistory});

  @override
  State<_ChatHistoryScreen> createState() => _ChatHistoryScreenState();
}

class _ChatHistoryScreenState extends State<_ChatHistoryScreen> {
  @override
  Widget build(BuildContext context) {
    return widget.buildHistory(() {
      if (mounted) {
        setState(() {});
      }
    });
  }
}

class _ApiException implements Exception {
  final int? statusCode;
  final String rawBody;
  final String cleanMessage;

  _ApiException({
    required this.statusCode,
    required this.rawBody,
    required this.cleanMessage,
  });

  @override
  String toString() => cleanMessage;
}

class GeminiModel {
  final String id;
  final String name;
  final String description;
  final String priority;
  final String bestFor;
  final bool isRecommended;
  final String provider;

  const GeminiModel({
    required this.id,
    required this.name,
    required this.description,
    required this.priority,
    required this.bestFor,
    required this.isRecommended,
    this.provider = 'gemini',
  });
}

class ChatMessage {
  final String text;
  final bool isUser;
  final DateTime timestamp;
  final bool isLoading;
  final bool isError;
  final List<Uint8List>? images;
  final String? thinkingProcess;
  final Duration? thinkingTime;
  final bool isIncomplete;
  final bool canRetry;

  ChatMessage({
    required this.text,
    required this.isUser,
    required this.timestamp,
    this.isLoading = false,
    this.isError = false,
    this.images,
    this.thinkingProcess,
    this.thinkingTime,
    this.isIncomplete = false,
    this.canRetry = false,
  });
}

class _CodeBlock {
  final String language;
  final String code;
  _CodeBlock({required this.language, required this.code});
}

class ChatBubbleWithThinking extends StatefulWidget {
  final ChatMessage message;
  final bool enableAutoScroll;
  final int turnNumber;
  final String? originalPrompt;
  final String modelName;
  final bool showReportButton;
  final bool showDeleteButton;
  final VoidCallback? onDeletePressed;
  final VoidCallback? onContinuePressed;
  final VoidCallback? onRetryPressed;
  final VoidCallback? onCancelPressed;

  const ChatBubbleWithThinking({
    super.key,
    required this.message,
    this.enableAutoScroll = false,
    this.turnNumber = 0,
    this.originalPrompt,
    this.modelName = 'Gemini 2.5 Series',
    this.showReportButton = false,
    this.showDeleteButton = false,
    this.onDeletePressed,
    this.onContinuePressed,
    this.onRetryPressed,
    this.onCancelPressed,
  });

  @override
  State<ChatBubbleWithThinking> createState() => _ChatBubbleWithThinkingState();
}

class _ChatBubbleWithThinkingState extends State<ChatBubbleWithThinking> {
  bool _isThinkingExpanded = false;
  bool _userExpanded = false;
  bool _isReporting = false;

  String _formatThinkingTime(Duration duration) {
    if (duration.inSeconds < 1) return '${duration.inMilliseconds}ms';
    if (duration.inSeconds < 60) return '${duration.inSeconds}s';
    return '${duration.inMinutes}m ${duration.inSeconds % 60}s';
  }

  Widget _buildThinkingSection() {
    if (widget.message.thinkingProcess == null ||
        widget.message.thinkingProcess!.isEmpty) {
      return const SizedBox.shrink();
    }
    final thinkingText = widget.message.thinkingProcess!;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.grey.shade900,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.purpleAccent.withAlpha(80), width: 1),
      ),
      child: ExpansionTile(
        key: ValueKey(
          'thinking_${widget.message.timestamp.millisecondsSinceEpoch}',
        ),
        tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        initiallyExpanded: false,
        onExpansionChanged: (expanded) {
          setState(() {
            _isThinkingExpanded = expanded;
          });
        },
        leading: Icon(
          _isThinkingExpanded ? Icons.expand_less : Icons.expand_more,
          color: Colors.purpleAccent,
          size: 20,
        ),
        title: Row(
          children: [
            const Icon(Icons.psychology, size: 16, color: Colors.purpleAccent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.message.thinkingTime != null
                    ? '🧠 Reasoning summary · ${_formatThinkingTime(widget.message.thinkingTime!)}'
                    : '🧠 Reasoning summary',
                style: const TextStyle(
                  color: Colors.purpleAccent,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: const BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.only(
                bottomLeft: Radius.circular(10),
                bottomRight: Radius.circular(10),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.lightbulb_outline,
                      size: 14,
                      color: Colors.amber,
                    ),
                    SizedBox(width: 6),
                    Text(
                      'Approach summary:',
                      style: TextStyle(
                        color: Colors.amber,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade900,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.shade800),
                  ),
                  child: SelectionArea(
                    child: Text(
                      thinkingText,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImagePreview(Uint8List imageBytes, int index) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8, right: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white24, width: 1),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: Image.memory(
          imageBytes,
          width: 150,
          height: 150,
          fit: BoxFit.cover,
        ),
      ),
    );
  }

  Widget _buildCodeBlock(_CodeBlock block, int index) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: Colors.grey.shade900,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.greenAccent.withAlpha(100), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.grey.shade800,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(8),
                topRight: Radius.circular(8),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.code, size: 14, color: Colors.greenAccent),
                const SizedBox(width: 6),
                Text(
                  block.language.toUpperCase(),
                  style: const TextStyle(
                    color: Colors.greenAccent,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: block.code));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Code copied!'),
                        backgroundColor: Colors.green,
                        duration: Duration(seconds: 1),
                      ),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.greenAccent.withAlpha(40),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.content_copy,
                          size: 11,
                          color: Colors.greenAccent,
                        ),
                        SizedBox(width: 4),
                        Text(
                          'Copy',
                          style: TextStyle(
                            color: Colors.greenAccent,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SelectionArea(
                child: Text(
                  block.code,
                  style: const TextStyle(
                    color: Colors.lightGreenAccent,
                    fontSize: 13,
                    fontFamily: 'Monospace',
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTable(List<List<String>> rows) {
    final buffer = StringBuffer();
    for (final row in rows) {
      buffer.writeln(row.join('\t'));
    }
    final tableText = buffer.toString();

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey.shade700),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            color: Colors.grey.shade800,
            child: Row(
              children: [
                const Icon(Icons.table_chart, size: 14, color: Colors.orange),
                const SizedBox(width: 6),
                const Text(
                  'TABLE',
                  style: TextStyle(
                    color: Colors.orange,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: tableText));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Table copied!'),
                        backgroundColor: Colors.green,
                        duration: Duration(seconds: 1),
                      ),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.orange.withAlpha(50),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.content_copy,
                          size: 11,
                          color: Colors.orange,
                        ),
                        SizedBox(width: 4),
                        Text(
                          'Copy',
                          style: TextStyle(
                            color: Colors.orange,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: () => _openTableFullscreen(rows),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.orange.withAlpha(50),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.open_in_full,
                          size: 12,
                          color: Colors.orange,
                        ),
                        SizedBox(width: 4),
                        Text(
                          'Expand',
                          style: TextStyle(
                            color: Colors.orange,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(8),
            child: _buildTableWidget(rows),
          ),
        ],
      ),
    );
  }

  Widget _buildTableWidget(List<List<String>> rows) {
    final columnCount = rows
        .map((r) => r.length)
        .fold<int>(0, (a, b) => a > b ? a : b);
    return Table(
      defaultColumnWidth: const FixedColumnWidth(140),
      border: TableBorder.all(color: Colors.grey.shade700, width: 0.5),
      children:
          rows.map((row) {
            final padded = List<String>.from(row);
            while (padded.length < columnCount) {
              padded.add('');
            }
            return TableRow(
              children:
                  padded.map((cell) {
                    return Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Text(
                        cell,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                    );
                  }).toList(),
            );
          }).toList(),
    );
  }

  void _openTableFullscreen(List<List<String>> rows) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder:
            (context) => Scaffold(
              backgroundColor: Colors.black,
              appBar: AppBar(
                backgroundColor: Colors.black,
                foregroundColor: Colors.white,
                title: const Text('Table'),
                leading: IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
              body: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.all(16),
                    child: _buildTableWidget(rows),
                  ),
                ),
              ),
            ),
      ),
    );
  }

  Widget _buildParsedText(String text) {
    if (text.isEmpty) return const SizedBox.shrink();

    final lines = text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n');
    final widgets = <Widget>[];
    final plainText = StringBuffer();
    var codeBlockIndex = 0;

    void flushPlainText() {
      final value = plainText.toString().trim();
      if (value.isNotEmpty) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: SelectionArea(
              child: Text(
                value,
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
            ),
          ),
        );
      }
      plainText.clear();
    }

    bool isPipeRow(String line) {
      final value = line.trim();
      return value.contains('|') && !value.startsWith('```');
    }

    List<String> tableCells(String line) {
      var value = line.trim();
      if (value.startsWith('|')) value = value.substring(1);
      if (value.endsWith('|')) value = value.substring(0, value.length - 1);
      return value.split('|').map((cell) => cell.trim()).toList();
    }

    bool isTableSeparator(String line) {
      if (!isPipeRow(line)) return false;
      final cells = tableCells(line);
      return cells.length >= 2 &&
          cells.every((cell) => RegExp(r'^:?-{3,}:?$').hasMatch(cell));
    }

    var i = 0;
    while (i < lines.length) {
      final line = lines[i];
      final trimmedLeft = line.trimLeft();

      if (trimmedLeft.startsWith('```')) {
        flushPlainText();
        final language = trimmedLeft.substring(3).trim();
        final codeLines = <String>[];
        i++;
        var foundClosingFence = false;
        while (i < lines.length) {
          if (lines[i].trimLeft().startsWith('```')) {
            foundClosingFence = true;
            i++;
            break;
          }
          codeLines.add(lines[i]);
          i++;
        }
        final code = codeLines.join('\n').replaceFirst(RegExp(r'\n+$'), '');
        if (code.trim().isNotEmpty) {
          widgets.add(
            _buildCodeBlock(
              _CodeBlock(
                language: language.isEmpty ? 'txt' : language,
                code: code,
              ),
              codeBlockIndex++,
            ),
          );
        } else if (!foundClosingFence) {
          plainText.writeln('```$language');
        }
        continue;
      }

      if (i + 1 < lines.length &&
          isPipeRow(line) &&
          isTableSeparator(lines[i + 1])) {
        flushPlainText();
        final tableRows = <List<String>>[];
        tableRows.add(tableCells(lines[i]));
        i += 2;
        while (i < lines.length && isPipeRow(lines[i])) {
          tableRows.add(tableCells(lines[i]));
          i++;
        }
        final columnCount = tableRows.fold<int>(
          0,
          (maxColumns, row) =>
              row.length > maxColumns ? row.length : maxColumns,
        );
        for (final row in tableRows) {
          while (row.length < columnCount) {
            row.add('');
          }
        }
        if (tableRows.length > 1 && columnCount > 0) {
          widgets.add(_buildTable(tableRows));
        } else {
          plainText.writeln(line);
        }
        continue;
      }

      plainText.writeln(line);
      i++;
    }

    flushPlainText();
    if (widgets.isEmpty) {
      return SelectionArea(
        child: Text(
          text,
          style: const TextStyle(color: Colors.white, fontSize: 14),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: widgets,
    );
  }

  Widget _buildDeletePill() {
    if (!widget.showDeleteButton || widget.onDeletePressed == null) {
      return const SizedBox.shrink();
    }
    return InkWell(
      onTap: widget.onDeletePressed,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.redAccent.withAlpha(30),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.redAccent.withAlpha(110), width: 1),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.delete_outline, size: 14, color: Colors.redAccent),
            SizedBox(width: 4),
            Text(
              'Delete',
              style: TextStyle(color: Colors.redAccent, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageContent(ChatMessage message) {
    if (message.isLoading) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (message.text.isNotEmpty) ...[
            Expanded(child: _buildParsedText(message.text)),
            const SizedBox(width: 8),
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            ),
          ] else ...[
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text('Thinking...', style: TextStyle(color: Colors.white)),
            ),
          ],
        ],
      );
    } else if (message.isError) {
      final displayText =
          message.text.isEmpty
              ? '⚠️ An error occurred. Tap Retry to try again.'
              : message.text;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            displayText,
            style: const TextStyle(color: Colors.redAccent, fontSize: 14),
          ),
          if (message.canRetry ||
              (widget.showDeleteButton && widget.onDeletePressed != null)) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (message.canRetry) _buildRetryButton(),
                if (message.canRetry) _buildCancelButton(),
                if (widget.showDeleteButton && widget.onDeletePressed != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _buildDeletePill(),
                  ),
              ],
            ),
          ],
        ],
      );
    } else if (message.text.isEmpty && !message.isLoading) {
      return const Text(
        '⚠️ Empty response received. Please try again.',
        style: TextStyle(color: Colors.orange, fontSize: 14),
      );
    } else {
      return _buildParsedText(message.text);
    }
  }

  Widget _buildCancelButton() {
    return Container(
      margin: const EdgeInsets.only(top: 4),
      child: ElevatedButton(
        onPressed: widget.onCancelPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.red.withAlpha(30),
          foregroundColor: Colors.redAccent,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: Colors.redAccent.withAlpha(100), width: 1),
          ),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cancel, size: 16),
            SizedBox(width: 8),
            Text('Cancel'),
          ],
        ),
      ),
    );
  }

  void _copyFullMessage() {
    Clipboard.setData(ClipboardData(text: widget.message.text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Full message copied!'),
        backgroundColor: Colors.green,
        duration: Duration(seconds: 2),
      ),
    );
  }

  Widget _buildContinueButton() {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      child: ElevatedButton(
        onPressed: widget.onContinuePressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.orange.withAlpha(30),
          foregroundColor: Colors.orange,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: Colors.orange.withAlpha(100), width: 1),
          ),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.arrow_right_alt, size: 16),
            SizedBox(width: 8),
            Text('Continue'),
          ],
        ),
      ),
    );
  }

  Widget _buildRetryButton() {
    return Container(
      margin: const EdgeInsets.only(top: 4),
      child: ElevatedButton(
        onPressed: widget.onRetryPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.teal.withAlpha(30),
          foregroundColor: Colors.tealAccent,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: Colors.tealAccent.withAlpha(100), width: 1),
          ),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.refresh, size: 16),
            SizedBox(width: 8),
            Text('Retry'),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButtons() {
    if (widget.message.isUser ||
        widget.message.isLoading ||
        widget.message.text.isEmpty ||
        widget.message.isError) {
      return const SizedBox.shrink();
    }
    return Container(
      margin: const EdgeInsets.only(top: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          InkWell(
            onTap: _copyFullMessage,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.blue.withAlpha(30),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.blue.withAlpha(100), width: 1),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.content_copy, size: 14, color: Colors.blue),
                  SizedBox(width: 6),
                  Text(
                    'Copy',
                    style: TextStyle(color: Colors.blue, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          if (widget.showReportButton)
            InkWell(
              onTap: _isReporting ? null : _reportMessage,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withAlpha(30),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.redAccent.withAlpha(100),
                    width: 1,
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.flag, size: 14, color: Colors.redAccent),
                    SizedBox(width: 6),
                    Text(
                      'Report',
                      style: TextStyle(color: Colors.redAccent, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          if (widget.showDeleteButton && widget.onDeletePressed != null)
            _buildDeletePill(),
        ],
      ),
    );
  }

  Future<void> _reportMessage() async {
    if (_isReporting) return;
    setState(() => _isReporting = true);

    final String reportBody = '''
--- PROMPT ---
${widget.originalPrompt ?? "Prompt not captured"}

--- AI RESPONSE ---
${widget.message.text}

--- METADATA ---
Model: ${widget.modelName}
Time: ${widget.message.timestamp.toIso8601String()}
''';

    try {
      final response = await http
          .post(
            Uri.parse('https://api.emailjs.com/api/v1.0/email/send'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'service_id': 'service_guyffdy',
              'template_id': 'template_bkpreuo',
              'user_id': 'j8-N6ONzNgp_ZSdOV',
              'template_params': {
                'to_email': 'denismarav@gmail.com',
                'from_name': 'ArinaCave AI Report',
                'reply_to': 'noreply@arinacave.app',
                'category': 'AI Response Report (${widget.modelName})',
                'user_id': widget.message.timestamp.toIso8601String(),
                'message': reportBody,
              },
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (!mounted) return;

      if (response.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Report sent. Thank you for your feedback!'),
            backgroundColor: Colors.green,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not send report. Please try again.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Network error while sending report.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isReporting = false);
      }
    }
  }

  Widget _buildUserCollapsibleText(String text) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        GestureDetector(
          onTap: () => setState(() => _userExpanded = !_userExpanded),
          child: Text(
            text,
            maxLines: _userExpanded ? null : 1,
            overflow:
                _userExpanded ? TextOverflow.visible : TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 14),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.showDeleteButton && widget.onDeletePressed != null) ...[
              _buildDeletePill(),
              const SizedBox(width: 10),
            ],
            GestureDetector(
              onTap: () => setState(() => _userExpanded = !_userExpanded),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _userExpanded ? Icons.expand_less : Icons.expand_more,
                    size: 14,
                    color: Colors.white70,
                  ),
                  Text(
                    _userExpanded ? 'Show less' : 'Show more',
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.turnNumber > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6, right: 6),
              child: Container(
                width: 22,
                height: 22,
                decoration: const BoxDecoration(
                  color: Colors.lightBlue,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  '${widget.turnNumber}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          Expanded(
            child: Align(
              alignment:
                  message.isUser ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: double.infinity,
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.of(context).size.width * 0.99,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!message.isUser &&
                        message.thinkingProcess != null &&
                        message.thinkingProcess!.isNotEmpty)
                      _buildThinkingSection(),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color:
                            message.isUser
                                ? Colors.blue.shade900
                                : Colors.black87,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color:
                              message.isUser
                                  ? Colors.blueAccent
                                  : (message.isError
                                      ? Colors.redAccent
                                      : Colors.grey.shade700),
                          width: 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment:
                            message.isUser
                                ? CrossAxisAlignment.end
                                : CrossAxisAlignment.start,
                        children: [
                          if (message.images != null &&
                              message.images!.isNotEmpty)
                            Container(
                              margin: EdgeInsets.only(
                                bottom: message.text.isNotEmpty ? 8 : 0,
                              ),
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children:
                                    message.images!.asMap().entries.map((
                                      entry,
                                    ) {
                                      return _buildImagePreview(
                                        entry.value,
                                        entry.key,
                                      );
                                    }).toList(),
                              ),
                            ),
                          if (message.isUser && message.text.isNotEmpty)
                            _buildUserCollapsibleText(message.text)
                          else
                            _buildMessageContent(message),
                          if (message.isUser &&
                              message.text.isEmpty &&
                              message.images != null &&
                              message.images!.isNotEmpty &&
                              !message.isLoading) ...[
                            const Text(
                              '[Image attached]',
                              style: TextStyle(
                                color: Colors.white54,
                                fontSize: 12,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                            if (widget.showDeleteButton &&
                                widget.onDeletePressed != null) ...[
                              const SizedBox(height: 6),
                              _buildDeletePill(),
                            ],
                          ],
                          if (message.isIncomplete &&
                              !message.isUser &&
                              !message.isError &&
                              widget.onContinuePressed != null)
                            _buildContinueButton(),
                          if (!message.isError && !message.isUser)
                            _buildActionButtons(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AIPlatform {
  final String name;
  final String url;
  final IconData icon;
  final Color color;
  final String description;

  const AIPlatform({
    required this.name,
    required this.url,
    required this.icon,
    required this.color,
    required this.description,
  });
}

class _ParsedResponse {
  final String thinkingProcess;
  final String finalResponse;
  _ParsedResponse({required this.thinkingProcess, required this.finalResponse});
}
