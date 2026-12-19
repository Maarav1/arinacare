import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:arina_cave/hive_models.dart';
import 'package:arina_cave/router/app_router.dart';
import 'package:arina_cave/services/ad_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_adsense/flutter_adsense.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:go_router/go_router.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'firebase_options.dart';

// ================== GLOBAL STREAMS ==================
final StreamController<Map<String, String>> deepLinkController =
    StreamController<Map<String, String>>.broadcast();

Uri? _initialDeepLink;
StreamSubscription<Uri>? _appLinksSubscription;
// ====================================================

Future<void> main() async {
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();

      if (!kIsWeb) {
        _enableEdgeToEdge();
        try {
          await dotenv.load(fileName: '.env');
        } catch (_) {}
      }

      if (!kIsWeb) {
        try {
          await MobileAds.instance.initialize();
        } catch (_) {}
      } else {
        try {
          FlutterAdsense().initialize('ca-pub-1472609237394607');
        } catch (_) {}
      }

      await _initializeHiveWithAdapters();

      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );

      if (!kIsWeb) {
        AdService.instance.loadInterstitialAd();
        AdService.instance.startIntervalTimer();

        FlutterError.onError =
            FirebaseCrashlytics.instance.recordFlutterFatalError;
        PlatformDispatcher.instance.onError = (error, stack) {
          FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
          return true;
        };
      } else {
        PlatformDispatcher.instance.onError = (error, stack) => true;
      }

      await _handleInitialDeepLink();

      runApp(const MyApp());

      _initDeepLinks();
    },
    (error, stack) {
      if (!kIsWeb) {
        try {
          FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
        } catch (_) {}
      }
    },
  );
}

Future<void> _initializeHiveWithAdapters() async {
  try {
    await Hive.initFlutter();

    if (!Hive.isAdapterRegistered(0)) {
      Hive.registerAdapter(ChatMessageHiveAdapter());
    }
    if (!Hive.isAdapterRegistered(1)) {
      Hive.registerAdapter(ConversationHiveAdapter());
    }
    if (!Hive.isAdapterRegistered(2)) {
      Hive.registerAdapter(UserProfileHiveAdapter());
    }
  } catch (_) {}
}

void _enableEdgeToEdge() {
  if (!kIsWeb) {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        systemStatusBarContrastEnforced: false,
        systemNavigationBarContrastEnforced: false,
        systemNavigationBarDividerColor: Colors.transparent,
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
    );
  }
}

Future<void> _handleInitialDeepLink() async {
  if (kIsWeb) return;
  try {
    final appLinks = AppLinks();
    _initialDeepLink = await appLinks.getInitialLink().timeout(
      const Duration(milliseconds: 800),
      onTimeout: () => null,
    );
  } catch (_) {
    _initialDeepLink = null;
  }
}

void _initDeepLinks() {
  if (kIsWeb) return;
  _appLinksSubscription?.cancel();
  final appLinks = AppLinks();
  _appLinksSubscription = appLinks.uriLinkStream.listen(
    (Uri uri) => _handleDeepLink(uri),
    onError: (_) {},
  );
}

void _handleBrowserDeepLink(Uri uri) {
  deepLinkController.add({
    'type': 'browser',
    'url': uri.toString(),
    'id': 'external_link',
  });
}

