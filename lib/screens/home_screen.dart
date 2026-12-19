import 'package:arina_cave/services/ad_service.dart';
import 'package:arina_cave/widgets/ad_banner.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shimmer/shimmer.dart';
import 'package:url_launcher/url_launcher.dart';

class AppConstants {
  static const String appName = 'ArinaCave';
  static const Duration adRefreshInterval = Duration(minutes: 5);
  static const Duration buttonLoadingDelay = Duration(milliseconds: 180);
  static const int maxPostsInitialLoad = 20;
  static const int postsPerPage = 15;
  static const int maxCommentLength = 500;
  static const int maxPostLength = 2000;
  static const int maxNestedCommentDepth = 5;

  static const String bannerAdId = 'ca-app-pub-1472609237394607/7118264698';
  static const String interstitialAdId =
      'ca-app-pub-1472609237394607/5863485201';

  static const String errorGeneric = 'Something went wrong. Please try again.';
  static const String errorNetwork =
      'Network error. Please check your connection.';
  static const String errorPostDelete =
      'Unable to delete post. Please try again.';
  static const String errorLikePost = 'Unable to like post. Please try again.';
  static const String errorAddComment =
      'Unable to add comment. Please try again.';
  static const String errorLikeComment =
      'Unable to like comment. Please try again.';
  static const String successPostDelete = 'Post deleted successfully';

  static const String notificationLikePost = 'like_post';
  static const String notificationLikeComment = 'like_comment';
  static const String notificationCommentPost = 'comment_post';
  static const String notificationCommentComment = 'comment_comment';
  static const String notificationMention = 'mention';
}

class NewsConstants {
  static const String bannerAdUnitId = 'ca-app-pub-1472609237394607/8084106825';
  static const String interstitialAdUnitId =
      'ca-app-pub-1472609237394607/3819175757';
}

DateTime _safeParseDate(dynamic raw) {
  if (raw is Timestamp) return raw.toDate();
  if (raw is DateTime) return raw;
  if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
  if (raw is String && raw.isNotEmpty) {
    return DateTime.tryParse(raw) ?? DateTime.now();
  }
  return DateTime.now();
}

class AppUtils {
  static String formatTimeAgo(Timestamp timestamp) {
    final now = DateTime.now();
    final postTime = timestamp.toDate();
    final difference = now.difference(postTime);

    if (difference.inDays > 365) {
      return '${(difference.inDays / 365).floor()}y ago';
    }
    if (difference.inDays > 30) {
      return '${(difference.inDays / 30).floor()}mo ago';
    }
    if (difference.inDays > 0) return '${difference.inDays}d ago';
    if (difference.inHours > 0) return '${difference.inHours}h ago';
    if (difference.inMinutes > 0) return '${difference.inMinutes}m ago';
    return 'Just now';
  }

  static void showSnackBar(
    BuildContext context,
    String message, {
    bool isError = false,
  }) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red.shade700 : Colors.green.shade700,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  static bool isTextTooLong(String text, int maxLength) {
    return text.length > maxLength;
  }

  static String generateCommentId() {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? 'u';
    return '${DateTime.now().microsecondsSinceEpoch}_$uid';
  }

  static List<String> extractMentions(String text) {
    final mentionRegex = RegExp(r'@(\w+)');
    return mentionRegex
        .allMatches(text)
        .map((match) => match.group(1)!)
        .toList();
  }
}

// ----------------------- Linkable Text Widget -----------------------
class LinkableText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final TextAlign textAlign;

  const LinkableText({
    super.key,
    required this.text,
    this.style,
    this.textAlign = TextAlign.start,
  });

  @override
  Widget build(BuildContext context) {
    return SelectableLinkify(
      onOpen: (link) async {
        final uri = Uri.tryParse(link.url);
        if (uri == null) return;
        try {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        } catch (_) {}
      },
      text: text,
      style:
          style ??
          const TextStyle(fontSize: 15.5, height: 1.45, color: Colors.black87),
      textAlign: textAlign,
      linkStyle: TextStyle(
        color: Colors.blue.shade700,
        decoration: TextDecoration.underline,
      ),
    );
  }
}

// App Lifecycle Handler
class LifecycleEventHandler extends WidgetsBindingObserver {
  final AsyncCallback resumeCallBack;
  final AsyncCallback suspendCallBack;

  LifecycleEventHandler({
    required this.resumeCallBack,
    required this.suspendCallBack,
  });

  @override
  Future<void> didChangeAppLifecycleState(AppLifecycleState state) async {
    switch (state) {
      case AppLifecycleState.resumed:
        await resumeCallBack();
        break;
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        await suspendCallBack();
        break;
    }
  }
}

