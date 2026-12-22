import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key});

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final Map<String, bool> _deletingRooms = {};

  User? get _currentUser => FirebaseAuth.instance.currentUser;

  static DateTime _parseDate(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String && raw.isNotEmpty) {
      return DateTime.tryParse(raw) ?? DateTime.fromMillisecondsSinceEpoch(0);
    }
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  String _formatMessageTime(DateTime timestamp) {
    if (timestamp.millisecondsSinceEpoch == 0) return '';
    final now = DateTime.now();
    final difference = now.difference(timestamp);

    if (difference.inDays > 7) {
      return DateFormat('MMM d, yyyy').format(timestamp);
    } else if (difference.inDays > 0) {
      return '${difference.inDays}d ago';
    } else if (difference.inHours > 0) {
      return '${difference.inHours}h ago';
    } else if (difference.inMinutes > 0) {
      return '${difference.inMinutes}m ago';
    } else {
      return 'Just now';
    }
  }

  int _unreadForRoom(Map<String, dynamic> data, String uid) {
    final unreadMap = data['unreadCount'];
    if (unreadMap is Map) {
      final val = unreadMap[uid];
      if (val is num) return val.toInt();
    }
    return 0;
  }

  String _otherParticipantId(Map<String, dynamic> data, String myUid) {
    final participants = data['participants'];
    if (participants is List) {
      for (final p in participants) {
        final id = p?.toString() ?? '';
        if (id.isNotEmpty && id != myUid) return id;
      }
    }
    return '';
  }

  Future<void> _markRoomAsRead(String chatRoomId, String uid) async {
    try {
      await _firestore.collection('chat_rooms').doc(chatRoomId).set({
        'unreadCount': {uid: 0},
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  Future<void> _markAllAsRead(List<QueryDocumentSnapshot> rooms, String uid) async {
    try {
      final batch = _firestore.batch();
      int updates = 0;

      for (final doc in rooms) {
        final data = (doc.data() as Map<String, dynamic>?) ?? {};
        if (_unreadForRoom(data, uid) > 0) {
          batch.set(
            doc.reference,
            {
              'unreadCount': {uid: 0},
            },
            SetOptions(merge: true),
          );
          updates++;
        }
      }

      if (updates > 0) {
        await batch.commit();
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('All conversations marked as read'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _deleteConversation(String chatRoomId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Conversation'),
        content: const Text(
          'Are you sure you want to delete this conversation?',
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

    setState(() => _deletingRooms[chatRoomId] = true);
    try {
      final roomRef = _firestore.collection('chat_rooms').doc(chatRoomId);
      final msgsSnap = await roomRef.collection('messages').limit(200).get();
      if (msgsSnap.docs.isNotEmpty) {
        final batch = _firestore.batch();
        for (final doc in msgsSnap.docs) {
          batch.delete(doc.reference);
        }
        await batch.commit();
      }
      await roomRef.delete();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Conversation deleted'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Failed to delete conversation'),
            backgroundColor: Colors.red.shade700,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _deletingRooms.remove(chatRoomId));
      }
    }
  }

  Widget _buildRoomTile(QueryDocumentSnapshot roomDoc, String myUid) {
    final data = (roomDoc.data() as Map<String, dynamic>?) ?? {};
    final chatRoomId = roomDoc.id;
    final otherUid = _otherParticipantId(data, myUid);

    final namesMap = data['participantNames'];
    String otherName = 'User';
    if (namesMap is Map && otherUid.isNotEmpty) {
      final rawName = namesMap[otherUid]?.toString().trim() ?? '';
      if (rawName.isNotEmpty) otherName = rawName;
    }

    final avatarsMap = data['participantAvatars'];
    String otherAvatar = '';
    if (avatarsMap is Map && otherUid.isNotEmpty) {
      otherAvatar = avatarsMap[otherUid]?.toString() ?? '';
    }

    final lastMessage = (data['lastMessage'] as String?) ?? '';
    final lastSender = (data['lastMessageSender'] as String?) ?? '';
    final timestamp = _parseDate(
      data['lastMessageTime'] ?? data['updatedAt'] ?? data['createdAt'],
    );
    final unread = _unreadForRoom(data, myUid);
    final isUnread = unread > 0;
    final isDeleting = _deletingRooms[chatRoomId] == true;

    final previewText = lastMessage.isNotEmpty
        ? (lastSender == myUid ? 'You: $lastMessage' : lastMessage)
        : 'Start a conversation';

    final initial =
        otherName.isNotEmpty ? otherName[0].toUpperCase() : 'U';

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      elevation: isUnread ? 2 : 0.5,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isUnread
              ? Colors.blue.withValues(alpha: 0.35)
              : Colors.grey.withValues(alpha: 0.15),
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        onTap: () async {
          if (isUnread) {
            _markRoomAsRead(chatRoomId, myUid);
          }
          if (mounted) {
            context.push('/chat/$chatRoomId');
          }
        },
        leading: GestureDetector(
          onTap: otherUid.isNotEmpty
              ? () => context.push('/userProfile/$otherUid')
              : null,
          child: CircleAvatar(
            radius: 25,
            backgroundColor: Colors.blue.shade100,
            backgroundImage: otherAvatar.isNotEmpty
                ? CachedNetworkImageProvider(otherAvatar)
                : null,
            child: otherAvatar.isEmpty
                ? Text(
                    initial,
                    style: const TextStyle(
                      color: Colors.blue,
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
                  )
                : null,
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                otherName,
                style: TextStyle(
                  fontWeight: isUnread ? FontWeight.bold : FontWeight.w600,
                  fontSize: 15.5,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              _formatMessageTime(timestamp),
              style: TextStyle(
                fontSize: 11.5,
                color: isUnread ? Colors.blue.shade700 : Colors.grey.shade600,
                fontWeight: isUnread ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  previewText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: isUnread ? FontWeight.w600 : FontWeight.normal,
                    color: isUnread ? Colors.black87 : Colors.grey[600],
                    fontSize: 13.5,
                  ),
                ),
              ),
              if (isUnread)
                Container(
                  margin: const EdgeInsets.only(left: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.blue,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    unread > 99 ? '99+' : unread.toString(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
            ],
          ),
        ),
        trailing: isDeleting
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, size: 20),
                onSelected: (value) {
                  if (value == 'mark_read') {
                    _markRoomAsRead(chatRoomId, myUid);
                  } else if (value == 'profile' && otherUid.isNotEmpty) {
                    context.push('/userProfile/$otherUid');
                  } else if (value == 'delete') {
                    _deleteConversation(chatRoomId);
                  }
                },
                itemBuilder: (context) => [
                  if (isUnread)
                    const PopupMenuItem(
                      value: 'mark_read',
                      child: Row(
                        children: [
                          Icon(Icons.mark_email_read, size: 20),
                          SizedBox(width: 8),
                          Text('Mark as read'),
                        ],
                      ),
                    ),
                  if (otherUid.isNotEmpty)
                    const PopupMenuItem(
                      value: 'profile',
                      child: Row(
                        children: [
                          Icon(Icons.person_outline, size: 20),
                          SizedBox(width: 8),
                          Text('View Profile'),
                        ],
                      ),
                    ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline, color: Colors.red, size: 20),
                        SizedBox(width: 8),
                        Text('Delete', style: TextStyle(color: Colors.red)),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = _currentUser;

    if (user == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Messages'), centerTitle: true),
        body: SafeArea(child: _buildLoginPrompt()),
      );
    }

    return StreamBuilder<QuerySnapshot>(
      stream: _firestore
          .collection('chat_rooms')
          .where('participants', arrayContains: user.uid)
          .snapshots(),
      builder: (context, snapshot) {
        final rawDocs = snapshot.data?.docs ?? [];
        final sortedDocs = List<QueryDocumentSnapshot>.from(rawDocs)
          ..sort((a, b) {
            final dataA = (a.data() as Map<String, dynamic>?) ?? {};
            final dataB = (b.data() as Map<String, dynamic>?) ?? {};
            final tA = _parseDate(
              dataA['lastMessageTime'] ?? dataA['updatedAt'] ?? dataA['createdAt'],
            );
            final tB = _parseDate(
              dataB['lastMessageTime'] ?? dataB['updatedAt'] ?? dataB['createdAt'],
            );
            return tB.compareTo(tA);
          });

        int totalUnread = 0;
        for (final doc in sortedDocs) {
          final data = (doc.data() as Map<String, dynamic>?) ?? {};
          totalUnread += _unreadForRoom(data, user.uid);
        }

        return Scaffold(
          appBar: AppBar(
            title: const Text(
              'Messages',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            centerTitle: true,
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
              if (totalUnread > 0)
                IconButton(
                  icon: Badge(
                    label: Text(
                      totalUnread > 99 ? '99+' : totalUnread.toString(),
                    ),
                    child: const Icon(Icons.mark_email_read),
                  ),
                  onPressed: () => _markAllAsRead(sortedDocs, user.uid),
                  tooltip: 'Mark all as read',
                ),
              IconButton(
                icon: const Icon(Icons.refresh),
                onPressed: () => setState(() {}),
                tooltip: 'Refresh',
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton(
            onPressed: () => context.push('/friends'),
            tooltip: 'New Message',
            child: const Icon(Icons.chat),
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: _buildBody(snapshot, sortedDocs, user.uid),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBody(
    AsyncSnapshot<QuerySnapshot> snapshot,
    List<QueryDocumentSnapshot> docs,
    String uid,
  ) {
    if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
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
                'Could not load messages',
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

    if (docs.isEmpty) {
      return _buildEmptyState();
    }

    return RefreshIndicator(
      onRefresh: () async => setState(() {}),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: docs.length,
        itemBuilder: (context, index) => _buildRoomTile(docs[index], uid),
      ),
    );
  }

  Widget _buildLoginPrompt() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.message, size: 64, color: Colors.grey),
          const SizedBox(height: 16),
          const Text('Please sign in to view messages'),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => context.go('/login'),
            child: const Text('Sign In'),
          ),
        ],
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
            const Icon(Icons.inbox_outlined, size: 64, color: Colors.grey),
            const SizedBox(height: 16),
            const Text(
              'No messages yet',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              'Tap the chat button below to message a friend.',
              style: TextStyle(color: Colors.grey[600]),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => context.push('/friends'),
              icon: const Icon(Icons.people),
              label: const Text('Find Friends'),
            ),
          ],
        ),
      ),
    );
  }
}