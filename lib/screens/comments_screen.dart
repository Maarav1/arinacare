import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

class CommentsScreen extends StatefulWidget {
  final String postId;
  final Map<String, dynamic>? postData;

  const CommentsScreen({super.key, required this.postId, this.postData});

  @override
  State<CommentsScreen> createState() => _CommentsScreenState();
}

class _CommentsScreenState extends State<CommentsScreen> {
  final TextEditingController _commentController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _inputFocusNode = FocusNode();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFunctions _functions = FirebaseFunctions.instance;

  bool _isSubmitting = false;

  User? get _currentUser => _auth.currentUser;

  @override
  void dispose() {
    _commentController.dispose();
    _scrollController.dispose();
    _inputFocusNode.dispose();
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

  String _formatTimestamp(DateTime time) {
    final now = DateTime.now();
    final difference = now.difference(time);

    if (difference.inSeconds < 60) return 'Just now';
    if (difference.inMinutes < 60) return '${difference.inMinutes}m ago';
    if (difference.inHours < 24) return '${difference.inHours}h ago';
    if (difference.inDays < 7) return '${difference.inDays}d ago';

    return DateFormat('MMM d, y • h:mm a').format(time);
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red.shade700 : Colors.green.shade700,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _handleBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _resolveAuthorName(Map<String, dynamic> data) {
    final full = (data['fullName'] as String?)?.trim() ?? '';
    if (full.isNotEmpty) return full;

    final first = (data['firstName'] as String?)?.trim() ?? '';
    final last = (data['lastName'] as String?)?.trim() ?? '';
    final combined = '$first $last'.trim();
    if (combined.isNotEmpty) return combined;

    final user = (data['userName'] as String?)?.trim() ?? '';
    if (user.isNotEmpty) return user;

    final email =
        (data['email'] as String?) ?? (data['userEmail'] as String?) ?? '';
    final prefix = email.split('@').first.trim();
    return prefix.isNotEmpty ? prefix : 'User';
  }

  Future<void> _addComment() async {
    final commentText = _commentController.text.trim();
    final user = _currentUser;

    if (commentText.isEmpty || _isSubmitting) return;

    if (user == null) {
      _showSnackBar('Please sign in to comment', isError: true);
      return;
    }

    if (commentText.length > 500) {
      _showSnackBar(
        'Comment exceeds maximum length of 500 characters',
        isError: true,
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      bool handledByFunction = false;

      // 1. Attempt Cloud Function execution
      try {
        final addCommentCallable = _functions.httpsCallable('addCommentToPost');
        final result = await addCommentCallable
            .call({'postId': widget.postId, 'commentText': commentText})
            .timeout(const Duration(seconds: 6));

        final data = result.data as Map?;
        if (data?['success'] == true) {
          handledByFunction = true;
        }
      } catch (_) {
        // Fall through to Firestore atomic transaction fallback
      }

      // 2. Direct Firestore fallback
      if (!handledByFunction) {
        final userDoc =
            await _firestore.collection('users').doc(user.uid).get();
        final userData = userDoc.data() ?? {};

        final authorName = _resolveAuthorName(userData);
        final profileImageUrl =
            (userData['profilePictureUrl'] as String?) ?? '';

        final newComment = <String, dynamic>{
          'id': '${DateTime.now().microsecondsSinceEpoch}_${user.uid}',
          'userId': user.uid,
          'userName': authorName,
          'userImage': profileImageUrl,
          'profilePictureUrl': profileImageUrl,
          'text': commentText,
          'timestamp': FieldValue.serverTimestamp(),
          'createdAt': DateTime.now().toIso8601String(),
          'likes': 0,
          'likedBy': <String>[],
        };

        final postRef = _firestore.collection('posts').doc(widget.postId);
        String postOwnerId = '';

        await _firestore.runTransaction((tx) async {
          final postDoc = await tx.get(postRef);
          if (!postDoc.exists) throw Exception('Post not found');

          final data = postDoc.data() ?? {};
          postOwnerId = (data['userId'] as String?) ?? '';

          final currentComments = List<Map<String, dynamic>>.from(
            data['comments'] ?? [],
          );
          currentComments.add(newComment);

          tx.update(postRef, {
            'comments': currentComments,
            'commentsCount': currentComments.length,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        });

        // 3. Dispatch notification if not self-commenting
        if (postOwnerId.isNotEmpty && postOwnerId != user.uid) {
          try {
            await _firestore.collection('notifications').add({
              'type': 'comment_post',
              'targetUserId': postOwnerId,
              'triggeredByUserId': user.uid,
              'triggeredByName': authorName,
              'postId': widget.postId,
              'title': 'New Comment',
              'body': '$authorName commented: "$commentText"',
              'message': commentText,
              'isRead': false,
              'timestamp': FieldValue.serverTimestamp(),
            });

            await _firestore.collection('users').doc(postOwnerId).set({
              'unreadNotificationCount': FieldValue.increment(1),
            }, SetOptions(merge: true));
          } catch (_) {}
        }
      }

      _commentController.clear();
      _scrollToBottom();
      _showSnackBar('Comment added successfully');
    } catch (e) {
      _showSnackBar('Failed to add comment. Please try again.', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _deleteComment(Map<String, dynamic> targetComment) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Delete Comment'),
            content: const Text(
              'Are you sure you want to delete this comment?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: FilledButton.styleFrom(backgroundColor: Colors.red),
                child: const Text('Delete'),
              ),
            ],
          ),
    );

    if (confirmed != true) return;

    try {
      final postRef = _firestore.collection('posts').doc(widget.postId);

      await _firestore.runTransaction((tx) async {
        final postDoc = await tx.get(postRef);
        if (!postDoc.exists) return;

        final data = postDoc.data() ?? {};
        final currentComments = List<Map<String, dynamic>>.from(
          data['comments'] ?? [],
        );

        final targetId = targetComment['id'];
        final targetText = targetComment['text'];

        currentComments.removeWhere((item) {
          if (targetId != null && item['id'] != null) {
            return item['id'] == targetId;
          }
          return item['text'] == targetText &&
              item['userId'] == targetComment['userId'];
        });

        tx.update(postRef, {
          'comments': currentComments,
          'commentsCount': currentComments.length,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });

      _showSnackBar('Comment deleted');
    } catch (_) {
      _showSnackBar('Failed to delete comment', isError: true);
    }
  }

  void _showCommentOptions(Map<String, dynamic> comment, bool isMine) {
    final text = (comment['text'] as String?) ?? '';

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder:
          (ctx) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.copy),
                  title: const Text('Copy Text'),
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: text));
                    Navigator.pop(ctx);
                    _showSnackBar('Comment copied to clipboard');
                  },
                ),
                if (isMine)
                  ListTile(
                    leading: const Icon(
                      Icons.delete_outline,
                      color: Colors.red,
                    ),
                    title: const Text(
                      'Delete Comment',
                      style: TextStyle(color: Colors.red),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      _deleteComment(comment);
                    },
                  ),
              ],
            ),
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cleanPostId = widget.postId.trim();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Comments'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: _handleBack,
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child:
                cleanPostId.isEmpty
                    ? const Center(child: Text('Invalid post reference.'))
                    : Column(
                      children: [
                        Expanded(
                          child: StreamBuilder<DocumentSnapshot>(
                            stream:
                                _firestore
                                    .collection('posts')
                                    .doc(cleanPostId)
                                    .snapshots(),
                            builder: (context, snapshot) {
                              if (snapshot.connectionState ==
                                      ConnectionState.waiting &&
                                  !snapshot.hasData) {
                                return const Center(
                                  child: CircularProgressIndicator(),
                                );
                              }

                              if (snapshot.hasError) {
                                return Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(24.0),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const Icon(
                                          Icons.error_outline,
                                          size: 64,
                                          color: Colors.red,
                                        ),
                                        const SizedBox(height: 16),
                                        const Text(
                                          'Could not load comments.',
                                          style: TextStyle(fontSize: 16),
                                        ),
                                        const SizedBox(height: 12),
                                        FilledButton(
                                          onPressed: () => setState(() {}),
                                          child: const Text('Try Again'),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }

                              if (!snapshot.hasData || !snapshot.data!.exists) {
                                return const Center(
                                  child: Text(
                                    'Post not found or has been removed.',
                                  ),
                                );
                              }

                              final postDocData =
                                  (snapshot.data!.data()
                                      as Map<String, dynamic>?) ??
                                  {};
                              final rawComments = postDocData['comments'];
                              final comments =
                                  rawComments is List
                                      ? rawComments
                                          .whereType<Map>()
                                          .map(
                                            (e) => Map<String, dynamic>.from(e),
                                          )
                                          .toList()
                                      : <Map<String, dynamic>>[];

                              // Normalizing dates and ordering oldest -> newest
                              comments.sort((a, b) {
                                final timeA = _parseDate(
                                  a['timestamp'] ?? a['createdAt'],
                                );
                                final timeB = _parseDate(
                                  b['timestamp'] ?? b['createdAt'],
                                );
                                return timeA.compareTo(timeB);
                              });

                              return CustomScrollView(
                                controller: _scrollController,
                                physics: const AlwaysScrollableScrollPhysics(
                                  parent: BouncingScrollPhysics(),
                                ),
                                slivers: [
                                  SliverToBoxAdapter(
                                    child: _buildPostPreview(postDocData),
                                  ),
                                  if (comments.isEmpty)
                                    SliverFillRemaining(
                                      hasScrollBody: false,
                                      child: _buildEmptyState(),
                                    )
                                  else
                                    SliverPadding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 12,
                                      ),
                                      sliver: SliverList(
                                        delegate: SliverChildBuilderDelegate((
                                          context,
                                          index,
                                        ) {
                                          return _buildCommentItem(
                                            comments[index],
                                          );
                                        }, childCount: comments.length),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ),
                        _buildCommentInput(),
                      ],
                    ),
          ),
        ),
      ),
    );
  }

