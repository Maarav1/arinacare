import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'friend_requests_screen.dart';
import 'notification_provider.dart';
import 'post_detail_screen.dart';

class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key});

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final ScrollController _scrollController = ScrollController();

  User? get _currentUser => FirebaseAuth.instance.currentUser;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  static DateTime? _parseNullableDate(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String && raw.isNotEmpty) return DateTime.tryParse(raw);
    return null;
  }

  void _syncNotificationProvider() {
    try {
      context.read<NotificationProvider>().markAllAsRead();
    } catch (_) {}
  }

  void _showSuccessSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showErrorSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/home');
            }
          },
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.mark_email_read),
            onPressed: _markAllAsRead,
            tooltip: 'Mark all as read',
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'clear_all') {
                _clearAllNotifications();
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'clear_all',
                child: Row(
                  children: [
                    Icon(Icons.clear_all, size: 20),
                    SizedBox(width: 8),
                    Text('Clear All'),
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
            constraints: const BoxConstraints(maxWidth: 720),
            child: _buildNotificationsList(),
          ),
        ),
      ),
    );
  }

  Widget _buildNotificationsList() {
    final user = _currentUser;
    if (user == null) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.person_off, size: 64, color: Colors.grey),
            SizedBox(height: 16),
            Text('Please sign in to view notifications'),
          ],
        ),
      );
    }

    return StreamBuilder<QuerySnapshot>(
      stream: _firestore
          .collection('notifications')
          .where('targetUserId', isEqualTo: user.uid)
          .limit(100)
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
                  const Icon(Icons.error_outline, size: 64, color: Colors.red),
                  const SizedBox(height: 16),
                  const Text(
                    'Error loading notifications',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => setState(() {}),
                    child: const Text('Try Again'),
                  ),
                ],
              ),
            ),
          );
        }

        final rawDocs = snapshot.data?.docs ?? [];
        if (rawDocs.isEmpty) {
          return RefreshIndicator(
            onRefresh: () async => setState(() {}),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: 140),
                Center(
                  child: Column(
                    children: [
                      Icon(
                        Icons.notifications_none,
                        size: 64,
                        color: Colors.grey,
                      ),
                      SizedBox(height: 16),
                      Text(
                        'No notifications yet',
                        style: TextStyle(fontSize: 16, color: Colors.grey),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Notifications will appear here',
                        style: TextStyle(fontSize: 14, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        final notifications = List<QueryDocumentSnapshot>.from(rawDocs)
          ..sort((a, b) {
            final dataA = (a.data() as Map<String, dynamic>?) ?? {};
            final dataB = (b.data() as Map<String, dynamic>?) ?? {};
            final timeA =
                _parseNullableDate(dataA['timestamp']) ??
                DateTime.fromMillisecondsSinceEpoch(0);
            final timeB =
                _parseNullableDate(dataB['timestamp']) ??
                DateTime.fromMillisecondsSinceEpoch(0);
            return timeB.compareTo(timeA);
          });

        final unreadCount = notifications.where((doc) {
          final data = (doc.data() as Map<String, dynamic>?) ?? {};
          return data['isRead'] != true;
        }).length;

        return Column(
          children: [
            if (unreadCount > 0)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  vertical: 8,
                  horizontal: 16,
                ),
                color: Colors.blue.shade50,
                child: Row(
                  children: [
                    Icon(Icons.circle, color: Colors.blue.shade600, size: 12),
                    const SizedBox(width: 8),
                    Text(
                      '$unreadCount unread notification${unreadCount > 1 ? 's' : ''}',
                      style: TextStyle(
                        color: Colors.blue.shade800,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async => setState(() {}),
                child: ListView.builder(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: notifications.length,
                  itemBuilder: (context, index) {
                    return _buildNotificationItem(notifications[index]);
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildNotificationItem(DocumentSnapshot notification) {
    final data = (notification.data() as Map<String, dynamic>?) ?? {};
    final isRead = data['isRead'] == true;
    final type = data['type']?.toString() ?? 'unknown';
    final title = data['title']?.toString() ?? 'Notification';
    final body = data['body']?.toString() ?? '';
    final timestamp = _parseNullableDate(data['timestamp']);
    final triggeredByName = data['triggeredByName']?.toString() ?? 'Someone';
    final triggeredByUserId = data['triggeredByUserId']?.toString();
    final postId = data['postId']?.toString();
    final commentId = data['commentId']?.toString();
    final friendRequestId = data['friendRequestId']?.toString();

    return Dismissible(
      key: Key(notification.id),
      direction: DismissDirection.endToStart,
      background: Container(
        color: Colors.red,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      confirmDismiss: (direction) async {
        return _showDeleteConfirmation(notification.id);
      },
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        color: isRead ? null : Colors.blue.withValues(alpha: 0.08),
        child: ListTile(
          leading: _getNotificationIcon(type),
          title: Text(
            title,
            style: TextStyle(
              fontWeight: isRead ? FontWeight.normal : FontWeight.bold,
            ),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (body.isNotEmpty)
                Text(
                  body,
                  style: TextStyle(
                    color: isRead ? Colors.grey.shade700 : Colors.black87,
                  ),
                ),
              if (timestamp != null) ...[
                const SizedBox(height: 4),
                Text(
                  _formatTimestamp(timestamp),
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ],
            ],
          ),
          trailing: isRead
              ? IconButton(
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: () => _showDeleteConfirmation(notification.id),
                  tooltip: 'Delete notification',
                )
              : const Icon(Icons.circle, color: Colors.blue, size: 12),
          onTap: () => _handleNotificationTap(
            notification,
            type,
            triggeredByName,
            triggeredByUserId,
            postId,
            commentId,
            friendRequestId,
          ),
          onLongPress: () => _showNotificationOptions(notification.id, isRead),
        ),
      ),
    );
  }

  Widget _getNotificationIcon(String type) {
    Color iconColor;
    IconData iconData;

    switch (type) {
      case 'like_post':
      case 'like_comment':
        iconData = Icons.favorite;
        iconColor = Colors.red;
        break;
      case 'comment_post':
        iconData = Icons.comment;
        iconColor = Colors.blue;
        break;
      case 'comment_comment':
        iconData = Icons.reply;
        iconColor = Colors.green;
        break;
      case 'mention':
        iconData = Icons.alternate_email;
        iconColor = Colors.orange;
        break;
      case 'friend_request':
        iconData = Icons.person_add;
        iconColor = Colors.purple;
        break;
      case 'friend_request_accepted':
        iconData = Icons.person;
        iconColor = Colors.green;
        break;
      default:
        iconData = Icons.notifications;
        iconColor = Colors.grey;
    }

    return CircleAvatar(
      backgroundColor: iconColor.withAlpha(30),
      child: Icon(iconData, color: iconColor, size: 20),
    );
  }

  String _formatTimestamp(DateTime time) {
    final now = DateTime.now();
    final difference = now.difference(time);

    if (difference.inSeconds < 60) {
      return 'Just now';
    } else if (difference.inMinutes < 60) {
      return '${difference.inMinutes}m ago';
    } else if (difference.inHours < 24) {
      return '${difference.inHours}h ago';
    } else if (difference.inDays < 7) {
      return '${difference.inDays}d ago';
    } else {
      return DateFormat('MMM dd, yyyy').format(time);
    }
  }

  void _handleNotificationTap(
    DocumentSnapshot notification,
    String type,
    String triggeredByName,
    String? triggeredByUserId,
    String? postId,
    String? commentId,
    String? friendRequestId,
  ) {
    final data = (notification.data() as Map<String, dynamic>?) ?? {};

    if (data['isRead'] != true) {
      _markAsRead(notification.id);
    }

    switch (type) {
      case 'friend_request':
        _showFriendRequestDialog(friendRequestId, triggeredByName);
        break;
      case 'friend_request_accepted':
        if (triggeredByUserId != null && triggeredByUserId.isNotEmpty) {
          context.push('/userProfile/$triggeredByUserId');
        } else {
          _showSuccessSnackBar('$triggeredByName accepted your friend request!');
        }
        break;
      case 'like_post':
      case 'like_comment':
      case 'comment_post':
      case 'comment_comment':
      case 'mention':
        if (postId != null && postId.isNotEmpty) {
          _navigateToPost(postId);
        }
        break;
      default:
        if (postId != null && postId.isNotEmpty) {
          _navigateToPost(postId);
        }
    }
  }

  void _navigateToPost(String postId) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => PostDetailScreen(postId: postId),
      ),
    );
  }

  void _navigateToFriendRequests() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const FriendRequestsScreen(),
      ),
    );
  }

  void _showFriendRequestDialog(String? friendRequestId, String userName) {
    if (friendRequestId == null || friendRequestId.isEmpty) {
      _navigateToFriendRequests();
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Friend Request'),
        content: Text('$userName sent you a friend request.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _navigateToFriendRequests();
            },
            child: const Text('View Requests'),
          ),
        ],
      ),
    );
  }

  Future<bool> _showDeleteConfirmation(String notificationId) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Notification'),
        content: const Text(
          'Are you sure you want to delete this notification?',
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

    if (result == true) {
      await _deleteNotification(notificationId);
      return true;
    }
    return false;
  }

  void _showNotificationOptions(String notificationId, bool isRead) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isRead)
              ListTile(
                leading: const Icon(Icons.mark_email_read),
                title: const Text('Mark as read'),
                onTap: () {
                  Navigator.pop(ctx);
                  _markAsRead(notificationId);
                },
              ),
            ListTile(
              leading: const Icon(Icons.delete, color: Colors.red),
              title: const Text('Delete', style: TextStyle(color: Colors.red)),
              onTap: () {
                Navigator.pop(ctx);
                _showDeleteConfirmation(notificationId);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _markAsRead(String notificationId) async {
    try {
      await _firestore
          .collection('notifications')
          .doc(notificationId)
          .update({'isRead': true});
    } catch (_) {}
  }

  Future<void> _markAllAsRead() async {
    final user = _currentUser;
    if (user == null) return;

    try {
      final querySnapshot = await _firestore
          .collection('notifications')
          .where('targetUserId', isEqualTo: user.uid)
          .where('isRead', isEqualTo: false)
          .get();

      if (querySnapshot.docs.isEmpty) {
        if (mounted) {
          _showSuccessSnackBar('All notifications are already read');
        }
        return;
      }

      final batch = _firestore.batch();
      for (final doc in querySnapshot.docs) {
        batch.update(doc.reference, {'isRead': true});
      }
      await batch.commit();

      await _firestore.collection('users').doc(user.uid).set({
        'unreadNotificationCount': 0,
      }, SetOptions(merge: true));

      if (!mounted) return;
      _syncNotificationProvider();
      _showSuccessSnackBar('All notifications marked as read');
    } catch (_) {
      _showErrorSnackBar('Failed to mark all as read');
    }
  }

  Future<void> _clearAllNotifications() async {
    final user = _currentUser;
    if (user == null) return;

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear All Notifications'),
        content: const Text(
          'Are you sure you want to delete all notifications? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Clear All',
              style: TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );

    if (result == true) {
      try {
        final querySnapshot = await _firestore
            .collection('notifications')
            .where('targetUserId', isEqualTo: user.uid)
            .get();

        final docs = querySnapshot.docs;
        for (int i = 0; i < docs.length; i += 400) {
          final batch = _firestore.batch();
          final end = (i + 400 < docs.length) ? i + 400 : docs.length;
          for (int j = i; j < end; j++) {
            batch.delete(docs[j].reference);
          }
          await batch.commit();
        }

        await _firestore.collection('users').doc(user.uid).set({
          'unreadNotificationCount': 0,
        }, SetOptions(merge: true));

        if (!mounted) return;
        _syncNotificationProvider();
        _showSuccessSnackBar('All notifications cleared');
      } catch (_) {
        _showErrorSnackBar('Failed to clear notifications');
      }
    }
  }

  Future<void> _deleteNotification(String notificationId) async {
    try {
      await _firestore.collection('notifications').doc(notificationId).delete();
      _showSuccessSnackBar('Notification deleted');
    } catch (_) {
      _showErrorSnackBar('Failed to delete notification');
    }
  }
}