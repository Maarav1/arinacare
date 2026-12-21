
import 'dart:convert';

import 'package:arina_cave/screens/post_detail_screen.dart';
import 'package:arina_cave/services/ad_service.dart';
import 'package:arina_cave/widgets/ad_banner.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

// ----------------------- Constants -----------------------
class NewsConstants {
  static const int postsPerPage = 15;
  static const int maxPostLength = 2000;
  static const int maxCommentLength = 500;
  static const Duration refreshDuration = Duration(seconds: 30);
  static const Duration adInterval = Duration(minutes: 5);

  static const String errorGeneric = 'Something went wrong. Please try again.';
  static const String errorNetwork = 'Please check your internet connection.';
  static const String errorPostCreate = 'Failed to create post.';
  static const String errorImageUpload = 'Failed to upload image.';
  static const String errorLike = 'Failed to like post.';
  static const String errorComment = 'Failed to add comment.';
  static const String errorDelete = 'Failed to delete post.';
  static const String errorShare = 'Failed to share post.';

  static const String successPostCreate = 'Post created successfully!';
  static const String successPostDelete = 'Post deleted successfully!';
  static const String successComment = 'Comment added!';
  static const String successShare = 'Link copied to clipboard!';
}

// ----------------------- Safe Helpers -----------------------
DateTime _safeParseDate(dynamic raw) {
  if (raw is Timestamp) return raw.toDate();
  if (raw is DateTime) return raw;
  if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
  if (raw is String && raw.isNotEmpty) {
    return DateTime.tryParse(raw) ?? DateTime.now();
  }
  return DateTime.now();
}

String _formatRelativeTime(DateTime date) {
  final diff = DateTime.now().difference(date);
  if (diff.inDays > 365) return '${(diff.inDays / 365).floor()}y ago';
  if (diff.inDays > 30) return '${(diff.inDays / 30).floor()}mo ago';
  if (diff.inDays > 0) return '${diff.inDays}d ago';
  if (diff.inHours > 0) return '${diff.inHours}h ago';
  if (diff.inMinutes > 0) return '${diff.inMinutes}m ago';
  return 'Just now';
}

String _formatCompactCount(int count) {
  if (count < 1000) return count.toString();
  if (count < 1000000) return '${(count / 1000).toStringAsFixed(1)}K';
  return '${(count / 1000000).toStringAsFixed(1)}M';
}

// ----------------------- Responsive Wrapper -----------------------
class ResponsiveWrapper extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const ResponsiveWrapper({
    super.key,
    required this.child,
    this.maxWidth = 900,
  });

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb) return child;

    return Center(
      child: Container(
        constraints: BoxConstraints(maxWidth: maxWidth),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: child,
      ),
    );
  }
}

// ----------------------- Linkable Text Widget -----------------------
class LinkableText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final TextAlign textAlign;
  final bool selectable;

  const LinkableText({
    super.key,
    required this.text,
    this.style,
    this.textAlign = TextAlign.start,
    this.selectable = true,
  });

  Future<void> _openLink(LinkableElement link) async {
    final uri = Uri.tryParse(link.url);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final defaultStyle = style ??
        const TextStyle(fontSize: 15.5, height: 1.45, color: Colors.black87);
    final linkStyle = TextStyle(
      color: Colors.blue.shade700,
      decoration: TextDecoration.underline,
    );

    if (selectable) {
      return SelectableLinkify(
        text: text,
        onOpen: _openLink,
        style: defaultStyle,
        textAlign: textAlign,
        linkStyle: linkStyle,
      );
    }

    return Linkify(
      text: text,
      onOpen: _openLink,
      style: defaultStyle,
      textAlign: textAlign,
      linkStyle: linkStyle,
    );
  }
}

// ----------------------- NewsScreen (Deep-link Entry) -----------------------
class NewsScreen extends StatefulWidget {
  const NewsScreen({super.key});

  @override
  State<NewsScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<NewsScreen> {
  @override
  void initState() {
    super.initState();
    _handleInitialLink();
  }

  void _handleInitialLink() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final postId = Uri.base.queryParameters['post'];
      if (postId != null && postId.isNotEmpty) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => PostDetailScreen(postId: postId),
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return const NewsFeedScreen();
  }
}

// ----------------------- NewsFeedScreen -----------------------
class NewsFeedScreen extends StatefulWidget {
  const NewsFeedScreen({super.key});

  @override
  NewsFeedScreenState createState() => NewsFeedScreenState();
}