// Notification system
class NotificationManager {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static Future<void> sendNotification({
    required String type,
    required String targetUserId,
    required String triggeredByUserId,
    required String postId,
    String? commentId,
    String? parentCommentId,
    String? message,
  }) async {
    try {
      if (targetUserId.isEmpty ||
          triggeredByUserId.isEmpty ||
          targetUserId == triggeredByUserId) {
        return;
      }

      final triggeredByUserDoc =
          await _firestore.collection('users').doc(triggeredByUserId).get();
      final userData = triggeredByUserDoc.data() ?? {};
      final triggeredByName =
          (userData['fullName'] as String?) ??
          (userData['firstName'] as String?) ??
          'Someone';

      String notificationTitle = '';
      String notificationBody = '';

      switch (type) {
        case AppConstants.notificationLikePost:
          notificationTitle = 'New Like';
          notificationBody = '$triggeredByName liked your post';
          break;
        case AppConstants.notificationLikeComment:
          notificationTitle = 'New Like';
          notificationBody = '$triggeredByName liked your comment';
          break;
        case AppConstants.notificationCommentPost:
          notificationTitle = 'New Comment';
          notificationBody = '$triggeredByName commented on your post';
          break;
        case AppConstants.notificationCommentComment:
          notificationTitle = 'New Reply';
          notificationBody = '$triggeredByName replied to your comment';
          break;
        case AppConstants.notificationMention:
          notificationTitle = 'You were mentioned';
          notificationBody = '$triggeredByName mentioned you in a comment';
          break;
      }

      await _firestore.collection('notifications').add({
        'type': type,
        'targetUserId': targetUserId,
        'triggeredByUserId': triggeredByUserId,
        'triggeredByName': triggeredByName,
        'postId': postId,
        'commentId': commentId,
        'parentCommentId': parentCommentId,
        'title': notificationTitle,
        'body': notificationBody,
        'message': message,
        'isRead': false,
        'timestamp': FieldValue.serverTimestamp(),
      });

      await _firestore.collection('users').doc(targetUserId).set({
        'unreadNotificationCount': FieldValue.increment(1),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  static Future<void> markAllNotificationsAsRead(String userId) async {
    final querySnapshot =
        await _firestore
            .collection('notifications')
            .where('targetUserId', isEqualTo: userId)
            .where('isRead', isEqualTo: false)
            .get();

    final batch = _firestore.batch();
    for (final doc in querySnapshot.docs) {
      batch.update(doc.reference, {'isRead': true});
    }
    await batch.commit();

    await _firestore.collection('users').doc(userId).set({
      'unreadNotificationCount': 0,
    }, SetOptions(merge: true));
  }
}

class CommentManager {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static Map<String, dynamic> createComment({
    required String text,
    required String userId,
    required String userName,
    required String userEmail,
    required String profilePictureUrl,
    String? parentCommentId,
    int depth = 0,
  }) {
    return {
      'id': AppUtils.generateCommentId(),
      'text': text,
      'userId': userId,
      'userName': userName,
      'userEmail': userEmail,
      'profilePictureUrl': profilePictureUrl,
      'parentCommentId': parentCommentId,
      'depth': depth,
      'timestamp': DateTime.now().toIso8601String(),
      'likes': 0,
      'likedBy': [],
      'replies': [],
      'replyCount': 0,
      'isExpanded': false,
    };
  }

  static Future<void> updateCommentExpansion({
    required String postId,
    required String commentId,
    required bool isExpanded,
  }) async {
    final postRef = _firestore.collection('posts').doc(postId);
    await _firestore.runTransaction((tx) async {
      final postDoc = await tx.get(postRef);
      if (!postDoc.exists) throw Exception('Post not found');
      final data = postDoc.data() ?? {};
      final currentComments = List<Map<String, dynamic>>.from(
        data['comments'] ?? [],
      );
      final updatedComments = _updateCommentExpansionInTree(
        currentComments,
        commentId,
        isExpanded,
      );
      tx.update(postRef, {'comments': updatedComments});
    });
  }

  static List<Map<String, dynamic>> _updateCommentExpansionInTree(
    List<Map<String, dynamic>> comments,
    String commentId,
    bool isExpanded,
  ) {
    return comments.map((comment) {
      if (comment['id'] == commentId) {
        return {...comment, 'isExpanded': isExpanded};
      } else if (comment['replies'] is List &&
          (comment['replies'] as List).isNotEmpty) {
        return {
          ...comment,
          'replies': _updateCommentExpansionInTree(
            List<Map<String, dynamic>>.from(comment['replies']),
            commentId,
            isExpanded,
          ),
        };
      }
      return comment;
    }).toList();
  }

  static Future<void> addCommentToPost({
    required String postId,
    required Map<String, dynamic> comment,
    required String triggeredByUserId,
  }) async {
    final postRef = _firestore.collection('posts').doc(postId);
    String postOwnerId = '';
    Map<String, dynamic>? parentComment;

    await _firestore.runTransaction((tx) async {
      final postDoc = await tx.get(postRef);
      if (!postDoc.exists) throw Exception('Post not found');
      final data = postDoc.data() ?? {};
      postOwnerId = (data['userId'] as String?) ?? '';

      final currentComments = List<Map<String, dynamic>>.from(
        data['comments'] ?? [],
      );

      if (comment['parentCommentId'] != null) {
        parentComment = _findCommentById(
          currentComments,
          comment['parentCommentId'] as String,
        );
        final updatedComments = _addReplyToComment(currentComments, comment);
        tx.update(postRef, {
          'comments': updatedComments,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } else {
        currentComments.add(comment);
        tx.update(postRef, {
          'comments': currentComments,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });

    if (comment['parentCommentId'] != null) {
      final parentUserId = (parentComment?['userId'] as String?) ?? '';
      if (parentUserId.isNotEmpty && parentUserId != triggeredByUserId) {
        await NotificationManager.sendNotification(
          type: AppConstants.notificationCommentComment,
          targetUserId: parentUserId,
          triggeredByUserId: triggeredByUserId,
          postId: postId,
          commentId: comment['id'] as String?,
          parentCommentId: comment['parentCommentId'] as String?,
          message: comment['text'] as String?,
        );
      }
    } else if (postOwnerId.isNotEmpty && postOwnerId != triggeredByUserId) {
      await NotificationManager.sendNotification(
        type: AppConstants.notificationCommentPost,
        targetUserId: postOwnerId,
        triggeredByUserId: triggeredByUserId,
        postId: postId,
        commentId: comment['id'] as String?,
        message: comment['text'] as String?,
      );
    }

    final mentions = AppUtils.extractMentions(
      (comment['text'] as String?) ?? '',
    );
    for (final mention in mentions) {
      final mentionedUserQuery =
          await _firestore
              .collection('users')
              .where('userName', isEqualTo: mention)
              .limit(1)
              .get();

      if (mentionedUserQuery.docs.isNotEmpty) {
        final mentionedUser = mentionedUserQuery.docs.first;
        if (mentionedUser.id != triggeredByUserId) {
          await NotificationManager.sendNotification(
            type: AppConstants.notificationMention,
            targetUserId: mentionedUser.id,
            triggeredByUserId: triggeredByUserId,
            postId: postId,
            commentId: comment['id'] as String?,
            message: comment['text'] as String?,
          );
        }
      }
    }
  }

  static List<Map<String, dynamic>> _addReplyToComment(
    List<Map<String, dynamic>> comments,
    Map<String, dynamic> newReply,
  ) {
    return comments.map((comment) {
      if (comment['id'] == newReply['parentCommentId']) {
        final replies = List<Map<String, dynamic>>.from(
          comment['replies'] ?? [],
        );
        replies.insert(0, newReply);
        return {
          ...comment,
          'replies': replies,
          'replyCount': ((comment['replyCount'] as num?)?.toInt() ?? 0) + 1,
          'isExpanded': true,
        };
      } else if (comment['replies'] is List &&
          (comment['replies'] as List).isNotEmpty) {
        return {
          ...comment,
          'replies': _addReplyToComment(
            List<Map<String, dynamic>>.from(comment['replies']),
            newReply,
          ),
        };
      }
      return comment;
    }).toList();
  }

  static Map<String, dynamic>? _findCommentById(
    List<Map<String, dynamic>> comments,
    String commentId,
  ) {
    for (final comment in comments) {
      if (comment['id'] == commentId) return comment;
      if (comment['replies'] is List &&
          (comment['replies'] as List).isNotEmpty) {
        final found = _findCommentById(
          List<Map<String, dynamic>>.from(comment['replies']),
          commentId,
        );
        if (found != null) return found;
      }
    }
    return null;
  }

  static int getTopLevelCommentCount(List<Map<String, dynamic>> comments) {
    return comments.length;
  }

  static int getNestedCommentCount(Map<String, dynamic> comment) {
    int count = (comment['replyCount'] as num?)?.toInt() ?? 0;
    final replies = List<Map<String, dynamic>>.from(comment['replies'] ?? []);
    for (final reply in replies) {
      count += getNestedCommentCount(reply);
    }
    return count;
  }

  static List<Map<String, dynamic>> flattenComments(
    List<Map<String, dynamic>> comments,
  ) {
    final List<Map<String, dynamic>> flattened = [];

    void addComments(List<Map<String, dynamic>> commentList, int currentDepth) {
      for (final comment in commentList) {
        flattened.add({...comment, 'displayDepth': currentDepth});
        if (comment['replies'] is List &&
            (comment['replies'] as List).isNotEmpty &&
            comment['isExpanded'] == true) {
          addComments(
            List<Map<String, dynamic>>.from(comment['replies']),
            currentDepth + 1,
          );
        }
      }
    }

    addComments(comments, 0);
    return flattened;
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  User? get _currentUser => FirebaseAuth.instance.currentUser;

  bool _isNavigating = false;
  final ScrollController _scrollController = ScrollController();
  final Set<String> _expandedPosts = <String>{};

  int _postsLimit = AppConstants.maxPostsInitialLoad;
  int _navigationCount = 0;
  DateTime? _lastAdShown;
  LifecycleEventHandler? _lifecycleHandler;

  static const Color _feedBg = Color(0xFFF0F2F5);

  @override
  void initState() {
    super.initState();
    _setupOnlineStatus();
    _scrollController.addListener(_onScroll);
    if (!kIsWeb) {
      AdService.instance.preloadInterstitial();
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 300) {
      setState(() {
        _postsLimit += AppConstants.postsPerPage;
      });
    }
  }

  void _maybeShowInterstitial() {
    if (kIsWeb) return;
    _navigationCount++;
    if (_navigationCount % 4 != 0) return;

    final now = DateTime.now();
    if (_lastAdShown != null && now.difference(_lastAdShown!).inSeconds < 60) {
      return;
    }
    _lastAdShown = now;
    AdService.instance.showInterstitialAd();
  }

  void _setupOnlineStatus() {
    final user = _currentUser;
    if (user == null) return;

    _updateOnlineFlag(user.uid, true);

    _lifecycleHandler = LifecycleEventHandler(
      resumeCallBack: () async {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid != null) await _updateOnlineFlag(uid, true);
      },
      suspendCallBack: () async {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid != null) await _updateOnlineFlag(uid, false);
      },
    );
    WidgetsBinding.instance.addObserver(_lifecycleHandler!);
  }

  Future<void> _updateOnlineFlag(String uid, bool online) async {
    try {
      await _firestore.collection('users').doc(uid).set({
        'isOnline': online,
        'lastSeen': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  void _handleButtonAction(String routeName) {
    if (_isNavigating) return;
    setState(() => _isNavigating = true);
    Future.delayed(AppConstants.buttonLoadingDelay, () {
      if (mounted) {
        setState(() => _isNavigating = false);
        _maybeShowInterstitial();
        context.push(routeName);
      }
    });
  }

  Future<void> _toggleLike(DocumentSnapshot post) async {
    final user = _currentUser;
    if (user == null) {
      if (mounted) {
        AppUtils.showSnackBar(
          context,
          'Please sign in to like posts.',
          isError: true,
        );
      }
      return;
    }

    final postRef = _firestore.collection('posts').doc(post.id);
    String postOwnerId = '';
    bool becameLiked = false;

    try {
      await _firestore.runTransaction((tx) async {
        final snap = await tx.get(postRef);
        if (!snap.exists) return;
        final data = snap.data() ?? {};
        postOwnerId = (data['userId'] as String?) ?? '';
        final likedBy = List<String>.from(data['likedBy'] ?? []);
        int likes = (data['likes'] as num?)?.toInt() ?? 0;

        if (likedBy.contains(user.uid)) {
          likedBy.remove(user.uid);
          likes = (likes - 1).clamp(0, 999999999);
          becameLiked = false;
        } else {
          likedBy.add(user.uid);
          likes++;
          becameLiked = true;
        }

        tx.update(postRef, {'likedBy': likedBy, 'likes': likes});
      });

      if (becameLiked && postOwnerId.isNotEmpty && postOwnerId != user.uid) {
        await NotificationManager.sendNotification(
          type: AppConstants.notificationLikePost,
          targetUserId: postOwnerId,
          triggeredByUserId: user.uid,
          postId: post.id,
        );
      }
    } catch (_) {
      if (mounted) {
        AppUtils.showSnackBar(
          context,
          AppConstants.errorLikePost,
          isError: true,
        );
      }
    }
  }

  void _navigateToComments(String postId) {
    _maybeShowInterstitial();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => HomeCommentsScreen(postId: postId),
      ),
    );
  }

  void _togglePostExpansion(String postId) {
    setState(() {
      if (_expandedPosts.contains(postId)) {
        _expandedPosts.remove(postId);
      } else {
        _expandedPosts.add(postId);
      }
    });
  }

  Widget _buildFeatureButton({
    required IconData icon,
    required String label,
    required String route,
    MaterialColor? color,
  }) {
    final buttonColor = color ?? Colors.blue;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [buttonColor.shade100, buttonColor.shade50],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            shape: BoxShape.circle,
          ),
          child: IconButton(
            icon: Icon(icon, size: 22),
            onPressed: () => _handleButtonAction(route),
            color: buttonColor.shade700,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            color: buttonColor.shade700,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildProfileButton() {
    final uid = _currentUser?.uid;
    if (uid == null) {
      return _buildFeatureButton(
        icon: Icons.person,
        label: 'Profile',
        route: '/profile',
        color: Colors.blue,
      );
    }

    return StreamBuilder<DocumentSnapshot>(
      stream: _firestore.collection('users').doc(uid).snapshots(),
      builder: (context, snapshot) {
        final data = (snapshot.data?.data() as Map<String, dynamic>?) ?? {};
        final profileImageUrl = (data['profilePictureUrl'] as String?) ?? '';
        final isOnline = (data['isOnline'] as bool?) ?? false;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              onTap: () => _handleButtonAction('/profile'),
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Colors.blue.shade100, Colors.blue.shade50],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: Colors.transparent,
                      backgroundImage:
                          profileImageUrl.isNotEmpty
                              ? CachedNetworkImageProvider(profileImageUrl)
                              : null,
                      child:
                          profileImageUrl.isEmpty
                              ? Icon(
                                Icons.person,
                                size: 24,
                                color: Colors.blue.shade700,
                              )
                              : null,
                    ),
                    if (isOnline) _buildOnlineIndicator(),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              'Profile',
              style: TextStyle(
                fontSize: 10.5,
                color: Colors.blue.shade700,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildOnlineIndicator() {
    return Positioned(
      bottom: 1,
      right: 1,
      child: Container(
        width: 13,
        height: 13,
        decoration: BoxDecoration(
          color: Colors.green,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 2,
              offset: const Offset(0, 1),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInboxButton() {
    final uid = _currentUser?.uid;
    return StreamBuilder<QuerySnapshot>(
      stream:
          uid == null
              ? null
              : _firestore
                  .collection('notifications')
                  .where('targetUserId', isEqualTo: uid)
                  .where('isRead', isEqualTo: false)
                  .snapshots(),
      builder: (context, snapshot) {
        final unreadCount = snapshot.data?.docs.length ?? 0;

        return Stack(
          clipBehavior: Clip.none,
          children: [
            _buildFeatureButton(
              icon: Icons.inbox,
              label: 'Inbox',
              route: '/inbox',
              color: Colors.blue,
            ),
            if (unreadCount > 0)
              Positioned(
                top: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.red,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  constraints: const BoxConstraints(
                    minWidth: 18,
                    minHeight: 18,
                  ),
                  child: Text(
                    unreadCount > 9 ? '9+' : unreadCount.toString(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildFriendsButton() {
    final uid = _currentUser?.uid;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Colors.purple.shade100, Colors.purple.shade50],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Colors.purple.withValues(alpha: 0.16),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.people_alt, size: 22),
                onPressed: () => _handleButtonAction('/friends'),
                color: Colors.purple.shade700,
              ),
              if (uid != null)
                StreamBuilder<QuerySnapshot>(
                  stream:
                      _firestore
                          .collection('friendRequests')
                          .where('receiverId', isEqualTo: uid)
                          .where('status', isEqualTo: 'pending')
                          .snapshots(),
                  builder: (context, snapshot) {
                    final requestCount = snapshot.data?.docs.length ?? 0;
                    if (requestCount <= 0) return const SizedBox.shrink();

                    return Positioned(
                      top: 4,
                      right: 4,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.red,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 16,
                          minHeight: 16,
                        ),
                        child: Text(
                          requestCount > 9 ? '9+' : requestCount.toString(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 8,
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Friends',
          style: TextStyle(
            fontSize: 10.5,
            color: Colors.purple.shade700,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    if (_lifecycleHandler != null) {
      WidgetsBinding.instance.removeObserver(_lifecycleHandler!);
    }
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      automaticallyImplyLeading: false,
      elevation: 1,
      backgroundColor: Colors.white,
      foregroundColor: Colors.black87,
      titleSpacing: 12,
      title: Row(
        children: [
          ElevatedButton.icon(
            onPressed: () => _handleButtonAction('/feed'),
            icon: const Icon(Icons.article, size: 16),
            label: const Text('Posts', style: TextStyle(fontSize: 12)),
            style: ElevatedButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: Colors.blue.shade700,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 34),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
          const Expanded(
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Arina',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.bold,
                      color: Colors.deepPurple,
                    ),
                  ),
                  Text(
                    'Cave',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.bold,
                      color: Colors.green,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.menu, color: Colors.black87),
            onPressed: () => _showMoreOptions(context),
            tooltip: 'Menu',
          ),
        ],
      ),
    );
  }

  // ============== WEB / RESPONSIVE LAYOUT ==============
  Widget _buildWebLayout() {
    return Scaffold(
      backgroundColor: _feedBg,
      appBar: _buildAppBar(),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final showLeftSidebar = width >= 820;
          final showRightSidebar = width >= 1100;

          return Row(
            children: [
              if (showLeftSidebar) ...[
                Container(
                  width: 220,
                  color: Colors.white,
                  child: _buildWebSidebar(),
                ),
                const VerticalDivider(width: 1),
              ],
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: _buildMainContent(),
                  ),
                ),
              ),
              if (showRightSidebar) ...[
                const VerticalDivider(width: 1),
                Container(
                  width: 240,
                  color: Colors.white,
                  child: _buildWebRightSidebar(),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildWebSidebar() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const SizedBox(height: 8),
        _buildWebNavItem(Icons.home, 'Home', '/home'),
        _buildWebNavItem(Icons.feed, 'Feed', '/feed'),
        _buildWebNavItem(Icons.people, 'Friends', '/friends'),
        _buildWebNavItem(Icons.message, 'Messages', '/messages'),
        _buildWebNavItem(Icons.inbox, 'Inbox', '/inbox'),
        const Divider(),
        _buildWebNavItem(Icons.radio, 'Radio', '/radio'),
        _buildWebNavItem(Icons.tv, 'TV', '/tv'),
        _buildWebNavItem(Icons.smart_toy, 'AI Chat', '/ai'),
        const Divider(),
        _buildWebNavItem(Icons.person, 'Profile', '/profile'),
        _buildWebNavItem(Icons.settings, 'Settings', '/settings'),
      ],
    );
  }

  Widget _buildWebNavItem(IconData icon, String label, String route) {
    return ListTile(
      leading: Icon(icon, size: 20, color: Colors.grey.shade700),
      title: Text(
        label,
        style: TextStyle(color: Colors.grey.shade800, fontSize: 13.5),
      ),
      dense: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      onTap: () => _handleButtonAction(route),
      hoverColor: Colors.blue.shade50,
    );
  }

  Widget _buildWebRightSidebar() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const Text(
          'Online Users',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: Colors.black87,
          ),
        ),
        const SizedBox(height: 8),
        StreamBuilder<QuerySnapshot>(
          stream:
              _firestore
                  .collection('users')
                  .where('isOnline', isEqualTo: true)
                  .limit(10)
                  .snapshots(),
          builder: (context, snapshot) {
            if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
              return Text(
                'No users online right now',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              );
            }
            return Column(
              children:
                  snapshot.data!.docs.map((doc) {
                    final data = doc.data() as Map<String, dynamic>? ?? {};
                    final name =
                        (data['fullName'] as String?) ??
                        (data['firstName'] as String?) ??
                        'User';
                    final avatar = (data['profilePictureUrl'] as String?) ?? '';
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      onTap:
                          () => context.push('/userProfile?userId=${doc.id}'),
                      leading: Stack(
                        children: [
                          CircleAvatar(
                            radius: 15,
                            backgroundImage:
                                avatar.isNotEmpty
                                    ? CachedNetworkImageProvider(avatar)
                                    : null,
                            backgroundColor: Colors.blueGrey,
                            child:
                                avatar.isEmpty
                                    ? Text(
                                      name.isNotEmpty
                                          ? name[0].toUpperCase()
                                          : 'U',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Colors.white,
                                      ),
                                    )
                                    : null,
                          ),
                          Positioned(
                            bottom: 0,
                            right: 0,
                            child: Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: Colors.green,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      title: Text(
                        name,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
            );
          },
        ),
      ],
    );
  }

  // ============== MOBILE LAYOUT ==============
  Widget _buildMobileLayout() {
    return Scaffold(
      backgroundColor: _feedBg,
      appBar: _buildAppBar(),
      body: SafeArea(child: _buildMainContent()),
    );
  }

  // ============== MAIN CONTENT (Shared) ==============
  Widget _buildMainContent() {
    return Column(
      children: [
        Container(
          margin:
              kIsWeb
                  ? const EdgeInsets.fromLTRB(10, 10, 10, 6)
                  : EdgeInsets.zero,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius:
                kIsWeb ? BorderRadius.circular(14) : BorderRadius.zero,
            border:
                kIsWeb
                    ? Border.all(color: Colors.grey.shade200)
                    : Border(bottom: BorderSide(color: Colors.grey.shade200)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildFriendsButton(),
              _buildFeatureButton(
                icon: Icons.message,
                label: 'Messages',
                route: '/messages',
                color: Colors.blue,
              ),
              _buildFeatureButton(
                icon: Icons.online_prediction,
                label: 'Online',
                route: '/online',
                color: Colors.green,
              ),
              _buildInboxButton(),
              _buildProfileButton(),
            ],
          ),
        ),
        Expanded(
          child: _PostsStreamBuilder(
            scrollController: _scrollController,
            postsLimit: _postsLimit,
            expandedPosts: _expandedPosts,
            onToggleExpansion: _togglePostExpansion,
            onLike: _toggleLike,
            onComment: _navigateToComments,
            onDelete: _handleDeletePost,
          ),
        ),
        if (!kIsWeb) const AdBanner(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      return _buildWebLayout();
    }
    return _buildMobileLayout();
  }

  void _handleDeletePost(BuildContext context, DocumentSnapshot post) {
    _showDeleteDialog(post);
  }

  void _showMoreOptions(BuildContext context) {
    context.push('/menu');
  }

  Future<void> _showDeleteDialog(DocumentSnapshot post) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Delete Post'),
            content: const Text(
              'Are you sure you want to delete this post? This action cannot be undone.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text(
                  'Delete',
                  style: TextStyle(color: Colors.red),
                ),
              ),
            ],
          ),
    );

    if (confirmed == true) {
      await _deletePost(post);
    }
  }

  Future<void> _deletePost(DocumentSnapshot post) async {
    try {
      await post.reference.delete();
      if (mounted) {
        AppUtils.showSnackBar(context, AppConstants.successPostDelete);
      }
    } catch (_) {
      if (mounted) {
        AppUtils.showSnackBar(
          context,
          AppConstants.errorPostDelete,
          isError: true,
        );
      }
    }
  }
}

class _PostsStreamBuilder extends StatefulWidget {
  final ScrollController scrollController;
  final int postsLimit;
  final Set<String> expandedPosts;
  final Function(String) onToggleExpansion;
  final Future<void> Function(DocumentSnapshot) onLike;
  final Function(String) onComment;
  final Function(BuildContext, DocumentSnapshot) onDelete;

  const _PostsStreamBuilder({
    required this.scrollController,
    required this.postsLimit,
    required this.expandedPosts,
    required this.onToggleExpansion,
    required this.onLike,
    required this.onComment,
    required this.onDelete,
  });

  @override
  State<_PostsStreamBuilder> createState() => _PostsStreamBuilderState();
}

class _PostsStreamBuilderState extends State<_PostsStreamBuilder> {
  final User? _currentUser = FirebaseAuth.instance.currentUser;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream:
          FirebaseFirestore.instance
              .collection('posts')
              .orderBy('timestamp', descending: true)
              .limit(widget.postsLimit)
              .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return _buildShimmerLoader();
        }

        if (snapshot.hasError) {
          return _buildErrorWidget(
            'Failed to load posts. Please pull to refresh.',
          );
        }

        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return _buildEmptyState();
        }

        final posts = snapshot.data!.docs;

        return RefreshIndicator(
          onRefresh: () async {
            setState(() {});
          },
          child: ListView.builder(
            controller: widget.scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(top: 6, bottom: 24),
            itemCount: posts.length,
            itemBuilder: (context, index) {
              final post = posts[index];
              final data = (post.data() as Map<String, dynamic>?) ?? {};
              final currentUid = _currentUser?.uid;
              final likedBy = List<String>.from(data['likedBy'] ?? []);
              final isLiked =
                  currentUid != null && likedBy.contains(currentUid);
              final likes = (data['likes'] as num?)?.toInt() ?? 0;
              final comments = List<Map<String, dynamic>>.from(
                data['comments'] ?? [],
              );
              final topLevelCommentsCount =
                  CommentManager.getTopLevelCommentCount(comments);
              final isCurrentUser =
                  currentUid != null && data['userId'] == currentUid;
              final isExpanded = widget.expandedPosts.contains(post.id);

              return Container(
                margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: _PostCard(
                  key: ValueKey(post.id),
                  post: post,
                  isLiked: isLiked,
                  likes: likes,
                  commentsCount: topLevelCommentsCount,
                  isCurrentUser: isCurrentUser,
                  isExpanded: isExpanded,
                  onToggleExpansion: () => widget.onToggleExpansion(post.id),
                  onLike: () => widget.onLike(post),
                  onComment: () => widget.onComment(post.id),
                  onDelete: () => widget.onDelete(context, post),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildShimmerLoader() {
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: 4,
      itemBuilder: (context, index) {
        return Shimmer.fromColors(
          baseColor: Colors.grey[300]!,
          highlightColor: Colors.grey[100]!,
          child: Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const CircleAvatar(radius: 20),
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
                            const SizedBox(height: 6),
                            Container(
                              width: 100,
                              height: 12,
                              color: Colors.white,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    height: 14,
                    color: Colors.white,
                  ),
                  const SizedBox(height: 8),
                  Container(width: 200, height: 14, color: Colors.white),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildErrorWidget(String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 64, color: Colors.grey),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, color: Colors.grey),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => setState(() {}),
              child: const Text('Try Again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.feed_outlined, size: 64, color: Colors.grey.shade500),
            const SizedBox(height: 16),
            Text(
              'No posts yet.\nTap "Posts" to create your first post!',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: Colors.grey.shade700),
            ),
          ],
        ),
      ),
    );
  }
}

class _PostHeader extends StatefulWidget {
  final DocumentSnapshot post;
  final bool isCurrentUser;
  final VoidCallback onDelete;

  const _PostHeader({
    required this.post,
    required this.isCurrentUser,
    required this.onDelete,
  });

  @override
  State<_PostHeader> createState() => _PostHeaderState();
}

class _PostHeaderState extends State<_PostHeader> {
  Map<String, dynamic> _userData = {};

  Map<String, dynamic> get _postData =>
      (widget.post.data() as Map<String, dynamic>?) ?? {};

  @override
  void initState() {
    super.initState();
    _fetchUser();
  }

  @override
  void didUpdateWidget(covariant _PostHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldUid = (oldWidget.post.data() as Map<String, dynamic>?)?['userId'];
    final newUid = _postData['userId'];
    if (oldUid != newUid) {
      _fetchUser();
    }
  }

  Future<void> _fetchUser() async {
    final userId = (_postData['userId'] as String?) ?? '';
    if (userId.isEmpty) return;
    try {
      final doc =
          await FirebaseFirestore.instance
              .collection('users')
              .doc(userId)
              .get();
      if (doc.exists && doc.data() != null && mounted) {
        setState(() => _userData = doc.data()!);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final userId = (_postData['userId'] as String?) ?? '';
    final profileImageUrl = (_userData['profilePictureUrl'] as String?) ?? '';
    final userName =
        (_userData['fullName'] as String?) ??
        (_userData['firstName'] as String?) ??
        (_postData['userName'] as String?) ??
        (_userData['email']?.toString().split('@')[0]) ??
        'Anonymous';
    final timestamp = _postData['timestamp'] as Timestamp?;

    void openProfile() {
      if (userId.isNotEmpty) {
        context.push('/userProfile?userId=$userId');
      }
    }

    return Row(
      children: [
        GestureDetector(
          onTap: openProfile,
          child: CircleAvatar(
            radius: 20,
            backgroundColor: Colors.blue.shade100,
            backgroundImage:
                profileImageUrl.isNotEmpty
                    ? CachedNetworkImageProvider(profileImageUrl)
                    : null,
            child:
                profileImageUrl.isEmpty
                    ? Text(
                      userName.isNotEmpty ? userName[0].toUpperCase() : 'A',
                      style: const TextStyle(
                        color: Colors.blue,
                        fontWeight: FontWeight.bold,
                      ),
                    )
                    : null,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: GestureDetector(
            onTap: openProfile,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  userName,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  timestamp != null
                      ? AppUtils.formatTimeAgo(timestamp)
                      : 'Just now',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
        ),
        if (widget.isCurrentUser)
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            onSelected: (value) {
              if (value == 'delete') widget.onDelete();
            },
            itemBuilder:
                (context) => [
                  const PopupMenuItem<String>(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(Icons.delete, color: Colors.red),
                        SizedBox(width: 8),
                        Text(
                          'Delete Post',
                          style: TextStyle(color: Colors.red),
                        ),
                      ],
                    ),
                  ),
                ],
          ),
      ],
    );
  }
}

class _PostActions extends StatelessWidget {
  final bool isLiked;
  final int likes;
  final int commentsCount;
  final VoidCallback onLike;
  final VoidCallback onComment;
  final String postId;

  const _PostActions({
    required this.isLiked,
    required this.likes,
    required this.commentsCount,
    required this.onLike,
    required this.onComment,
    required this.postId,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          icon: Icon(
            isLiked ? Icons.favorite : Icons.favorite_border,
            color: isLiked ? Colors.red : Colors.grey[700],
          ),
          onPressed: onLike,
        ),
        Text(
          _formatCount(likes),
          style: TextStyle(
            color: isLiked ? Colors.red : Colors.grey[700],
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(width: 16),
        IconButton(
          icon: Icon(Icons.comment_outlined, color: Colors.grey[700]),
          onPressed: onComment,
        ),
        Text(
          _formatCount(commentsCount),
          style: TextStyle(
            color: Colors.grey[700],
            fontWeight: FontWeight.w500,
          ),
        ),
        const Spacer(),
        IconButton(
          icon: Icon(Icons.share_outlined, color: Colors.grey[700]),
          onPressed: () async {
            try {
              final shareLink = 'https://maarav1.github.io/post/$postId';
              await Clipboard.setData(ClipboardData(text: shareLink));
              await SharePlus.instance.share(
                ShareParams(text: 'Check out this post: $shareLink'),
              );
            } catch (_) {
              if (context.mounted) {
                AppUtils.showSnackBar(
                  context,
                  'Could not share post',
                  isError: true,
                );
              }
            }
          },
        ),
      ],
    );
  }

  String _formatCount(int count) {
    if (count < 1000) return count.toString();
    if (count < 1000000) return '${(count / 1000).toStringAsFixed(1)}K';
    return '${(count / 1000000).toStringAsFixed(1)}M';
  }
}

class _PostCard extends StatefulWidget {
  final DocumentSnapshot post;
  final bool isLiked;
  final int likes;
  final int commentsCount;
  final bool isCurrentUser;
  final bool isExpanded;
  final VoidCallback onToggleExpansion;
  final Future<void> Function() onLike;
  final VoidCallback onComment;
  final VoidCallback onDelete;

  const _PostCard({
    super.key,
    required this.post,
    required this.isLiked,
    required this.likes,
    required this.commentsCount,
    required this.isCurrentUser,
    required this.isExpanded,
    required this.onToggleExpansion,
    required this.onLike,
    required this.onComment,
    required this.onDelete,
  });

  @override
  State<_PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<_PostCard> {
  late bool _localLiked;
  late int _localLikes;

  @override
  void initState() {
    super.initState();
    _localLiked = widget.isLiked;
    _localLikes = widget.likes;
  }

  @override
  void didUpdateWidget(covariant _PostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isLiked != widget.isLiked ||
        oldWidget.likes != widget.likes) {
      _localLiked = widget.isLiked;
      _localLikes = widget.likes;
    }
  }

  Future<void> _handleLikeTap() async {
    final prevLiked = _localLiked;
    final prevLikes = _localLikes;
    setState(() {
      _localLiked = !prevLiked;
      _localLikes =
          prevLiked ? (prevLikes - 1).clamp(0, 999999999) : prevLikes + 1;
    });
    HapticFeedback.selectionClick();
    await widget.onLike();
  }

  void _openFullImage(BuildContext context, String imageUrl) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.92),
      builder:
          (ctx) => Dialog.fullscreen(
            backgroundColor: Colors.transparent,
            child: Stack(
              children: [
                Center(
                  child: InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 4.0,
                    child: CachedNetworkImage(
                      imageUrl: imageUrl,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
                Positioned(
                  top: 16,
                  right: 16,
                  child: SafeArea(
                    child: IconButton(
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black54,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ),
                ),
              ],
            ),
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = (widget.post.data() as Map<String, dynamic>?) ?? {};
    final content = (data['content'] as String?) ?? '';
    final shouldShowReadMore = content.length > 150 && !widget.isExpanded;
    final imageUrl = (data['imageUrl'] as String?) ?? '';

    return Card(
      color: Colors.white,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(14.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _PostHeader(
              post: widget.post,
              isCurrentUser: widget.isCurrentUser,
              onDelete: widget.onDelete,
            ),
            const SizedBox(height: 10),
            if (content.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LinkableText(
                      text:
                          widget.isExpanded
                              ? content
                              : content.substring(
                                0,
                                shouldShowReadMore ? 150 : content.length,
                              ),
                    ),
                    if (shouldShowReadMore)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: GestureDetector(
                          onTap: widget.onToggleExpansion,
                          child: Text(
                            'Read more',
                            style: TextStyle(
                              color: Colors.blue.shade700,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            if (imageUrl.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: GestureDetector(
                  onTap: () => _openFullImage(context, imageUrl),
                  child: Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 440),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: CachedNetworkImage(
                        imageUrl: imageUrl,
                        fit: BoxFit.contain,
                        placeholder:
                            (context, url) => const SizedBox(
                              height: 240,
                              child: Center(child: CircularProgressIndicator()),
                            ),
                        errorWidget:
                            (context, url, error) => const SizedBox(
                              height: 200,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.broken_image, color: Colors.grey),
                                  SizedBox(height: 8),
                                  Text('Failed to load image'),
                                ],
                              ),
                            ),
                      ),
                    ),
                  ),
                ),
              ),
            const Divider(height: 1),
            _PostActions(
              isLiked: _localLiked,
              likes: _localLikes,
              commentsCount: widget.commentsCount,
              onLike: _handleLikeTap,
              onComment: widget.onComment,
              postId: widget.post.id,
            ),
          ],
        ),
      ),
    );
  }
}

class HomeCommentsScreen extends StatefulWidget {
  final String postId;

  const HomeCommentsScreen({super.key, required this.postId});

  @override
  State<HomeCommentsScreen> createState() => _HomeCommentsScreenState();
}

class _HomeCommentsScreenState extends State<HomeCommentsScreen> {
  final TextEditingController _commentController = TextEditingController();
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FocusNode _commentFocusNode = FocusNode();
  bool _isSubmitting = false;

  User? get _currentUser => FirebaseAuth.instance.currentUser;

  Future<void> _addComment() async {
    final user = _currentUser;
    final text = _commentController.text.trim();
    if (text.isEmpty || _isSubmitting) return;
    if (user == null) {
      if (mounted) {
        AppUtils.showSnackBar(
          context,
          'Please sign in to comment.',
          isError: true,
        );
      }
      return;
    }

    if (AppUtils.isTextTooLong(text, AppConstants.maxCommentLength)) {
      if (mounted) {
        AppUtils.showSnackBar(
          context,
          'Comment is too long. Maximum ${AppConstants.maxCommentLength} characters allowed.',
          isError: true,
        );
      }
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final userDoc = await _firestore.collection('users').doc(user.uid).get();
      final userData = userDoc.data() ?? {};
      final String profilePictureUrl =
          (userData['profilePictureUrl'] as String?) ?? '';
      final String fullName =
          (userData['fullName'] as String?) ??
          user.displayName ??
          user.email?.split('@')[0] ??
          'User';

      final comment = CommentManager.createComment(
        text: text,
        userId: user.uid,
        userName: fullName,
        userEmail: user.email ?? '',
        profilePictureUrl: profilePictureUrl,
      );

      await CommentManager.addCommentToPost(
        postId: widget.postId,
        comment: comment,
        triggeredByUserId: user.uid,
      );

      _commentController.clear();
      if (mounted) {
        AppUtils.showSnackBar(context, 'Comment added!');
      }
    } catch (_) {
      if (mounted) {
        AppUtils.showSnackBar(
          context,
          AppConstants.errorAddComment,
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _toggleCommentExpansion(Map<String, dynamic> comment) async {
    try {
      final newExpansionState = !(comment['isExpanded'] == true);
      await CommentManager.updateCommentExpansion(
        postId: widget.postId,
        commentId: comment['id'] as String,
        isExpanded: newExpansionState,
      );
    } catch (_) {
      if (mounted) {
        AppUtils.showSnackBar(
          context,
          'Failed to toggle replies',
          isError: true,
        );
      }
    }
  }

  Future<void> _toggleCommentLike(Map<String, dynamic> comment) async {
    final user = _currentUser;
    if (user == null) {
      if (mounted) {
        AppUtils.showSnackBar(
          context,
          'Please sign in to like comments.',
          isError: true,
        );
      }
      return;
    }

    try {
      final postRef = _firestore.collection('posts').doc(widget.postId);
      bool becameLiked = false;

      await _firestore.runTransaction((tx) async {
        final postDoc = await tx.get(postRef);
        if (!postDoc.exists) return;
        final currentComments = List<Map<String, dynamic>>.from(
          (postDoc.data() ?? {})['comments'] ?? [],
        );

        final updatedComments = _toggleLikeInTree(
          currentComments,
          comment['id'],
          user.uid,
          (liked) => becameLiked = liked,
        );
        tx.update(postRef, {'comments': updatedComments});
      });

      final targetUid = (comment['userId'] as String?) ?? '';
      if (becameLiked && targetUid.isNotEmpty && targetUid != user.uid) {
        await NotificationManager.sendNotification(
          type: AppConstants.notificationLikeComment,
          targetUserId: targetUid,
          triggeredByUserId: user.uid,
          postId: widget.postId,
          commentId: comment['id'] as String?,
        );
      }
    } catch (_) {
      if (mounted) {
        AppUtils.showSnackBar(
          context,
          AppConstants.errorLikeComment,
          isError: true,
        );
      }
    }
  }

  List<Map<String, dynamic>> _toggleLikeInTree(
    List<Map<String, dynamic>> comments,
    dynamic targetId,
    String uid,
    void Function(bool) onResult,
  ) {
    return comments.map((comment) {
      if (comment['id'] == targetId) {
        final likedBy = List<String>.from(comment['likedBy'] ?? []);
        int likes = (comment['likes'] as num?)?.toInt() ?? 0;
        if (likedBy.contains(uid)) {
          likedBy.remove(uid);
          likes = (likes - 1).clamp(0, 999999999);
          onResult(false);
        } else {
          likedBy.add(uid);
          likes++;
          onResult(true);
        }
        return {...comment, 'likedBy': likedBy, 'likes': likes};
      } else if (comment['replies'] is List &&
          (comment['replies'] as List).isNotEmpty) {
        return {
          ...comment,
          'replies': _toggleLikeInTree(
            List<Map<String, dynamic>>.from(comment['replies']),
            targetId,
            uid,
            onResult,
          ),
        };
      }
      return comment;
    }).toList();
  }

  void _navigateToReplyScreen(Map<String, dynamic> comment) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (context) =>
                HomeReplyScreen(postId: widget.postId, parentComment: comment),
      ),
    );
  }

  @override
  void dispose() {
    _commentController.dispose();
    _commentFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Comments'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 1,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: StreamBuilder<DocumentSnapshot>(
                stream:
                    _firestore
                        .collection('posts')
                        .doc(widget.postId)
                        .snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Center(
                      child: Text('Could not load comments.'),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (!snapshot.data!.exists) {
                    return const Center(child: Text('Post no longer exists.'));
                  }

                  final data =
                      (snapshot.data!.data() as Map<String, dynamic>?) ?? {};
                  final comments = List<Map<String, dynamic>>.from(
                    data['comments'] ?? [],
                  );

                  comments.sort((a, b) {
                    final timeA = _safeParseDate(a['timestamp']);
                    final timeB = _safeParseDate(b['timestamp']);
                    return timeB.compareTo(timeA);
                  });

                  final flattenedComments = CommentManager.flattenComments(
                    comments,
                  );

                  if (flattenedComments.isEmpty) {
                    return const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.chat_bubble_outline,
                            size: 64,
                            color: Colors.grey,
                          ),
                          SizedBox(height: 16),
                          Text(
                            'No comments yet',
                            style: TextStyle(fontSize: 16, color: Colors.grey),
                          ),
                          Text(
                            'Be the first to comment!',
                            style: TextStyle(color: Colors.grey),
                          ),
                        ],
                      ),
                    );
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.only(top: 8, bottom: 20),
                    itemCount: flattenedComments.length,
                    itemBuilder: (context, index) {
                      final comment = flattenedComments[index];
                      final timestamp = _safeParseDate(comment['timestamp']);
                      final isLiked = List<String>.from(
                        comment['likedBy'] ?? [],
                      ).contains(_currentUser?.uid);
                      final likes = (comment['likes'] as num?)?.toInt() ?? 0;
                      final depth =
                          (comment['displayDepth'] as num?)?.toInt() ?? 0;
                      final replyCount =
                          (comment['replyCount'] as num?)?.toInt() ?? 0;
                      final hasReplies = replyCount > 0;
                      final isExpanded = comment['isExpanded'] == true;

                      if (depth > 0 &&
                          !_isParentExpanded(flattenedComments, index)) {
                        return const SizedBox.shrink();
                      }

                      return HomeCommentTile(
                        comment: comment,
                        timestamp: timestamp,
                        isLiked: isLiked,
                        likes: likes,
                        depth: depth,
                        hasReplies: hasReplies,
                        isExpanded: isExpanded,
                        replyCount: replyCount,
                        onLike: () => _toggleCommentLike(comment),
                        onReply: () => _navigateToReplyScreen(comment),
                        onToggleExpansion:
                            () => _toggleCommentExpansion(comment),
                      );
                    },
                  );
                },
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Colors.grey.shade300)),
                boxShadow: [
                  BoxShadow(
                    offset: const Offset(0, -2),
                    blurRadius: 6,
                    color: Colors.black.withValues(alpha: 0.06),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _commentController,
                      focusNode: _commentFocusNode,
                      maxLength: AppConstants.maxCommentLength,
                      buildCounter:
                          (
                            _, {
                            required currentLength,
                            required isFocused,
                            maxLength,
                          }) => null,
                      decoration: InputDecoration(
                        hintText: 'Write a comment...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                        filled: true,
                        fillColor: Colors.grey.shade100,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _addComment(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _isSubmitting
                      ? const Padding(
                        padding: EdgeInsets.all(8.0),
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                      )
                      : IconButton(
                        icon: const Icon(Icons.send, color: Colors.blue),
                        onPressed: _addComment,
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _isParentExpanded(List<Map<String, dynamic>> comments, int index) {
    final int currentDepth =
        (comments[index]['displayDepth'] as num?)?.toInt() ?? 0;
    for (int i = index - 1; i >= 0; i--) {
      if (((comments[i]['displayDepth'] as num?)?.toInt() ?? 0) ==
          currentDepth - 1) {
        return comments[i]['isExpanded'] == true;
      }
    }
    return false;
  }
}

class HomeReplyScreen extends StatefulWidget {
  final String postId;
  final Map<String, dynamic> parentComment;

  const HomeReplyScreen({
    super.key,
    required this.postId,
    required this.parentComment,
  });

  @override
  State<HomeReplyScreen> createState() => _HomeReplyScreenState();
}

class _HomeReplyScreenState extends State<HomeReplyScreen> {
  final TextEditingController _replyController = TextEditingController();
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FocusNode _replyFocusNode = FocusNode();
  bool _isSubmitting = false;

  User? get _currentUser => FirebaseAuth.instance.currentUser;

  Future<void> _addReply() async {
    final user = _currentUser;
    final text = _replyController.text.trim();
    if (text.isEmpty || _isSubmitting) return;
    if (user == null) {
      if (mounted) {
        AppUtils.showSnackBar(
          context,
          'Please sign in to reply.',
          isError: true,
        );
      }
      return;
    }

    if (AppUtils.isTextTooLong(text, AppConstants.maxCommentLength)) {
      if (mounted) {
        AppUtils.showSnackBar(
          context,
          'Reply is too long. Maximum ${AppConstants.maxCommentLength} characters allowed.',
          isError: true,
        );
      }
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final userDoc = await _firestore.collection('users').doc(user.uid).get();
      final userData = userDoc.data() ?? {};
      final String profilePictureUrl =
          (userData['profilePictureUrl'] as String?) ?? '';
      final String fullName =
          (userData['fullName'] as String?) ??
          user.displayName ??
          user.email?.split('@')[0] ??
          'User';

      final reply = CommentManager.createComment(
        text: text,
        userId: user.uid,
        userName: fullName,
        userEmail: user.email ?? '',
        profilePictureUrl: profilePictureUrl,
        parentCommentId: widget.parentComment['id'] as String?,
        depth: ((widget.parentComment['depth'] as num?)?.toInt() ?? 0) + 1,
      );

      await CommentManager.addCommentToPost(
        postId: widget.postId,
        comment: reply,
        triggeredByUserId: user.uid,
      );

      _replyController.clear();
      if (!mounted) return;
      AppUtils.showSnackBar(context, 'Reply added!');
      Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        AppUtils.showSnackBar(
          context,
          'Failed to add reply. Please try again.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _toggleReplyLike(Map<String, dynamic> reply) async {
    final user = _currentUser;
    if (user == null) {
      if (mounted) {
        AppUtils.showSnackBar(
          context,
          'Please sign in to like replies.',
          isError: true,
        );
      }
      return;
    }

    try {
      final postRef = _firestore.collection('posts').doc(widget.postId);
      bool becameLiked = false;

      await _firestore.runTransaction((tx) async {
        final postDoc = await tx.get(postRef);
        if (!postDoc.exists) return;
        final currentComments = List<Map<String, dynamic>>.from(
          (postDoc.data() ?? {})['comments'] ?? [],
        );
        final updated = _toggleLikeInTree(
          currentComments,
          reply['id'],
          user.uid,
          (liked) => becameLiked = liked,
        );
        tx.update(postRef, {'comments': updated});
      });

      final targetUid = (reply['userId'] as String?) ?? '';
      if (becameLiked && targetUid.isNotEmpty && targetUid != user.uid) {
        await NotificationManager.sendNotification(
          type: AppConstants.notificationLikeComment,
          targetUserId: targetUid,
          triggeredByUserId: user.uid,
          postId: widget.postId,
          commentId: reply['id'] as String?,
        );
      }
    } catch (_) {
      if (mounted) {
        AppUtils.showSnackBar(
          context,
          AppConstants.errorLikeComment,
          isError: true,
        );
      }
    }
  }

  List<Map<String, dynamic>> _toggleLikeInTree(
    List<Map<String, dynamic>> comments,
    dynamic targetId,
    String uid,
    void Function(bool) onResult,
  ) {
    return comments.map((comment) {
      if (comment['id'] == targetId) {
        final likedBy = List<String>.from(comment['likedBy'] ?? []);
        int likes = (comment['likes'] as num?)?.toInt() ?? 0;
        if (likedBy.contains(uid)) {
          likedBy.remove(uid);
          likes = (likes - 1).clamp(0, 999999999);
          onResult(false);
        } else {
          likedBy.add(uid);
          likes++;
          onResult(true);
        }
        return {...comment, 'likedBy': likedBy, 'likes': likes};
      } else if (comment['replies'] is List &&
          (comment['replies'] as List).isNotEmpty) {
        return {
          ...comment,
          'replies': _toggleLikeInTree(
            List<Map<String, dynamic>>.from(comment['replies']),
            targetId,
            uid,
            onResult,
          ),
        };
      }
      return comment;
    }).toList();
  }

  @override
  void dispose() {
    _replyController.dispose();
    _replyFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final parentAvatar =
        (widget.parentComment['profilePictureUrl'] as String?) ?? '';
    final parentName =
        (widget.parentComment['userName'] as String?) ?? 'Unknown User';
    final parentText = (widget.parentComment['text'] as String?) ?? '';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reply'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 1,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.grey.shade50,
                border: Border(bottom: BorderSide(color: Colors.grey.shade300)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 16,
                        backgroundImage:
                            parentAvatar.isNotEmpty
                                ? CachedNetworkImageProvider(parentAvatar)
                                : null,
                        backgroundColor: Colors.blueGrey.shade300,
                        child:
                            parentAvatar.isEmpty
                                ? Text(
                                  parentName.isNotEmpty
                                      ? parentName[0].toUpperCase()
                                      : 'U',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                  ),
                                )
                                : null,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        parentName,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  LinkableText(
                    text: parentText,
                    style: const TextStyle(fontSize: 14, height: 1.4),
                  ),
                ],
              ),
            ),
            Expanded(
              child: StreamBuilder<DocumentSnapshot>(
                stream:
                    _firestore
                        .collection('posts')
                        .doc(widget.postId)
                        .snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Center(child: Text('Could not load replies.'));
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  final docData =
                      (snapshot.data!.data() as Map<String, dynamic>?) ?? {};
                  final comments = List<Map<String, dynamic>>.from(
                    docData['comments'] ?? [],
                  );
                  final parentComment = _findCommentWithReplies(
                    comments,
                    widget.parentComment['id'] as String?,
                  );
                  final replies = List<Map<String, dynamic>>.from(
                    parentComment?['replies'] ?? [],
                  );

                  replies.sort((a, b) {
                    final timeA = _safeParseDate(a['timestamp']);
                    final timeB = _safeParseDate(b['timestamp']);
                    return timeB.compareTo(timeA);
                  });

                  if (replies.isEmpty) {
                    return const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.chat_bubble_outline,
                            size: 48,
                            color: Colors.grey,
                          ),
                          SizedBox(height: 12),
                          Text(
                            'No replies yet',
                            style: TextStyle(color: Colors.grey),
                          ),
                        ],
                      ),
                    );
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.only(top: 8, bottom: 20),
                    itemCount: replies.length,
                    itemBuilder: (context, index) {
                      final reply = replies[index];
                      final timestamp = _safeParseDate(reply['timestamp']);
                      final isLiked = List<String>.from(
                        reply['likedBy'] ?? [],
                      ).contains(_currentUser?.uid);
                      final likes = (reply['likes'] as num?)?.toInt() ?? 0;

                      return HomeCommentTile(
                        comment: reply,
                        timestamp: timestamp,
                        isLiked: isLiked,
                        likes: likes,
                        depth: 1,
                        hasReplies: false,
                        isExpanded: false,
                        replyCount: 0,
                        onLike: () => _toggleReplyLike(reply),
                        onReply: () {},
                        onToggleExpansion: () {},
                        showReplyButton: false,
                      );
                    },
                  );
                },
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Colors.grey.shade300)),
                boxShadow: [
                  BoxShadow(
                    offset: const Offset(0, -2),
                    blurRadius: 6,
                    color: Colors.black.withValues(alpha: 0.06),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _replyController,
                      focusNode: _replyFocusNode,
                      maxLength: AppConstants.maxCommentLength,
                      buildCounter:
                          (
                            _, {
                            required currentLength,
                            required isFocused,
                            maxLength,
                          }) => null,
                      decoration: InputDecoration(
                        hintText: 'Write a reply...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                        filled: true,
                        fillColor: Colors.grey.shade100,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _addReply(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _isSubmitting
                      ? const Padding(
                        padding: EdgeInsets.all(8.0),
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                      )
                      : IconButton(
                        icon: const Icon(Icons.send, color: Colors.blue),
                        onPressed: _addReply,
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Map<String, dynamic>? _findCommentWithReplies(
    List<Map<String, dynamic>> comments,
    String? commentId,
  ) {
    if (commentId == null) return null;
    for (final comment in comments) {
      if (comment['id'] == commentId) return comment;
      if (comment['replies'] is List &&
          (comment['replies'] as List).isNotEmpty) {
        final found = _findCommentWithReplies(
          List<Map<String, dynamic>>.from(comment['replies']),
          commentId,
        );
        if (found != null) return found;
      }
    }
    return null;
  }
}

class HomeCommentTile extends StatelessWidget {
  final Map<String, dynamic> comment;
  final DateTime timestamp;
  final bool isLiked;
  final int likes;
  final int depth;
  final bool hasReplies;
  final bool isExpanded;
  final int replyCount;
  final VoidCallback onLike;
  final VoidCallback onReply;
  final VoidCallback onToggleExpansion;
  final bool showReplyButton;

  const HomeCommentTile({
    super.key,
    required this.comment,
    required this.timestamp,
    required this.isLiked,
    required this.likes,
    required this.depth,
    required this.hasReplies,
    required this.isExpanded,
    required this.replyCount,
    required this.onLike,
    required this.onReply,
    required this.onToggleExpansion,
    this.showReplyButton = true,
  });

  String _formatCount(int count) {
    if (count < 1000) return count.toString();
    if (count < 1000000) return '${(count / 1000).toStringAsFixed(1)}K';
    return '${(count / 1000000).toStringAsFixed(1)}M';
  }

  @override
  Widget build(BuildContext context) {
    final leftPadding = (12.0 + (depth * 16.0)).clamp(12.0, 76.0);
    final avatarUrl = (comment['profilePictureUrl'] as String?) ?? '';
    final userName = (comment['userName'] as String?) ?? 'Unknown User';
    final text = (comment['text'] as String?) ?? '';

    return Container(
      margin: EdgeInsets.only(left: leftPadding, right: 12, top: 4, bottom: 4),
      child: Card(
        elevation: 1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundImage:
                        avatarUrl.isNotEmpty
                            ? CachedNetworkImageProvider(avatarUrl)
                            : null,
                    backgroundColor: Colors.blueGrey.shade300,
                    child:
                        avatarUrl.isEmpty
                            ? Text(
                              userName.isNotEmpty
                                  ? userName[0].toUpperCase()
                                  : 'U',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            )
                            : null,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          userName,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          DateFormat('MMM d, h:mm a').format(timestamp),
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              LinkableText(
                text: text,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: Colors.black87,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  IconButton(
                    icon: Icon(
                      isLiked ? Icons.favorite : Icons.favorite_border,
                      size: 18,
                      color: isLiked ? Colors.red : Colors.grey,
                    ),
                    onPressed: onLike,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 34,
                      minHeight: 34,
                    ),
                  ),
                  Text(
                    likes > 0 ? _formatCount(likes) : '',
                    style: TextStyle(
                      fontSize: 12,
                      color: isLiked ? Colors.red : Colors.grey,
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (showReplyButton)
                    InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: onReply,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.blue.shade50,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.reply,
                              size: 15,
                              color: Colors.blue.shade700,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Reply',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.blue.shade700,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(width: 10),
                  if (hasReplies && showReplyButton)
                    InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: onToggleExpansion,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color:
                              isExpanded
                                  ? Colors.blue.shade100
                                  : Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '$replyCount ${replyCount == 1 ? 'reply' : 'replies'}',
                              style: TextStyle(
                                fontSize: 12,
                                color:
                                    isExpanded
                                        ? Colors.blue.shade700
                                        : Colors.grey.shade700,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              isExpanded
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                              size: 15,
                              color:
                                  isExpanded
                                      ? Colors.blue.shade700
                                      : Colors.grey.shade700,
                            ),
                          ],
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
  }
}
