import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

class ChatScreen extends StatefulWidget {
  final String chatRoomId;

  const ChatScreen({super.key, required this.chatRoomId});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  Map<String, dynamic>? _chatRoomData;
  String? _otherUserId;
  String? _otherUserName;
  String? _otherUserAvatar;
  String _myName = 'You';
  String _myAvatar = '';
  bool _isLoading = true;
  bool _isSending = false;
  int _lastMessageCount = 0;

  @override
  void initState() {
    super.initState();
    _loadChatData();
    _markMessagesAsRead();
  }

  @override
  void dispose() {
    _messageController.dispose();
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

  String _resolveName(Map<String, dynamic>? data, [String fallback = 'User']) {
    if (data == null) return fallback;
    final full = (data['fullName'] as String?)?.trim() ?? '';
    if (full.isNotEmpty) return full;
    final first = (data['firstName'] as String?)?.trim() ?? '';
    final last = (data['lastName'] as String?)?.trim() ?? '';
    final combined = '$first $last'.trim();
    if (combined.isNotEmpty) return combined;
    final email =
        (data['email'] as String?) ?? (data['userEmail'] as String?) ?? '';
    final prefix = email.split('@').first.trim();
    return prefix.isNotEmpty ? prefix : fallback;
  }

  String _inferOtherUserId(String currentUid) {
    final parts = widget.chatRoomId.split('_');
    for (final p in parts) {
      if (p.isNotEmpty && p != currentUid) return p;
    }
    return '';
  }

  Future<void> _loadChatData() async {
    final currentUser = _auth.currentUser;
    if (currentUser == null || widget.chatRoomId.trim().isEmpty) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    try {
      final currentUserId = currentUser.uid;

      // Load current user's name and avatar for outgoing bubbles
      try {
        final meDoc =
            await _firestore.collection('users').doc(currentUserId).get();
        if (meDoc.exists && meDoc.data() != null) {
          _myName = _resolveName(
            meDoc.data(),
            currentUser.displayName ?? 'You',
          );
          _myAvatar = (meDoc.data()!['profilePictureUrl'] as String?) ?? '';
        }
      } catch (_) {}

      final chatRoomDoc =
          await _firestore
              .collection('chat_rooms')
              .doc(widget.chatRoomId)
              .get();

      if (chatRoomDoc.exists && chatRoomDoc.data() != null) {
        _chatRoomData = chatRoomDoc.data()!;
        final participants = List<String>.from(
          _chatRoomData!['participants'] ?? [],
        );
        _otherUserId = participants.firstWhere(
          (id) => id != currentUserId,
          orElse: () => _inferOtherUserId(currentUserId),
        );

        if (_otherUserId != null && _otherUserId!.isNotEmpty) {
          final participantNames = Map<String, dynamic>.from(
            _chatRoomData!['participantNames'] ?? {},
          );
          final participantAvatars = Map<String, dynamic>.from(
            _chatRoomData!['participantAvatars'] ?? {},
          );

          _otherUserName = participantNames[_otherUserId]?.toString();
          _otherUserAvatar = participantAvatars[_otherUserId]?.toString() ?? '';

          // Fallback fetch from users collection if missing or generic
          if (_otherUserName == null ||
              _otherUserName!.trim().isEmpty ||
              _otherUserName == 'Unknown User') {
            final otherDoc =
                await _firestore.collection('users').doc(_otherUserId).get();
            if (otherDoc.exists && otherDoc.data() != null) {
              _otherUserName = _resolveName(otherDoc.data(), 'User');
              _otherUserAvatar =
                  (otherDoc.data()!['profilePictureUrl'] as String?) ?? '';
            }
          }
        }
      } else {
        _otherUserId = _inferOtherUserId(currentUserId);
        if (_otherUserId != null && _otherUserId!.isNotEmpty) {
          final otherDoc =
              await _firestore.collection('users').doc(_otherUserId).get();
          if (otherDoc.exists && otherDoc.data() != null) {
            _otherUserName = _resolveName(otherDoc.data(), 'User');
            _otherUserAvatar =
                (otherDoc.data()!['profilePictureUrl'] as String?) ?? '';
          }
        }
      }
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _markMessagesAsRead() async {
    final currentUserId = _auth.currentUser?.uid;
    if (currentUserId == null || widget.chatRoomId.trim().isEmpty) return;

    try {
      final unreadSnap =
          await _firestore
              .collection('chat_rooms')
              .doc(widget.chatRoomId)
              .collection('messages')
              .where('isRead', isEqualTo: false)
              .get();

      final batch = _firestore.batch();
      int count = 0;
      for (final doc in unreadSnap.docs) {
        if (doc.data()['senderId'] != currentUserId) {
          batch.update(doc.reference, {'isRead': true});
          count++;
        }
      }
      if (count > 0) {
        await batch.commit();
      }

      await _firestore.collection('chat_rooms').doc(widget.chatRoomId).set({
        'unreadCount': {currentUserId: 0},
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  Future<void> _sendMessage() async {
    final message = _messageController.text.trim();
    final currentUser = _auth.currentUser;
    if (message.isEmpty ||
        _isSending ||
        currentUser == null ||
        widget.chatRoomId.trim().isEmpty) {
      return;
    }

    setState(() => _isSending = true);

    try {
      final currentUserId = currentUser.uid;
      final otherId =
          (_otherUserId != null && _otherUserId!.isNotEmpty)
              ? _otherUserId!
              : _inferOtherUserId(currentUserId);

      final roomRef = _firestore
          .collection('chat_rooms')
          .doc(widget.chatRoomId);

      await roomRef.collection('messages').add({
        'content': message,
        'senderId': currentUserId,
        'senderName': _myName,
        'senderAvatar': _myAvatar,
        'timestamp': FieldValue.serverTimestamp(),
        'type': 'text',
        'isRead': false,
        'chatRoomId': widget.chatRoomId,
      });

      final participants =
          otherId.isNotEmpty
              ? ([currentUserId, otherId]..sort())
              : [currentUserId];

      final roomUpdate = <String, dynamic>{
        'participants': participants,
        'participantNames': {
          currentUserId: _myName,
          if (otherId.isNotEmpty) otherId: _otherUserName ?? 'User',
        },
        'participantAvatars': {
          currentUserId: _myAvatar,
          if (otherId.isNotEmpty) otherId: _otherUserAvatar ?? '',
        },
        'lastMessage': message,
        'lastMessageTime': FieldValue.serverTimestamp(),
        'lastMessageSender': currentUserId,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (otherId.isNotEmpty) {
        roomUpdate['unreadCount'] = {otherId: FieldValue.increment(1)};
      }

      await roomRef.set(roomUpdate, SetOptions(merge: true));

      _messageController.clear();
      _scrollToBottom();
    } catch (_) {
      _showSnackBar('Failed to send message', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
    }
  }

  Future<void> _onMessageLongPress(
    DocumentSnapshot messageDoc,
    String text,
    bool isMe,
  ) async {
    await showModalBottomSheet<void>(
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
                  title: const Text('Copy Message'),
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: text));
                    Navigator.pop(ctx);
                    _showSnackBar('Message copied');
                  },
                ),
                if (isMe)
                  ListTile(
                    leading: const Icon(
                      Icons.delete_outline,
                      color: Colors.red,
                    ),
                    title: const Text(
                      'Delete Message',
                      style: TextStyle(color: Colors.red),
                    ),
                    onTap: () async {
                      Navigator.pop(ctx);
                      try {
                        await messageDoc.reference.delete();
                      } catch (_) {
                        _showSnackBar(
                          'Could not delete message',
                          isError: true,
                        );
                      }
                    },
                  ),
              ],
            ),
          ),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red.shade700 : null,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Widget _buildMessageBubble(DocumentSnapshot messageDoc) {
    final messageData = (messageDoc.data() as Map<String, dynamic>?) ?? {};
    final myUid = _auth.currentUser?.uid;
    final isMe = myUid != null && messageData['senderId'] == myUid;
    final message = (messageData['content'] as String?) ?? '';
    final timestamp = _parseDate(messageData['timestamp']);
    final senderName = (messageData['senderName'] as String?) ?? 'User';
    final senderAvatar = (messageData['senderAvatar'] as String?) ?? '';
    final isRead = messageData['isRead'] == true;

    final myAvatarUrl =
        _myAvatar.isNotEmpty ? _myAvatar : (_auth.currentUser?.photoURL ?? '');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment:
            isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isMe) ...[
            CircleAvatar(
              radius: 16,
              backgroundColor: Colors.grey.shade300,
              backgroundImage:
                  senderAvatar.isNotEmpty
                      ? CachedNetworkImageProvider(senderAvatar)
                      : null,
              child:
                  senderAvatar.isEmpty
                      ? const Icon(Icons.person, size: 16, color: Colors.white)
                      : null,
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: GestureDetector(
              onLongPress: () => _onMessageLongPress(messageDoc, message, isMe),
              child: Column(
                crossAxisAlignment:
                    isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                children: [
                  if (!isMe)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        senderName,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: Colors.grey,
                        ),
                      ),
                    ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: isMe ? Colors.blue.shade600 : Colors.grey.shade200,
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(16),
                        topRight: const Radius.circular(16),
                        bottomLeft:
                            isMe
                                ? const Radius.circular(16)
                                : const Radius.circular(4),
                        bottomRight:
                            isMe
                                ? const Radius.circular(4)
                                : const Radius.circular(16),
                      ),
                    ),
                    child: SelectableText(
                      message,
                      style: TextStyle(
                        color: isMe ? Colors.white : Colors.black87,
                        fontSize: 15.5,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _formatTime(timestamp),
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.grey,
                          ),
                        ),
                        if (isMe) ...[
                          const SizedBox(width: 4),
                          Icon(
                            isRead ? Icons.done_all : Icons.done,
                            size: 14,
                            color: isRead ? Colors.blue : Colors.grey,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (isMe) ...[
            const SizedBox(width: 8),
            CircleAvatar(
              radius: 16,
              backgroundColor: Colors.blue.shade100,
              backgroundImage:
                  myAvatarUrl.isNotEmpty
                      ? CachedNetworkImageProvider(myAvatarUrl)
                      : null,
              child:
                  myAvatarUrl.isEmpty
                      ? const Icon(Icons.person, size: 16, color: Colors.blue)
                      : null,
            ),
          ],
        ],
      ),
    );
  }

  String _formatTime(DateTime timestamp) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final messageDate = DateTime(
      timestamp.year,
      timestamp.month,
      timestamp.day,
    );

    final hh = timestamp.hour.toString().padLeft(2, '0');
    final mm = timestamp.minute.toString().padLeft(2, '0');

    if (messageDate == today) {
      return '$hh:$mm';
    } else if (messageDate == today.subtract(const Duration(days: 1))) {
      return 'Yesterday $hh:$mm';
    } else {
      return '${timestamp.day}/${timestamp.month}/${timestamp.year}';
    }
  }

  Widget _buildLoadingState() {
    return const Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Loading conversation...'),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.chat_bubble_outline,
            size: 64,
            color: Colors.grey.shade400,
          ),
          const SizedBox(height: 16),
          const Text(
            'No messages yet',
            style: TextStyle(fontSize: 18, color: Colors.grey),
          ),
          const SizedBox(height: 8),
          Text(
            'Send the first message to start the conversation!',
            style: TextStyle(color: Colors.grey.shade600),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  void _openOtherProfile() {
    if (_otherUserId != null && _otherUserId!.isNotEmpty) {
      context.push('/userProfile/$_otherUserId');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cleanRoomId = widget.chatRoomId.trim();

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/messages');
            }
          },
        ),
        title:
            _isLoading
                ? const Text('Loading...')
                : GestureDetector(
                  onTap: _openOtherProfile,
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 17,
                        backgroundColor: Colors.blue.shade100,
                        backgroundImage:
                            _otherUserAvatar != null &&
                                    _otherUserAvatar!.isNotEmpty
                                ? CachedNetworkImageProvider(_otherUserAvatar!)
                                : null,
                        child:
                            _otherUserAvatar == null ||
                                    _otherUserAvatar!.isEmpty
                                ? const Icon(
                                  Icons.person,
                                  size: 18,
                                  color: Colors.blue,
                                )
                                : null,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _otherUserName ?? 'User',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
        actions: [
          if (_otherUserId != null && _otherUserId!.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.info_outline),
              tooltip: 'View Profile',
              onPressed: _openOtherProfile,
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child:
                cleanRoomId.isEmpty
                    ? const Center(child: Text('Invalid chat room.'))
                    : Column(
                      children: [
                        Expanded(
                          child:
                              _isLoading
                                  ? _buildLoadingState()
                                  : StreamBuilder<QuerySnapshot>(
                                    stream:
                                        _firestore
                                            .collection('chat_rooms')
                                            .doc(cleanRoomId)
                                            .collection('messages')
                                            .orderBy(
                                              'timestamp',
                                              descending: false,
                                            )
                                            .snapshots(),
                                    builder: (context, snapshot) {
                                      if (snapshot.connectionState ==
                                              ConnectionState.waiting &&
                                          !snapshot.hasData) {
                                        return _buildLoadingState();
                                      }

                                      if (snapshot.hasError) {
                                        return const Center(
                                          child: Text(
                                            'Could not load messages.',
                                          ),
                                        );
                                      }

                                      if (!snapshot.hasData ||
                                          snapshot.data!.docs.isEmpty) {
                                        return _buildEmptyState();
                                      }

                                      final messages = snapshot.data!.docs;

                                      if (messages.length > _lastMessageCount) {
                                        _lastMessageCount = messages.length;
                                        _scrollToBottom();
                                        _markMessagesAsRead();
                                      }

                                      return ListView.builder(
                                        controller: _scrollController,
                                        padding: const EdgeInsets.all(16),
                                        itemCount: messages.length,
                                        itemBuilder: (context, index) {
                                          return _buildMessageBubble(
                                            messages[index],
                                          );
                                        },
                                      );
                                    },
                                  ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            border: Border(
                              top: BorderSide(color: Colors.grey.shade300),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _messageController,
                                  decoration: InputDecoration(
                                    hintText: 'Type a message...',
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
                                  maxLines: 5,
                                  keyboardType: TextInputType.multiline,
                                  textInputAction: TextInputAction.newline,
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
                                      _isSending
                                          ? const SizedBox(
                                            width: 20,
                                            height: 20,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white,
                                            ),
                                          )
                                          : const Icon(
                                            Icons.send,
                                            color: Colors.white,
                                          ),
                                  onPressed: _isSending ? null : _sendMessage,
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
    );
  }
}