  Widget _buildPostPreview(Map<String, dynamic> livePostData) {
    final content =
        (livePostData['content'] as String?)?.trim() ??
        (widget.postData?['content'] as String?)?.trim() ??
        '';
    final authorName =
        (livePostData['userName'] as String?)?.trim() ??
        (widget.postData?['authorName'] as String?)?.trim() ??
        'User';
    final authorAvatar =
        (livePostData['userImage'] as String?) ??
        (livePostData['profilePictureUrl'] as String?) ??
        '';

    final authorId = (livePostData['userId'] as String?) ?? '';

    return Container(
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
              GestureDetector(
                onTap:
                    authorId.isNotEmpty
                        ? () => context.push('/userProfile/$authorId')
                        : null,
                child: CircleAvatar(
                  radius: 20,
                  backgroundColor: Colors.blue.shade100,
                  backgroundImage:
                      authorAvatar.isNotEmpty
                          ? CachedNetworkImageProvider(authorAvatar)
                          : null,
                  child:
                      authorAvatar.isEmpty
                          ? Text(
                            authorName.isNotEmpty
                                ? authorName[0].toUpperCase()
                                : 'U',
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
                  onTap:
                      authorId.isNotEmpty
                          ? () => context.push('/userProfile/$authorId')
                          : null,
                  child: Text(
                    authorName,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
          if (content.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              content,
              style: const TextStyle(fontSize: 14.5, height: 1.4),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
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
            Icon(
              Icons.chat_bubble_outline_rounded,
              size: 56,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 14),
            const Text(
              'No comments yet',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: Colors.grey,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Be the first to share your thoughts!',
              style: TextStyle(fontSize: 14, color: Colors.grey.shade500),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCommentItem(Map<String, dynamic> comment) {
    final commentUserId = (comment['userId'] as String?) ?? '';
    final isCurrentUser =
        _currentUser != null && commentUserId == _currentUser!.uid;

    final userName =
        (comment['userName'] as String?)?.trim() ??
        (comment['fullName'] as String?)?.trim() ??
        'User';
    final userImage =
        (comment['profilePictureUrl'] as String?) ??
        (comment['userImage'] as String?) ??
        '';
    final text =
        (comment['text'] as String?) ?? (comment['content'] as String?) ?? '';
    final timestamp = _parseDate(comment['timestamp'] ?? comment['createdAt']);

    final initial = userName.isNotEmpty ? userName[0].toUpperCase() : 'U';

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap:
                commentUserId.isNotEmpty
                    ? () => context.push('/userProfile/$commentUserId')
                    : null,
            child: CircleAvatar(
              radius: 18,
              backgroundColor: Colors.blue.shade100,
              backgroundImage:
                  userImage.isNotEmpty
                      ? CachedNetworkImageProvider(userImage)
                      : null,
              child:
                  userImage.isEmpty
                      ? Text(
                        initial,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Colors.blue,
                        ),
                      )
                      : null,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              onLongPress: () => _showCommentOptions(comment, isCurrentUser),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color:
                          isCurrentUser
                              ? Colors.blue.shade50
                              : const Color(0xFFF0F2F5),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color:
                            isCurrentUser
                                ? Colors.blue.shade100
                                : Colors.transparent,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GestureDetector(
                          onTap:
                              commentUserId.isNotEmpty
                                  ? () => context.push(
                                    '/userProfile/$commentUserId',
                                  )
                                  : null,
                          child: Text(
                            userName,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                              color:
                                  isCurrentUser
                                      ? Colors.blue.shade900
                                      : Colors.black87,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        SelectableLinkify(
                          onOpen: (link) async {
                            final uri = Uri.tryParse(link.url);
                            if (uri != null) {
                              try {
                                await launchUrl(
                                  uri,
                                  mode: LaunchMode.externalApplication,
                                );
                              } catch (_) {}
                            }
                          },
                          text: text,
                          style: const TextStyle(
                            fontSize: 14.5,
                            height: 1.35,
                            color: Colors.black87,
                          ),
                          linkStyle: TextStyle(
                            color: Colors.blue.shade700,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 8, top: 4),
                    child: Text(
                      _formatTimestamp(timestamp),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCommentInput() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Colors.grey.shade300)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _commentController,
              focusNode: _inputFocusNode,
              minLines: 1,
              maxLines: 4,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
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
                  vertical: 10,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            decoration: BoxDecoration(
              color: Colors.blue.shade600,
              shape: BoxShape.circle,
            ),
            child: IconButton(
              icon:
                  _isSubmitting
                      ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                      : const Icon(
                        Icons.send_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
              onPressed: _isSubmitting ? null : _addComment,
            ),
          ),
        ],
      ),
    );
  }
}