class NewsFeedScreenState extends State<NewsFeedScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  final ScrollController _scrollController = ScrollController();
  final List<DocumentSnapshot> _posts = [];
  bool _isLoading = false;
  bool _hasMore = true;
  bool _hasError = false;
  DocumentSnapshot? _lastDocument;
  int _navigationCount = 0;
  DateTime? _lastAdShown;

 @override
  void initState() {
    super.initState();
    _loadInitialPosts();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _maybeShowInterstitial() {
    if (kIsWeb) return;
    _navigationCount++;
    if (_navigationCount % 4 != 0) return;

    final now = DateTime.now();
    if (_lastAdShown != null &&
        now.difference(_lastAdShown!).inSeconds < 60) {
      return;
    }
    _lastAdShown = now;
    AdService.instance.showInterstitialAd();
  }

  Future<void> _loadInitialPosts() async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      final snap = await _firestore
          .collection('posts')
          .orderBy('timestamp', descending: true)
          .limit(NewsConstants.postsPerPage)
          .get();

      if (!mounted) return;
      setState(() {
        _posts
          ..clear()
          ..addAll(snap.docs);
        _lastDocument = snap.docs.isNotEmpty ? snap.docs.last : null;
        _hasMore = snap.docs.length == NewsConstants.postsPerPage;
      });
      if (!kIsWeb) {
        AdService.instance.preloadInterstitial();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _hasError = true);
        _showError(NewsConstants.errorGeneric);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadMorePosts() async {
    if (_isLoading || !_hasMore || _lastDocument == null) return;
    setState(() => _isLoading = true);

    try {
      final snap = await _firestore
          .collection('posts')
          .orderBy('timestamp', descending: true)
          .startAfterDocument(_lastDocument!)
          .limit(NewsConstants.postsPerPage)
          .get();

      if (!mounted) return;
      setState(() {
        _posts.addAll(snap.docs);
        if (snap.docs.isNotEmpty) {
          _lastDocument = snap.docs.last;
        }
        _hasMore = snap.docs.length == NewsConstants.postsPerPage;
      });
    } catch (e) {
      if (mounted) _showError(NewsConstants.errorGeneric);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _refreshPosts() => _loadInitialPosts();

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 250) {
      if (_hasMore && !_isLoading) {
        _loadMorePosts();
      }
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red.shade700,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showSuccess(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.green.shade700,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _navigateToCreatePost() async {
    if (_auth.currentUser == null) {
      _showError('Please sign in to create a post.');
      return;
    }

    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (context) => const CreatePostScreen()),
    );

    if (created == true && mounted) {
      await _loadInitialPosts();
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeOut,
        );
      }
      _maybeShowInterstitial();
    }
  }

  void _navigateToUserProfile(String userId) {
    if (userId.isEmpty) return;
    _maybeShowInterstitial();
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => UserProfileScreen(userId: userId)),
    );
  }

  void _navigateToComments(String postId) {
    _maybeShowInterstitial();
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => CommentsScreen(postId: postId)),
    );
  }

  Future<void> _sharePost(DocumentSnapshot post) async {
    try {
      final postId = post.id;
      final shareLink = 'https://maarav1.github.io/denis-marav/post/$postId';
      await Clipboard.setData(ClipboardData(text: shareLink));
      await SharePlus.instance.share(
        ShareParams(text: 'Check out this post: $shareLink'),
      );
      _showSuccess(NewsConstants.successShare);
    } catch (e) {
      _showError(NewsConstants.errorShare);
    }
  }

  Future<void> _deletePost(DocumentSnapshot post) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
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
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await _firestore.collection('posts').doc(post.id).delete();

      if (mounted) {
        setState(() {
          _posts.removeWhere((p) => p.id == post.id);
        });
        _showSuccess(NewsConstants.successPostDelete);
      }
    } catch (e) {
      _showError(NewsConstants.errorDelete);
    }
  }

  Future<void> _toggleLike(DocumentSnapshot post) async {
    try {
      final user = _auth.currentUser;
      if (user == null) {
        _showError('Please sign in to like posts.');
        return;
      }

      final postRef = _firestore.collection('posts').doc(post.id);
      await _firestore.runTransaction((tx) async {
        final snapshot = await tx.get(postRef);
        if (!snapshot.exists) return;
        final data = snapshot.data() ?? {};
        final likedBy = List<String>.from(data['likedBy'] ?? []);
        int likes = (data['likes'] as num?)?.toInt() ?? 0;

        if (likedBy.contains(user.uid)) {
          likedBy.remove(user.uid);
          likes = (likes - 1).clamp(0, 999999999);
        } else {
          likedBy.add(user.uid);
          likes = likes + 1;
        }

        tx.update(postRef, {
          'likedBy': likedBy,
          'likes': likes,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
    } catch (e) {
      _showError(NewsConstants.errorLike);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scaffold = Scaffold(
      backgroundColor: const Color(0xFFF0F2F5),
      appBar: AppBar(
        title: const Text(
          'Arina Feed',
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        backgroundColor: Colors.blue.shade700,
        foregroundColor: Colors.white,
        elevation: 1,
        actions: [
          IconButton(
            onPressed: _refreshPosts,
            icon: const Icon(Icons.refresh, color: Colors.white),
            tooltip: 'Refresh',
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _navigateToCreatePost,
        backgroundColor: Colors.blue.shade600,
        foregroundColor: Colors.white,
        tooltip: 'Create Post',
        child: const Icon(Icons.add),
      ),
      body: SafeArea(
        child: ResponsiveWrapper(
          maxWidth: 600,
          child: Column(
            children: [
              Expanded(child: _buildBody()),
              if (!kIsWeb) const AdBanner(),
            ],
          ),
        ),
      ),
    );

    return scaffold;
  }

  Widget _buildBody() {
    if (_isLoading && _posts.isEmpty) {
      return _buildLoadingState();
    }
    if (_hasError && _posts.isEmpty) {
      return _buildErrorState();
    }
    if (_posts.isEmpty) {
      return _buildEmptyState();
    }

    return RefreshIndicator(
      onRefresh: _refreshPosts,
      child: ListView.builder(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 6, bottom: 88),
        itemCount: _posts.length + (_hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= _posts.length) return _buildLoadingTile();
          final doc = _posts[index];
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: PostCard(
              key: ValueKey(doc.id),
              post: doc,
              currentUserId: _auth.currentUser?.uid ?? '',
              onDelete: () => _deletePost(doc),
              onLike: () => _toggleLike(doc),
              onComment: () => _navigateToComments(doc.id),
              onShare: () => _sharePost(doc),
              onProfileTap: _navigateToUserProfile,
            ),
          );
        },
      ),
    );
  }

  Widget _buildLoadingState() {
    return const Center(
      child: CircularProgressIndicator(color: Colors.blue),
    );
  }

  Widget _buildLoadingTile() {
    return const Padding(
      padding: EdgeInsets.all(16.0),
      child: Center(child: CircularProgressIndicator(color: Colors.blue)),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.cloud_off, size: 72, color: Colors.grey.shade500),
            const SizedBox(height: 16),
            const Text(
              'Could not load posts',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              NewsConstants.errorNetwork,
              style: TextStyle(color: Colors.grey.shade400),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _refreshPosts,
              icon: const Icon(Icons.refresh),
              label: const Text('Try Again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.feed_outlined, size: 80, color: Colors.grey.shade500),
            const SizedBox(height: 16),
            const Text(
              'No posts yet',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Be the first to share something!',
              style: TextStyle(color: Colors.grey.shade400),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Create Post'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blue.shade600,
                foregroundColor: Colors.white,
              ),
              onPressed: _navigateToCreatePost,
            ),
          ],
        ),
      ),
    );
  }
}

// ----------------------- PostCard Widget -----------------------
class PostCard extends StatefulWidget {
  final DocumentSnapshot post;
  final String currentUserId;
  final VoidCallback onLike;
  final VoidCallback onComment;
  final VoidCallback onShare;
  final VoidCallback onDelete;
  final void Function(String userId) onProfileTap;

  const PostCard({
    super.key,
    required this.post,
    required this.currentUserId,
    required this.onLike,
    required this.onComment,
    required this.onShare,
    required this.onDelete,
    required this.onProfileTap,
  });

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  Map<String, dynamic> _userData = {};
  bool _localLiked = false;
  int _localLikes = 0;

  Map<String, dynamic> get _postData =>
      (widget.post.data() as Map<String, dynamic>?) ?? {};

  @override
  void initState() {
    super.initState();
    _syncFromWidget();
    _fetchUser();
  }

  @override
  void didUpdateWidget(covariant PostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post != widget.post ||
        oldWidget.currentUserId != widget.currentUserId) {
      _syncFromWidget();
      final oldUid = (oldWidget.post.data() as Map<String, dynamic>?)?['userId'];
      final newUid = _postData['userId'];
      if (oldUid != newUid) {
        _fetchUser();
      }
    }
  }

  void _syncFromWidget() {
    _localLiked = _isPostLiked();
    _localLikes = (_postData['likes'] as num?)?.toInt() ?? 0;
  }

  Future<void> _fetchUser() async {
    try {
      final userId = (_postData['userId'] as String?) ?? '';
      if (userId.isEmpty) return;
      final doc = await _firestore.collection('users').doc(userId).get();
      if (doc.exists && mounted && doc.data() != null) {
        setState(() {
          _userData = doc.data()!;
        });
      }
    } catch (_) {}
  }

  bool _isPostLiked() {
    if (widget.currentUserId.isEmpty) return false;
    final likedBy = List<String>.from(_postData['likedBy'] ?? []);
    return likedBy.contains(widget.currentUserId);
  }

  int _countAllComments(List<Map<String, dynamic>> comments) {
    int total = 0;
    for (final c in comments) {
      total++;
      final replies = c['replies'];
      if (replies is List && replies.isNotEmpty) {
        total += _countAllComments(List<Map<String, dynamic>>.from(replies));
      }
    }
    return total;
  }

  void _openFullImage(BuildContext context, String imageUrl) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.92),
      builder: (ctx) => Dialog.fullscreen(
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
    final data = _postData;
    final timestamp = data['timestamp'] as Timestamp?;
    final content = (data['content'] as String?) ?? '';
    final imageUrl = (data['imageUrl'] as String?) ?? '';
    final postUserId = (data['userId'] as String?) ?? '';
    final comments = List<Map<String, dynamic>>.from(data['comments'] ?? []);
    final userName =
        (_userData['fullName'] as String?) ??
        (data['userName'] as String?) ??
        'User';
    final profileImageUrl = (_userData['profilePictureUrl'] as String?) ?? '';
    final isOnline = (_userData['isOnline'] as bool?) ?? false;
    final totalComments = _countAllComments(comments);

    return Card(
      color: Colors.white,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 14),
              leading: GestureDetector(
                onTap: () => widget.onProfileTap(postUserId),
                child: Stack(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundImage: profileImageUrl.isNotEmpty
                          ? CachedNetworkImageProvider(profileImageUrl)
                          : null,
                      backgroundColor: Colors.blueGrey.shade300,
                      child: profileImageUrl.isEmpty
                          ? Text(
                              userName.isNotEmpty
                                  ? userName[0].toUpperCase()
                                  : 'U',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            )
                          : null,
                    ),
                    if (isOnline)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: Colors.green,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              title: GestureDetector(
                onTap: () => widget.onProfileTap(postUserId),
                child: Text(
                  userName,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: Colors.black87,
                  ),
                ),
              ),
              subtitle: Text(
                timestamp != null
                    ? _formatRelativeTime(timestamp.toDate())
                    : 'Just now',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
              ),
              trailing: PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, color: Colors.black54),
                onSelected: (v) {
                  if (v == 'delete') widget.onDelete();
                  if (v == 'share') widget.onShare();
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'share',
                    child: Row(
                      children: [
                        Icon(Icons.share, size: 20),
                        SizedBox(width: 8),
                        Text('Share'),
                      ],
                    ),
                  ),
                  if (postUserId.isNotEmpty &&
                      postUserId == widget.currentUserId)
                    const PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(Icons.delete, color: Colors.red, size: 20),
                          SizedBox(width: 8),
                          Text('Delete', style: TextStyle(color: Colors.red)),
                        ],
                      ),
                    ),
                ],
              ),
            ),

            if (content.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: LinkableText(text: content),
              ),

            if (imageUrl.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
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
                              child: Center(
                                child: Icon(
                                  Icons.broken_image,
                                  size: 48,
                                  color: Colors.grey,
                                ),
                              ),
                            ),
                      ),
                    ),
                  ),
                ),
              ),

            const SizedBox(height: 6),
            const Divider(height: 1, indent: 12, endIndent: 12),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: Row(
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () {
                      if (widget.currentUserId.isEmpty) {
                        widget.onLike();
                        return;
                      }
                      HapticFeedback.selectionClick();
                      setState(() {
                        if (_localLiked) {
                          _localLikes = (_localLikes - 1).clamp(0, 999999999);
                        } else {
                          _localLikes++;
                        }
                        _localLiked = !_localLiked;
                      });
                      widget.onLike();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _localLiked
                                ? Icons.favorite
                                : Icons.favorite_border,
                            color: _localLiked ? Colors.red : Colors.grey[700],
                            size: 22,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _formatCompactCount(_localLikes),
                            style: TextStyle(
                              color:
                                  _localLiked ? Colors.red : Colors.grey[700],
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: widget.onComment,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.comment_outlined,
                            color: Colors.grey[700],
                            size: 21,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _formatCompactCount(totalComments),
                            style: TextStyle(
                              color: Colors.grey[700],
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: widget.onShare,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.share_outlined,
                            color: Colors.grey[700],
                            size: 20,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Share',
                            style: TextStyle(
                              color: Colors.grey[700],
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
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
}

// ----------------------- CreatePostScreen -----------------------
class CreatePostScreen extends StatefulWidget {
  const CreatePostScreen({super.key});

  @override
  State<CreatePostScreen> createState() => _CreatePostScreenState();
}

class _CreatePostScreenState extends State<CreatePostScreen> {
  final TextEditingController _controller = TextEditingController();
  XFile? _pickedImage;
  Uint8List? _imageBytes;
  bool _isUploading = false;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    try {
      final pickedFile = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1920,
        maxHeight: 1080,
        imageQuality: 85,
      );
      if (pickedFile != null) {
        final bytes = await pickedFile.readAsBytes();
        if (mounted) {
          setState(() {
            _pickedImage = pickedFile;
            _imageBytes = bytes;
          });
        }
      }
    } catch (e) {
      _showError('Failed to pick image');
    }
  }

  Future<Map<String, dynamic>> _getCloudinarySignature() async {
    try {
      final callable = FirebaseFunctions.instance.httpsCallable(
        'generateCloudinarySignature',
      );
      final result = await callable().timeout(const Duration(seconds: 25));
      return Map<String, dynamic>.from(result.data as Map);
    } catch (_) {
      const functionsUrl =
          'https://us-central1-lifematters-c466d.cloudfunctions.net/generateCloudinarySignature';
      final response = await http
          .post(
            Uri.parse(functionsUrl),
            headers: {'Content-Type': 'application/json'},
          )
          .timeout(const Duration(seconds: 25));

      if (response.statusCode != 200) {
        throw Exception('Signature server error (${response.statusCode})');
      }
      final decoded = json.decode(response.body) as Map<String, dynamic>;
      if (decoded['success'] == false) {
        throw Exception(decoded['error'] ?? 'Signature denied');
      }
      return decoded;
    }
  }

  Future<String?> _uploadImage() async {
    if (_pickedImage == null || _imageBytes == null) return '';

    try {
      if (_imageBytes!.lengthInBytes > 5 * 1024 * 1024) {
        _showError('Image must be less than 5MB.');
        return null;
      }

      final sigData = await _getCloudinarySignature();
      final signature = sigData['signature']?.toString() ?? '';
      final timestamp = sigData['timestamp']?.toString() ?? '';
      final apiKey = sigData['api_key']?.toString() ?? '';
      final cloudName = sigData['cloud_name']?.toString() ?? '';
      final folder = sigData['folder']?.toString() ?? '';

      if (signature.isEmpty ||
          timestamp.isEmpty ||
          apiKey.isEmpty ||
          cloudName.isEmpty) {
        throw Exception('Incomplete upload signature from server');
      }

      final uploadUrl =
          'https://api.cloudinary.com/v1_1/$cloudName/image/upload';

      final fileName =
          _pickedImage!.name.isNotEmpty ? _pickedImage!.name : 'post.jpg';

      final request =
          http.MultipartRequest('POST', Uri.parse(uploadUrl))
            ..fields['api_key'] = apiKey
            ..fields['timestamp'] = timestamp
            ..fields['signature'] = signature
            ..files.add(
              http.MultipartFile.fromBytes(
                'file',
                _imageBytes!,
                filename: fileName,
              ),
            );

      if (folder.isNotEmpty && folder != 'null') {
        request.fields['folder'] = folder;
      }

      final response = await request.send().timeout(
        const Duration(seconds: 30),
      );
      final responseData = await response.stream.bytesToString();
      final jsonResponse = json.decode(responseData) as Map<String, dynamic>;

      if (response.statusCode == 200 && jsonResponse['secure_url'] != null) {
        return jsonResponse['secure_url'] as String;
      }

      final cloudError =
          jsonResponse['error']?['message']?.toString() ??
          'HTTP ${response.statusCode}';
      throw Exception(cloudError);
    } catch (e) {
      _showError('Failed to upload image: $e');
      return null;
    }
  }

  Future<void> _submitPost() async {
    if (_controller.text.trim().isEmpty && _imageBytes == null) {
      _showError('Please add text or a photo');
      return;
    }
    if (_isUploading) return;

    final user = _auth.currentUser;
    if (user == null) {
      _showError('Please sign in to post');
      return;
    }

    setState(() => _isUploading = true);

    try {
      final imageUrl = await _uploadImage();
      // Abort if user selected an image and upload failed
      if (imageUrl == null) return;

      await _firestore.collection('posts').add({
        'content': _controller.text.trim(),
        'imageUrl': imageUrl,
        'userId': user.uid,
        'timestamp': FieldValue.serverTimestamp(),
        'likes': 0,
        'likedBy': [],
        'comments': [],
        'commentsCount': 0,
        'userName': user.displayName ?? 'User',
        'userEmail': user.email ?? '',
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (mounted) {
        _showSuccess(NewsConstants.successPostCreate);
        Navigator.pop(context, true);
      }
    } catch (e) {
      _showError(NewsConstants.errorPostCreate);
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.red.shade700),
    );
  }

  void _showSuccess(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.green.shade700),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Create Post'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 1,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _controller,
                maxLength: NewsConstants.maxPostLength,
                minLines: 4,
                maxLines: 10,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  hintText: "What's happening?",
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  contentPadding: const EdgeInsets.all(14),
                ),
              ),
              const SizedBox(height: 12),
              if (_imageBytes != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        _imageBytes!,
                        height: 250,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextButton.icon(
                      onPressed: _isUploading
                          ? null
                          : () => setState(() {
                                _pickedImage = null;
                                _imageBytes = null;
                              }),
                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                      label: const Text(
                        'Remove photo',
                        style: TextStyle(color: Colors.red),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  ElevatedButton.icon(
                    onPressed: _isUploading ? null : _pickImage,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Add Photo'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.grey.shade200,
                      foregroundColor: Colors.black87,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _isUploading ? null : _submitPost,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue.shade600,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: _isUploading
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.send),
                      label: Text(_isUploading ? 'Posting...' : 'Post'),
                    ),
                  ),
                ],
              ),
              if (_isUploading) ...[
                const SizedBox(height: 16),
                const LinearProgressIndicator(),
                const SizedBox(height: 8),
                const Text(
                  'Publishing your post...',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ----------------------- Comments Screen -----------------------
class CommentsScreen extends StatefulWidget {
  final String postId;

  const CommentsScreen({super.key, required this.postId});

  @override
  State<CommentsScreen> createState() => _CommentsScreenState();
}

class _CommentsScreenState extends State<CommentsScreen> {
  final TextEditingController _commentController = TextEditingController();
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FocusNode _commentFocusNode = FocusNode();
  bool _isSubmitting = false;

  User? get _currentUser => FirebaseAuth.instance.currentUser;

  String _generateCommentId() =>
      '${DateTime.now().microsecondsSinceEpoch}_${_currentUser?.uid ?? "u"}';

  Map<String, dynamic> _createComment({
    required String text,
    required String userId,
    required String userName,
    required String userEmail,
    required String profilePictureUrl,
    String? parentCommentId,
    int depth = 0,
  }) {
    return {
      'id': _generateCommentId(),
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
      'isExpanded': true,
    };
  }

  Future<void> _addComment() async {
    final text = _commentController.text.trim();
    final user = _currentUser;
    if (text.isEmpty || _isSubmitting) return;
    if (user == null) {
      _showError('Please sign in to comment.');
      return;
    }

    if (text.length > NewsConstants.maxCommentLength) {
      _showError(
        'Comment is too long (max ${NewsConstants.maxCommentLength} chars).',
      );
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

      final comment = _createComment(
        text: text,
        userId: user.uid,
        userName: fullName,
        userEmail: user.email ?? '',
        profilePictureUrl: profilePictureUrl,
      );

      final postRef = _firestore.collection('posts').doc(widget.postId);
      await _firestore.runTransaction((tx) async {
        final postDoc = await tx.get(postRef);
        if (!postDoc.exists) throw Exception('Post not found');
        final data = postDoc.data() ?? {};
        final currentComments = List<Map<String, dynamic>>.from(
          data['comments'] ?? [],
        );
        currentComments.add(comment);
        tx.update(postRef, {
          'comments': currentComments,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });

      _commentController.clear();
      _showSuccess(NewsConstants.successComment);
    } catch (e) {
      _showError(NewsConstants.errorComment);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _toggleCommentExpansion(Map<String, dynamic> comment) async {
    try {
      final postRef = _firestore.collection('posts').doc(widget.postId);
      final postDoc = await postRef.get();
      if (!postDoc.exists) return;

      final data = postDoc.data() ?? {};
      final currentComments = List<Map<String, dynamic>>.from(
        data['comments'] ?? [],
      );
      final updatedComments = _updateCommentExpansionInTree(
        currentComments,
        comment['id'],
        !(comment['isExpanded'] ?? false),
      );
      await postRef.update({'comments': updatedComments});
    } catch (e) {
      _showError('Failed to toggle replies');
    }
  }

  List<Map<String, dynamic>> _updateCommentExpansionInTree(
    List<Map<String, dynamic>> comments,
    dynamic commentId,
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

  List<Map<String, dynamic>> _flattenComments(
    List<Map<String, dynamic>> comments,
  ) {
    final List<Map<String, dynamic>> flattened = [];

    void addComments(List<Map<String, dynamic>> list, int currentDepth) {
      for (final comment in list) {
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

  Future<void> _toggleCommentLike(Map<String, dynamic> comment) async {
    final uid = _currentUser?.uid;
    if (uid == null) {
      _showError('Please sign in to like comments.');
      return;
    }

    try {
      final postRef = _firestore.collection('posts').doc(widget.postId);
      final postDoc = await postRef.get();
      if (!postDoc.exists) return;

      final currentComments = List<Map<String, dynamic>>.from(
        (postDoc.data() ?? {})['comments'] ?? [],
      );
      final updatedComments = _toggleLikeInTree(
        currentComments,
        comment['id'],
        uid,
      );
      await postRef.update({'comments': updatedComments});
    } catch (e) {
      _showError('Failed to like comment');
    }
  }

  List<Map<String, dynamic>> _toggleLikeInTree(
    List<Map<String, dynamic>> comments,
    dynamic targetId,
    String uid,
  ) {
    return comments.map((comment) {
      if (comment['id'] == targetId) {
        final likedBy = List<String>.from(comment['likedBy'] ?? []);
        int likes = (comment['likes'] as num?)?.toInt() ?? 0;
        if (likedBy.contains(uid)) {
          likedBy.remove(uid);
          likes = (likes - 1).clamp(0, 999999999);
        } else {
          likedBy.add(uid);
          likes++;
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
          ),
        };
      }
      return comment;
    }).toList();
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red.shade700),
    );
  }

  void _showSuccess(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.green.shade700),
    );
  }

  void _navigateToReplyScreen(Map<String, dynamic> comment) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ReplyScreen(
          postId: widget.postId,
          parentComment: comment,
        ),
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
                stream: _firestore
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

                  final docData =
                      snapshot.data!.data() as Map<String, dynamic>? ?? {};
                  final comments = List<Map<String, dynamic>>.from(
                    docData['comments'] ?? [],
                  );

                  comments.sort((a, b) {
                    final timeA = _safeParseDate(a['timestamp']);
                    final timeB = _safeParseDate(b['timestamp']);
                    return timeB.compareTo(timeA);
                  });

                  final flattenedComments = _flattenComments(comments);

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
                      final likes =
                          (comment['likes'] as num?)?.toInt() ?? 0;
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

                      return CommentTile(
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
                        onToggleExpansion: () =>
                            _toggleCommentExpansion(comment),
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
                      maxLength: NewsConstants.maxCommentLength,
                      buildCounter: (
                        _, {
                        required currentLength,
                        required isFocused,
                        maxLength,
                      }) =>
                          null,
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

// ----------------------- Reply Screen -----------------------
class ReplyScreen extends StatefulWidget {
  final String postId;
  final Map<String, dynamic> parentComment;

  const ReplyScreen({
    super.key,
    required this.postId,
    required this.parentComment,
  });

  @override
  State<ReplyScreen> createState() => _ReplyScreenState();
}

class _ReplyScreenState extends State<ReplyScreen> {
  final TextEditingController _replyController = TextEditingController();
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FocusNode _replyFocusNode = FocusNode();
  bool _isSubmitting = false;

  User? get _currentUser => FirebaseAuth.instance.currentUser;

  String _generateCommentId() =>
      '${DateTime.now().microsecondsSinceEpoch}_${_currentUser?.uid ?? "u"}';

  Map<String, dynamic> _createComment({
    required String text,
    required String userId,
    required String userName,
    required String userEmail,
    required String profilePictureUrl,
    String? parentCommentId,
    int depth = 0,
  }) {
    return {
      'id': _generateCommentId(),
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
      'isExpanded': true,
    };
  }

  Future<void> _addReply() async {
    final text = _replyController.text.trim();
    final user = _currentUser;
    if (text.isEmpty || _isSubmitting) return;
    if (user == null) {
      _showError('Please sign in to reply.');
      return;
    }

    if (text.length > NewsConstants.maxCommentLength) {
      _showError(
        'Reply is too long (max ${NewsConstants.maxCommentLength} chars).',
      );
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

      final reply = _createComment(
        text: text,
        userId: user.uid,
        userName: fullName,
        userEmail: user.email ?? '',
        profilePictureUrl: profilePictureUrl,
        parentCommentId: widget.parentComment['id'] as String?,
        depth: ((widget.parentComment['depth'] as num?)?.toInt() ?? 0) + 1,
      );

      final postRef = _firestore.collection('posts').doc(widget.postId);
      await _firestore.runTransaction((tx) async {
        final postDoc = await tx.get(postRef);
        if (!postDoc.exists) throw Exception('Post not found');
        final currentComments = List<Map<String, dynamic>>.from(
          (postDoc.data() ?? {})['comments'] ?? [],
        );
        final updatedComments = _addReplyToComment(currentComments, reply);
        tx.update(postRef, {
          'comments': updatedComments,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });

      _replyController.clear();
      _showSuccess('Reply added!');

      if (mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      _showError('Failed to add reply');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _toggleReplyLike(Map<String, dynamic> reply) async {
    final uid = _currentUser?.uid;
    if (uid == null) {
      _showError('Please sign in to like replies.');
      return;
    }

    try {
      final postRef = _firestore.collection('posts').doc(widget.postId);
      final postDoc = await postRef.get();
      if (!postDoc.exists) return;

      final currentComments = List<Map<String, dynamic>>.from(
        (postDoc.data() ?? {})['comments'] ?? [],
      );
      final updatedComments = _toggleLikeInTree(
        currentComments,
        reply['id'],
        uid,
      );
      await postRef.update({'comments': updatedComments});
    } catch (e) {
      _showError('Failed to like reply');
    }
  }

  List<Map<String, dynamic>> _toggleLikeInTree(
    List<Map<String, dynamic>> comments,
    dynamic targetId,
    String uid,
  ) {
    return comments.map((comment) {
      if (comment['id'] == targetId) {
        final likedBy = List<String>.from(comment['likedBy'] ?? []);
        int likes = (comment['likes'] as num?)?.toInt() ?? 0;
        if (likedBy.contains(uid)) {
          likedBy.remove(uid);
          likes = (likes - 1).clamp(0, 999999999);
        } else {
          likedBy.add(uid);
          likes++;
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
          ),
        };
      }
      return comment;
    }).toList();
  }

  List<Map<String, dynamic>> _addReplyToComment(
    List<Map<String, dynamic>> comments,
    Map<String, dynamic> newReply,
  ) {
    return comments.map((comment) {
      if (comment['id'] == newReply['parentCommentId']) {
        final replies = List<Map<String, dynamic>>.from(comment['replies'] ?? []);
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

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red.shade700),
    );
  }

  void _showSuccess(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.green.shade700),
    );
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
        (widget.parentComment['userName'] as String?) ?? 'User';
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
                        backgroundImage: parentAvatar.isNotEmpty
                            ? CachedNetworkImageProvider(parentAvatar)
                            : null,
                        backgroundColor: Colors.blueGrey.shade300,
                        child: parentAvatar.isEmpty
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
                stream: _firestore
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
                      snapshot.data!.data() as Map<String, dynamic>? ?? {};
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

                      return CommentTile(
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
                      maxLength: NewsConstants.maxCommentLength,
                      buildCounter: (
                        _, {
                        required currentLength,
                        required isFocused,
                        maxLength,
                      }) =>
                          null,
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
      if (comment['id'] == commentId) {
        return comment;
      }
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

// ----------------------- Comment Tile -----------------------
class CommentTile extends StatelessWidget {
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

  const CommentTile({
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
                    backgroundImage: avatarUrl.isNotEmpty
                        ? CachedNetworkImageProvider(avatarUrl)
                        : null,
                    backgroundColor: Colors.blueGrey.shade300,
                    child: avatarUrl.isEmpty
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
                    likes > 0 ? _formatCompactCount(likes) : '',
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
                          color: isExpanded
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
                                color: isExpanded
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
                              color: isExpanded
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

// ----------------------- UserProfileScreen -----------------------
class UserProfileScreen extends StatefulWidget {
  final String userId;
  const UserProfileScreen({super.key, required this.userId});

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  Map<String, dynamic> _userData = {};
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchUser();
  }

  Future<void> _fetchUser() async {
    try {
      final doc = await _firestore.collection('users').doc(widget.userId).get();
      if (doc.exists && doc.data() != null) {
        _userData = doc.data()!;
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _confirmAndDelete(String postId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Post'),
        content: const Text('Are you sure you want to delete this post?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await _firestore.collection('posts').doc(postId).delete();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(NewsConstants.successPostDelete)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(NewsConstants.errorDelete)),
        );
      }
    }
  }

  Widget _buildProfileHeader(
    String fullName,
    String profileImageUrl,
    bool isOnline,
    DateTime? lastSeen,
    String email,
  ) {
    return Column(
      children: [
        Stack(
          children: [
            CircleAvatar(
              radius: 50,
              backgroundImage: profileImageUrl.isNotEmpty
                  ? CachedNetworkImageProvider(profileImageUrl)
                  : null,
              backgroundColor: Colors.blueGrey.shade300,
              child: profileImageUrl.isEmpty
                  ? Text(
                      fullName.isNotEmpty ? fullName[0].toUpperCase() : 'U',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                      ),
                    )
                  : null,
            ),
            if (isOnline)
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: Colors.green,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 3),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          fullName,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        if (email.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            email,
            style: TextStyle(color: Colors.grey.shade600, fontSize: 15),
          ),
        ],
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: isOnline ? Colors.green : Colors.grey,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              isOnline
                  ? 'Online'
                  : lastSeen != null
                      ? 'Last seen ${DateFormat('MMM d, h:mm a').format(lastSeen)}'
                      : 'Offline',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final fullName = (_userData['fullName'] as String?) ?? 'User';
    final profileImageUrl = (_userData['profilePictureUrl'] as String?) ?? '';
    final isOnline = (_userData['isOnline'] as bool?) ?? false;
    final lastSeen = _userData['lastSeen'] is Timestamp
        ? (_userData['lastSeen'] as Timestamp).toDate()
        : null;
    final email = (_userData['email'] as String?) ?? '';

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FB),
      appBar: AppBar(
        title: Text(fullName),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 1,
      ),
      body: SafeArea(
        child: ResponsiveWrapper(
          maxWidth: 600,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildProfileHeader(
                  fullName,
                  profileImageUrl,
                  isOnline,
                  lastSeen,
                  email,
                ),
                const SizedBox(height: 24),
                const Text(
                  'Posts',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                StreamBuilder<QuerySnapshot>(
                  stream: _firestore
                      .collection('posts')
                      .where('userId', isEqualTo: widget.userId)
                      .orderBy('timestamp', descending: true)
                      .snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: CircularProgressIndicator(),
                        ),
                      );
                    }
                    if (snapshot.hasError) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Could not load posts.',
                            style: TextStyle(color: Colors.grey),
                          ),
                        ),
                      );
                    }
                    if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'No posts yet',
                            style: TextStyle(color: Colors.grey),
                          ),
                        ),
                      );
                    }

                    return ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: snapshot.data!.docs.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final doc = snapshot.data!.docs[index];
                        return PostCard(
                          key: ValueKey(doc.id),
                          post: doc,
                          currentUserId:
                              FirebaseAuth.instance.currentUser?.uid ?? '',
                          onComment: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => CommentsScreen(postId: doc.id),
                            ),
                          ),
                          onDelete: () => _confirmAndDelete(doc.id),
                          onLike: () async {
                            final user = FirebaseAuth.instance.currentUser;
                            if (user == null) return;
                            final postRef =
                                _firestore.collection('posts').doc(doc.id);
                            await _firestore.runTransaction((tx) async {
                              final snap = await tx.get(postRef);
                              if (!snap.exists) return;
                              final data = snap.data() ?? {};
                              final likedBy = List<String>.from(
                                data['likedBy'] ?? [],
                              );
                              int likes = (data['likes'] as num?)?.toInt() ?? 0;
                              if (likedBy.contains(user.uid)) {
                                likedBy.remove(user.uid);
                                likes = (likes - 1).clamp(0, 999999999);
                              } else {
                                likedBy.add(user.uid);
                                likes++;
                              }
                              tx.update(postRef, {
                                'likedBy': likedBy,
                                'likes': likes,
                                'updatedAt': FieldValue.serverTimestamp(),
                              });
                            });
                          },
                          onShare: () async {
                            final shareLink =
                                'https://maarav1.github.io/denis-marav/post/${doc.id}';
                            await Clipboard.setData(
                              ClipboardData(text: shareLink),
                            );
                            await SharePlus.instance.share(
                              ShareParams(
                                text: 'Check out this post: $shareLink',
                              ),
                            );
                          },
                          onProfileTap: (_) {},
                        );
                      },
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}