void _handleDeepLink(Uri? uri) {
  if (uri == null) return;

  if (uri.scheme == 'arina' && uri.host == 'cave') {
    _handleCustomScheme(uri);
    return;
  }

  if ((uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host == 'maarav1.github.io') {
    if (uri.fragment.isNotEmpty) {
      _handleHashParameters(uri);
    } else if (uri.queryParameters.containsKey('post')) {
      final postId = uri.queryParameters['post'] ?? '';
      if (postId.isNotEmpty) {
        deepLinkController.add({'type': 'post', 'id': postId});
        return;
      }
      _handleGitHubPagesLink(uri);
    } else {
      _handleGitHubPagesLink(uri);
    }
    return;
  }

  if (uri.scheme == 'http' || uri.scheme == 'https') {
    _handleBrowserDeepLink(uri);
  }
}

void _handleCustomScheme(Uri uri) {
  if (uri.pathSegments.isNotEmpty) {
    final type = uri.pathSegments[0];
    final id = uri.pathSegments.length > 1 ? uri.pathSegments[1] : '';

    switch (type) {
      case 'post':
        if (id.isNotEmpty) deepLinkController.add({'type': 'post', 'id': id});
        break;
      case 'profile':
        if (id.isNotEmpty) {
          deepLinkController.add({'type': 'profile', 'id': id});
        }
        break;
      case 'user':
        if (id.isNotEmpty) deepLinkController.add({'type': 'user', 'id': id});
        break;
      case 'browser':
        if (id.isNotEmpty) {
          deepLinkController.add({
            'type': 'browser',
            'url': id,
            'id': 'browser',
          });
        }
        break;
      default:
        deepLinkController.add({'type': 'home', 'id': 'home'});
    }
  } else {
    deepLinkController.add({'type': 'home', 'id': 'home'});
  }
}

void _handleGitHubPagesLink(Uri uri) {
  final pathSegments = uri.pathSegments;
  if (pathSegments.length >= 3) {
    // e.g. /denis-marav/post/<id>
    final type = pathSegments[1];
    final id = pathSegments[2];
    _emitLinkType(type, id);
  } else if (pathSegments.length == 2) {
    // e.g. /post/<id> or /profile/<id>
    final type = pathSegments[0];
    final id = pathSegments[1];
    _emitLinkType(type, id);
  } else {
    deepLinkController.add({'type': 'home', 'id': 'home'});
  }
}

void _emitLinkType(String type, String id) {
  if (id.isEmpty) {
    deepLinkController.add({'type': 'home', 'id': 'home'});
    return;
  }
  switch (type) {
    case 'post':
      deepLinkController.add({'type': 'post', 'id': id});
      break;
    case 'profile':
      deepLinkController.add({'type': 'profile', 'id': id});
      break;
    case 'user':
      deepLinkController.add({'type': 'user', 'id': id});
      break;
    case 'browser':
      deepLinkController.add({'type': 'browser', 'url': id, 'id': 'browser'});
      break;
    default:
      deepLinkController.add({'type': 'home', 'id': 'home'});
  }
}

void _handleHashParameters(Uri uri) {
  final fragment = uri.fragment;

  if (fragment.contains('post=')) {
    final postId = fragment.split('post=')[1].split('&')[0];
    if (postId.isNotEmpty) {
      deepLinkController.add({'type': 'post', 'id': postId});
    }
  } else if (fragment.contains('profile=')) {
    final profileId = fragment.split('profile=')[1].split('&')[0];
    if (profileId.isNotEmpty) {
      deepLinkController.add({'type': 'profile', 'id': profileId});
    }
  } else if (fragment.contains('user=')) {
    final userId = fragment.split('user=')[1].split('&')[0];
    if (userId.isNotEmpty) {
      deepLinkController.add({'type': 'user', 'id': userId});
    }
  } else if (fragment.contains('browser=')) {
    final url = fragment.split('browser=')[1].split('&')[0];
    if (url.isNotEmpty) {
      deepLinkController.add({'type': 'browser', 'url': url, 'id': 'browser'});
    }
  } else {
    deepLinkController.add({'type': 'home', 'id': 'home'});
  }
}

// ================== MAIN APP WIDGET ==================

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  StreamSubscription<Map<String, String>>? _deepLinkSubscription;
  bool _initialLinkHandled = false;

  @override
  void initState() {
    super.initState();

    _deepLinkSubscription = deepLinkController.stream.listen(
      _navigateFromDeepLink,
      onError: (_) {},
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_initialLinkHandled && _initialDeepLink != null) {
        _initialLinkHandled = true;
        Future.delayed(const Duration(milliseconds: 150), () {
          if (mounted) _handleDeepLink(_initialDeepLink);
        });
      }
    });
  }

  @override
  void dispose() {
    _deepLinkSubscription?.cancel();
    _appLinksSubscription?.cancel();
    if (!kIsWeb) {
      AdService.instance.stopIntervalTimer();
      AdService.instance.dispose();
    }
    super.dispose();
  }

  void _navigateFromDeepLink(Map<String, String> deepLinkData) {
    final type = deepLinkData['type'];
    final id = deepLinkData['id'] ?? '';
    final url = deepLinkData['url'];
    if (type == null || type.isEmpty) return;

    final ctx = AppRouter.navigatorKey.currentContext;
    if (ctx != null && ctx.mounted) {
      _performNavigation(type, id, url, ctx);
    } else {
      Future.delayed(const Duration(milliseconds: 250), () {
        final retryCtx = AppRouter.navigatorKey.currentContext;
        if (retryCtx != null && retryCtx.mounted) {
          _performNavigation(type, id, url, retryCtx);
        }
      });
    }
  }

  void _performNavigation(
    String type,
    String id,
    String? url,
    BuildContext context,
  ) {
    if (!context.mounted) return;

    try {
      switch (type) {
        case 'post':
          if (id.isNotEmpty) GoRouter.of(context).push('/post/$id');
          break;
        case 'profile':
          if (id.isNotEmpty) GoRouter.of(context).push('/profile/$id');
          break;
        case 'user':
          if (id.isNotEmpty) GoRouter.of(context).push('/user/$id');
          break;
        case 'browser':
          if (url != null && url.isNotEmpty) {
            GoRouter.of(
              context,
            ).push('/browser?url=${Uri.encodeComponent(url)}');
          } else {
            GoRouter.of(context).push('/browser');
          }
          break;
        case 'home':
          GoRouter.of(context).go('/');
          break;
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'ArinaCave',
      debugShowCheckedModeBanner: false,
      routerConfig: AppRouter.router,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
        visualDensity: VisualDensity.adaptivePlatformDensity,
        textSelectionTheme: const TextSelectionThemeData(
          cursorColor: Colors.lightBlue,
          selectionColor: Colors.lightBlueAccent,
          selectionHandleColor: Colors.lightBlue,
        ),
      ),
    );
  }
}
