import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import 'comments_screen.dart';

class PostDetailScreen extends StatefulWidget {
  final String postId;

  const PostDetailScreen({super.key, required this.postId});

  @override
  State<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends State<PostDetailScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final ScrollController _scrollController = ScrollController();

  User? get _currentUser => FirebaseAuth.instance.currentUser;

  Map<String, dynamic>? _currentPostData;
  Map<String, dynamic>? _cachedUserData;
  String? _cachedAuthorId;
  bool _isLiking = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  static DateTime _parseDate(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String && raw.isNotEmpty) {
      return DateTime.tryParse(raw) ?? DateTime.now();
    }
    return DateTime.now();
  }

  void _handleBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  Future<Map<String, dynamic>> _getUserDataCached(String? userId) async {
    if (userId == null || userId.trim().isEmpty) return {};
    if (_cachedAuthorId == userId && _cachedUserData != null) {
      return _cachedUserData!;
    }
    try {
      final userDoc = await _firestore.collection('users').doc(userId).get();
      final data = userDoc.data() ?? {};
      _cachedAuthorId = userId;
      _cachedUserData = data;
      return data;
    } catch (_) {
      return _cachedUserData ?? {};
    }
  }

  String _resolveAuthorName(
    Map<String, dynamic> userData,
    Map<String, dynamic> postData,
  ) {
    final firstName = (userData['firstName'] as String?)?.trim() ?? '';
    final lastName = (userData['lastName'] as String?)?.trim() ?? '';
    final combined = '$firstName $lastName'.trim();
    if (combined.isNotEmpty) return combined;

    final full = (userData['fullName'] as String?)?.trim() ?? '';
    if (full.isNotEmpty) return full;

    final display = (userData['displayName'] as String?)?.trim() ?? '';
    if (display.isNotEmpty) return display;

    final postAuthor = (postData['userName'] as String?)?.trim() ?? '';
    if (postAuthor.isNotEmpty) return postAuthor;

    return 'User';
  }

  @override
  Widget build(BuildContext context) {
    final cleanPostId = widget.postId.trim();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Post'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: _handleBack,
        ),
        actions: [
          PopupMenuButton<String>(
            onSelected: _handlePostAction,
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
              if (_currentUser != null)
                const PopupMenuItem(
                  value: 'report',
                  child: Row(
                    children: [
                      Icon(Icons.flag_outlined, size: 20),
                      SizedBox(width: 8),
                      Text('Report'),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: cleanPostId.isEmpty
                ? _buildNotFoundState()
                : StreamBuilder<DocumentSnapshot>(
                    stream: _firestore
                        .collection('posts')
                        .doc(cleanPostId)
                        .snapshots(),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting &&
                          !snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }

                      if (snapshot.hasError) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.error_outline,
                                  size: 64,
                                  color: Colors.red,
                                ),
                                const SizedBox(height: 16),
                                const Text(
                                  'Error loading post',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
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

                      if (!snapshot.hasData || !snapshot.data!.exists) {
                        return _buildNotFoundState();
                      }

                      final post = snapshot.data!;
                      final postData =
                          (post.data() as Map<String, dynamic>?) ?? {};
                      _currentPostData = postData;

                      final authorId =
                          (postData['authorId'] as String?) ??
                          (postData['userId'] as String?);

                      return FutureBuilder<Map<String, dynamic>>(
                        future: _getUserDataCached(authorId),
                        builder: (context, userSnapshot) {
                          final userData =
                              userSnapshot.data ?? _cachedUserData ?? {};
                          return _buildPostDetail(
                            post,
                            postData,
                            userData,
                            authorId,
                          );
                        },
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildNotFoundState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.post_add, size: 64, color: Colors.grey),
            const SizedBox(height: 16),
            const Text(
              'Post not found',
              style: TextStyle(fontSize: 18, color: Colors.grey),
            ),
            const SizedBox(height: 8),
            const Text(
              'This post may have been deleted.',
              style: TextStyle(fontSize: 14, color: Colors.grey),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _handleBack,
              child: const Text('Go Back'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPostDetail(
    DocumentSnapshot post,
    Map<String, dynamic> postData,
    Map<String, dynamic> userData,
    String? authorId,
  ) {
    final currentUid = _currentUser?.uid;
    final likedBy = postData['likedBy'] is List
        ? List<String>.from(postData['likedBy'])
        : (postData['likes'] is List
            ? List<String>.from(postData['likes'])
            : <String>[]);
    final isLiked = currentUid != null && likedBy.contains(currentUid);

    final likes = postData['likes'] is num
        ? (postData['likes'] as num).toInt()
        : likedBy.length;

    final timestamp = _parseDate(postData['timestamp'] ?? postData['createdAt']);
    final fullName = _resolveAuthorName(userData, postData);
    final profileImageUrl = (userData['profilePictureUrl'] as String?) ?? '';
    final content = (postData['content'] as String?) ?? '';
    final imageUrl = (postData['imageUrl'] as String?) ?? '';
    final rawComments = postData['comments'];
    final comments = rawComments is List ? rawComments : <dynamic>[];

    void openAuthorProfile() {
      if (authorId != null && authorId.isNotEmpty) {
        context.push('/userProfile?userId=$authorId');
      }
    }

    return RefreshIndicator(
      onRefresh: () async {
        _cachedAuthorId = null;
        setState(() {});
      },
      child: SingleChildScrollView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: openAuthorProfile,
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: Colors.blue.shade100,
                    backgroundImage: profileImageUrl.isNotEmpty
                        ? CachedNetworkImageProvider(profileImageUrl)
                        : null,
                    child: profileImageUrl.isEmpty
                        ? Text(
                            fullName.isNotEmpty
                                ? fullName[0].toUpperCase()
                                : 'U',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.blue,
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fullName,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          _formatTimestamp(timestamp),
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey[600],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            if (content.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: SelectableText(
                  content,
                  style: const TextStyle(fontSize: 16, height: 1.45),
                ),
              ),

            if (imageUrl.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: GestureDetector(
                  onTap: () => _openFullImage(imageUrl),
                  child: Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 460),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: CachedNetworkImage(
                        imageUrl: imageUrl,
                        fit: BoxFit.contain,
                        placeholder: (context, url) => const SizedBox(
                          height: 220,
                          child: Center(child: CircularProgressIndicator()),
                        ),
                        errorWidget: (context, url, error) => const SizedBox(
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

            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  _buildStatItem(
                    Icons.favorite,
                    '$likes',
                    color: isLiked ? Colors.red : Colors.grey[600],
                  ),
                  const SizedBox(width: 18),
                  _buildStatItem(Icons.comment, '${comments.length}'),
                ],
              ),
            ),

            const Divider(),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildActionButton(
                  isLiked ? Icons.favorite : Icons.favorite_border,
                  'Like',
                  () => _likePost(post.id),
                  isActive: isLiked,
                  activeColor: Colors.red,
                ),
                _buildActionButton(
                  Icons.comment_outlined,
                  'Comment',
                  () => _showComments(post.id, postData, fullName),
                ),
                _buildActionButton(
                  Icons.share_outlined,
                  'Share',
                  () => _sharePost(postData, fullName),
                ),
              ],
            ),

            const Divider(),

            if (comments.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Comments (${comments.length})',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
              ...comments.take(3).map((comment) => _buildCommentPreview(comment)),
              if (comments.length > 3)
                TextButton(
                  onPressed: () => _showComments(post.id, postData, fullName),
                  child: const Text('View all comments'),
                ),
            ] else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'No comments yet. Be the first to comment!',
                  style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _openFullImage(String imageUrl) {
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

  Widget _buildStatItem(IconData icon, String count, {Color? color}) {
    return Row(
      children: [
        Icon(icon, size: 17, color: color ?? Colors.grey[600]),
        const SizedBox(width: 4),
        Text(
          count,
          style: TextStyle(fontSize: 14, color: Colors.grey[700]),
        ),
      ],
    );
  }

  Widget _buildActionButton(
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool isActive = false,
    Color activeColor = Colors.blue,
  }) {
    final color = isActive ? activeColor : Colors.grey[700];
    return Expanded(
      child: TextButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 20, color: color),
        label: Text(label, style: TextStyle(color: color)),
        style: TextButton.styleFrom(foregroundColor: color),
      ),
    );
  }

  Widget _buildCommentPreview(dynamic comment) {
    final author = comment is Map ? (comment['userName']?.toString() ?? '') : '';
    final commentText =
        comment is Map ? (comment['text']?.toString() ?? '') : comment.toString();
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (author.isNotEmpty)
            Text(
              author,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          if (author.isNotEmpty) const SizedBox(height: 2),
          Text(
            commentText,
            style: const TextStyle(fontSize: 14),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  String _formatTimestamp(DateTime timestamp) {
    final now = DateTime.now();
    final difference = now.difference(timestamp);

    if (difference.inSeconds < 60) return 'Just now';
    if (difference.inMinutes < 60) return '${difference.inMinutes}m ago';
    if (difference.inHours < 24) return '${difference.inHours}h ago';
    if (difference.inDays < 7) return '${difference.inDays}d ago';

    return DateFormat('MMM d, y • h:mm a').format(timestamp);
  }

  void _handlePostAction(String action) {
    switch (action) {
      case 'share':
        if (_currentPostData != null) {
          final fullName =
              _resolveAuthorName(_cachedUserData ?? {}, _currentPostData!);
          _sharePost(_currentPostData!, fullName);
        }
        break;
      case 'report':
        _reportPost();
        break;
    }
  }

  Future<void> _likePost(String postId) async {
    final user = _currentUser;
    if (user == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please sign in to like posts')),
        );
      }
      return;
    }
    if (_isLiking) return;
    _isLiking = true;

    try {
      bool handledByFunction = false;
      try {
        final toggleLike =
            FirebaseFunctions.instance.httpsCallable('toggleLikePost');
        final result = await toggleLike
            .call({'postId': postId})
            .timeout(const Duration(seconds: 6));
        if (result.data is Map && result.data['success'] == true) {
          handledByFunction = true;
        }
      } catch (_) {}

      if (!handledByFunction) {
        final postRef = _firestore.collection('posts').doc(postId);
        await _firestore.runTransaction((tx) async {
          final snap = await tx.get(postRef);
          if (!snap.exists) return;
          final data = snap.data() ?? {};
          final likedBy = List<String>.from(data['likedBy'] ?? []);
          int likes = (data['likes'] as num?)?.toInt() ?? likedBy.length;
          if (likedBy.contains(user.uid)) {
            likedBy.remove(user.uid);
            likes = (likes - 1).clamp(0, 999999999);
          } else {
            likedBy.add(user.uid);
            likes++;
          }
          tx.update(postRef, {'likedBy': likedBy, 'likes': likes});
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Failed to update like'),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    } finally {
      _isLiking = false;
    }
  }

  void _showComments(
    String postId,
    Map<String, dynamic> postData,
    String authorName,
  ) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CommentsScreen(
          postId: postId,
          postData: {
            'content': postData['content'],
            'authorName': authorName,
          },
        ),
      ),
    );
  }

  Future<void> _sharePost(
    Map<String, dynamic> postData,
    String authorName,
  ) async {
    try {
      final content = (postData['content'] as String?) ?? '';
      final postId = widget.postId;
      final webLink = 'https://maarav1.github.io/post/$postId';
      final shareText = content.isNotEmpty
          ? 'Check out this post by $authorName:\n\n$content\n\n$webLink'
          : 'Check out this post by $authorName:\n$webLink';

      await SharePlus.instance.share(ShareParams(text: shareText));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Could not share post'),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    }
  }

  Future<void> _reportPost() async {
    const reasons = [
      'Spam or misleading',
      'Harassment or bullying',
      'Hate speech',
      'Inappropriate or explicit content',
      'Other',
    ];
    String selectedReason = reasons.first;

    final String? confirmedReason = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Report Post'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Select a reason for reporting this post:'),
              const SizedBox(height: 8),
              ...reasons.map(
                (reason) => RadioListTile<String>(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(reason, style: const TextStyle(fontSize: 14)),
                  value: reason,
                  groupValue: selectedReason,
                  onChanged: (val) {
                    if (val != null) {
                      setDialogState(() => selectedReason = val);
                    }
                  },
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, selectedReason),
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              child: const Text('Submit Report'),
            ),
          ],
        ),
      ),
    );

    if (confirmedReason == null || !mounted) return;

    try {
      await _firestore.collection('reports').add({
        'postId': widget.postId,
        'reportedBy': _currentUser?.uid ?? '',
        'reason': confirmedReason,
        'timestamp': FieldValue.serverTimestamp(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Thank you. Your report has been submitted.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Failed to submit report. Please try again.'),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    }
  }
}