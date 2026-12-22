import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shimmer/shimmer.dart';

class OnlineUsersScreen extends StatefulWidget {
  const OnlineUsersScreen({super.key});

  @override
  State<OnlineUsersScreen> createState() => _OnlineUsersScreenState();
}

class _OnlineUsersScreenState extends State<OnlineUsersScreen>
    with WidgetsBindingObserver {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final GlobalKey<RefreshIndicatorState> _refreshIndicatorKey =
      GlobalKey<RefreshIndicatorState>();

  static const Duration _onlineFreshnessWindow = Duration(minutes: 15);
  Timer? _heartbeatTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _updateUserOnlineStatus(true);
    _heartbeatTimer = Timer.periodic(const Duration(minutes: 2), (_) {
      _updateUserOnlineStatus(true);
    });
  }

  @override
  void dispose() {
    _heartbeatTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _updateUserOnlineStatus(false);
    } else if (state == AppLifecycleState.resumed) {
      _updateUserOnlineStatus(true);
    }
  }

  Future<void> _updateUserOnlineStatus(bool isOnline) async {
    try {
      final user = _auth.currentUser;
      if (user != null) {
        await _firestore.collection('users').doc(user.uid).set({
          'isOnline': isOnline,
          'lastSeen': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
    } catch (_) {}
  }

  static DateTime? _parseLastSeen(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String && raw.isNotEmpty) return DateTime.tryParse(raw);
    return null;
  }

  bool _isActivelyOnline(Map<String, dynamic> data) {
    if (data['isOnline'] != true) return false;
    final lastSeen = _parseLastSeen(data['lastSeen']);
    if (lastSeen == null) return false;
    return DateTime.now().difference(lastSeen) <= _onlineFreshnessWindow;
  }

  Stream<QuerySnapshot> get _onlineUsersStream {
    return _firestore
        .collection('users')
        .where('isOnline', isEqualTo: true)
        .snapshots();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Online Now',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
        ),
        backgroundColor: Colors.blue.shade700,
        foregroundColor: Colors.white,
        elevation: 1,
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.info_outline),
            onPressed: _showInfoDialog,
            tooltip: 'Info',
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: RefreshIndicator(
              key: _refreshIndicatorKey,
              onRefresh: () async {
                await _updateUserOnlineStatus(true);
                if (mounted) setState(() {});
              },
              child: StreamBuilder<QuerySnapshot>(
                stream: _onlineUsersStream,
                builder: (context, snapshot) {
                  return Column(
                    children: [
                      _buildConnectionStatus(snapshot),
                      Expanded(child: _buildContent(snapshot)),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildConnectionStatus(AsyncSnapshot<QuerySnapshot> snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting &&
        !snapshot.hasData) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        color: Colors.blue.shade50,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.blue.shade700,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Checking online users...',
              style: TextStyle(
                color: Colors.blue.shade700,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    if (snapshot.hasError) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        color: Colors.orange.shade100,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.wifi_off, size: 16, color: Colors.orange.shade800),
            const SizedBox(width: 8),
            Text(
              'Connection issue - Pull to refresh',
              style: TextStyle(
                color: Colors.orange.shade800,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildContent(AsyncSnapshot<QuerySnapshot> snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting &&
        !snapshot.hasData) {
      return _buildShimmerLoader();
    }

    if (snapshot.hasError) {
      return _buildErrorState(snapshot.error.toString());
    }

    if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
      return _buildEmptyState();
    }

    final currentUserId = _auth.currentUser?.uid;
    final activeUsers =
        snapshot.data!.docs.where((user) {
          if (user.id == currentUserId) return false;
          final data = (user.data() as Map<String, dynamic>?) ?? {};
          return _isActivelyOnline(data);
        }).toList();

    if (activeUsers.isEmpty) {
      return _buildEmptyState();
    }

    return _buildUserList(activeUsers);
  }

  Widget _buildShimmerLoader() {
    return ListView.builder(
      padding: const EdgeInsets.all(16.0),
      itemCount: 8,
      itemBuilder: (context, index) {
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
                  width: 50,
                  height: 50,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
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
                      Container(width: 100, height: 14, color: Colors.white),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildErrorState(String error) {
    String errorMessage = 'Please check your internet connection.';
    String errorTitle = 'Connection Error';

    if (error.contains('PERMISSION_DENIED') ||
        error.contains('permission-denied')) {
      errorTitle = 'Permission Denied';
      errorMessage =
          "You don't have permission to view online users. Please check Firestore security rules.";
    } else if (error.contains('UNAVAILABLE') || error.contains('unavailable')) {
      errorTitle = 'Service Unavailable';
      errorMessage =
          'Firestore service is temporarily unavailable. Please try again later.';
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(24.0),
      children: [
        const SizedBox(height: 60),
        Icon(Icons.error_outline, size: 64, color: Colors.red.shade400),
        const SizedBox(height: 16),
        Text(
          errorTitle,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: Colors.red,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          errorMessage,
          style: TextStyle(fontSize: 15, color: Colors.grey.shade600),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: () => _refreshIndicatorKey.currentState?.show(),
              icon: const Icon(Icons.refresh),
              label: const Text('Try Again'),
              style: FilledButton.styleFrom(
                backgroundColor: Colors.blue.shade700,
                foregroundColor: Colors.white,
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/home');
                }
              },
              icon: const Icon(Icons.arrow_back),
              label: const Text('Go Back'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(24.0),
      children: [
        const SizedBox(height: 80),
        Icon(
          Icons.people_outline_rounded,
          size: 80,
          color: Colors.grey.shade400,
        ),
        const SizedBox(height: 20),
        const Text(
          'No Users Online',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: Colors.grey,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          "When users are active, they'll appear here.",
          style: TextStyle(fontSize: 16, color: Colors.grey.shade600),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          'Check back later to connect with others',
          style: TextStyle(fontSize: 14, color: Colors.grey.shade500),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        Center(
          child: FilledButton.icon(
            onPressed: () => _refreshIndicatorKey.currentState?.show(),
            icon: const Icon(Icons.refresh),
            label: const Text('Refresh'),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.blue.shade700,
              foregroundColor: Colors.white,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildUserList(List<QueryDocumentSnapshot> users) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: Colors.grey.shade50,
          child: Row(
            children: [
              Text(
                '${users.length} user${users.length == 1 ? '' : 's'} online',
                style: TextStyle(
                  color: Colors.grey.shade600,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.green.shade100,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: Colors.green,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'LIVE',
                      style: TextStyle(
                        color: Colors.green.shade800,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            itemCount: users.length,
            itemBuilder: (context, index) {
              final user = users[index];
              final userData = (user.data() as Map<String, dynamic>?) ?? {};
              return _buildUserCard(user.id, userData);
            },
          ),
        ),
      ],
    );
  }

  String _resolveDisplayName(Map<String, dynamic> userData) {
    final fullName = (userData['fullName'] as String?)?.trim() ?? '';
    if (fullName.isNotEmpty) return fullName;

    final firstName = (userData['firstName'] as String?)?.trim() ?? '';
    final lastName = (userData['lastName'] as String?)?.trim() ?? '';
    final combined = '$firstName $lastName'.trim();
    if (combined.isNotEmpty) return combined;

    final email =
        (userData['userEmail'] as String?) ??
        (userData['email'] as String?) ??
        '';
    final prefix = email.split('@').first.trim();
    return prefix.isNotEmpty ? prefix : 'User';
  }

  Widget _buildUserCard(String userId, Map<String, dynamic> userData) {
    final displayName = _resolveDisplayName(userData);
    final profilePictureUrl = (userData['profilePictureUrl'] as String?) ?? '';
    final lastSeen = _parseLastSeen(userData['lastSeen']) ?? DateTime.now();

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        onTap: () => _navigateToUserProfile(userId),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Stack(
                children: [
                  Hero(
                    tag: 'profile_image_$userId',
                    child: CircleAvatar(
                      radius: 26,
                      backgroundColor: Colors.grey.shade200,
                      backgroundImage:
                          profilePictureUrl.isNotEmpty
                              ? CachedNetworkImageProvider(profilePictureUrl)
                              : null,
                      child:
                          profilePictureUrl.isEmpty
                              ? const Icon(
                                Icons.person,
                                size: 24,
                                color: Colors.grey,
                              )
                              : null,
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: Colors.green,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.green.shade50,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: Colors.green.shade200,
                              width: 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: const BoxDecoration(
                                  color: Colors.green,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Online now',
                                style: TextStyle(
                                  color: Colors.green.shade800,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _formatLastSeen(lastSeen),
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  IconButton(
                    onPressed: () => _startChat(userId, userData),
                    icon: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.message,
                        size: 20,
                        color: Colors.blue.shade700,
                      ),
                    ),
                    tooltip: 'Send Message',
                  ),
                  PopupMenuButton<String>(
                    icon: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.more_vert,
                        size: 20,
                        color: Colors.grey.shade700,
                      ),
                    ),
                    onSelected:
                        (value) => _handleMenuAction(value, userId, userData),
                    itemBuilder:
                        (context) => const [
                          PopupMenuItem(
                            value: 'message',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.message,
                                  size: 20,
                                  color: Colors.blue,
                                ),
                                SizedBox(width: 8),
                                Text('Send Message'),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'profile',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.person,
                                  size: 20,
                                  color: Colors.green,
                                ),
                                SizedBox(width: 8),
                                Text('View Profile'),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'share',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.share,
                                  size: 20,
                                  color: Colors.orange,
                                ),
                                SizedBox(width: 8),
                                Text('Share Profile'),
                              ],
                            ),
                          ),
                        ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _handleMenuAction(
    String action,
    String userId,
    Map<String, dynamic> userData,
  ) {
    switch (action) {
      case 'message':
        _startChat(userId, userData);
        break;
      case 'profile':
        _navigateToUserProfile(userId);
        break;
      case 'share':
        _shareUserProfile(userId, userData);
        break;
    }
  }

  Future<void> _startChat(String userId, Map<String, dynamic> userData) async {
    final currentUser = _auth.currentUser;
    if (currentUser == null) {
      _showSnackBar('Please login to start a chat');
      return;
    }

    if (currentUser.uid == userId) {
      _showSnackBar('You cannot message yourself');
      return;
    }

    final participants = [currentUser.uid, userId]..sort();
    final chatRoomId = participants.join('_');
    final otherName = _resolveDisplayName(userData);
    final otherAvatar = (userData['profilePictureUrl'] as String?) ?? '';

    try {
      String currentName = _getCurrentUserName();
      String currentAvatar = '';
      try {
        final meDoc =
            await _firestore.collection('users').doc(currentUser.uid).get();
        if (meDoc.exists && meDoc.data() != null) {
          currentName = _resolveDisplayName(meDoc.data()!);
          currentAvatar = (meDoc.data()!['profilePictureUrl'] as String?) ?? '';
        }
      } catch (_) {}

      final roomRef = _firestore.collection('chat_rooms').doc(chatRoomId);
      final existingRoom = await roomRef.get();

      await roomRef.set({
        'participants': participants,
        'participantNames': {currentUser.uid: currentName, userId: otherName},
        'participantAvatars': {
          currentUser.uid: currentAvatar,
          userId: otherAvatar,
        },
        if (!existingRoom.exists) ...{
          'lastMessage': '',
          'lastMessageTime': FieldValue.serverTimestamp(),
          'createdAt': FieldValue.serverTimestamp(),
        },
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;

      context.push(
        '/chat/$chatRoomId',
        extra: {'otherUserName': otherName, 'otherUserId': userId},
      );
    } catch (_) {
      if (mounted) {
        _showSnackBar('Failed to start chat');
      }
    }
  }

  String _getCurrentUserName() {
    final user = _auth.currentUser;
    if (user?.displayName != null && user!.displayName!.trim().isNotEmpty) {
      return user.displayName!.trim();
    }
    return user?.email?.split('@').first ?? 'You';
  }

  Future<void> _shareUserProfile(
    String userId,
    Map<String, dynamic> userData,
  ) async {
    final fullName = _resolveDisplayName(userData);
    final profileUrl = 'https://maarav1.github.io/denis-marav/profile/$userId';
    try {
      await Clipboard.setData(ClipboardData(text: profileUrl));
      await SharePlus.instance.share(
        ShareParams(text: 'Check out $fullName on ArinaCave: $profileUrl'),
      );
    } catch (_) {
      _showSnackBar('Profile link copied to clipboard');
    }
  }

  String _formatLastSeen(DateTime lastSeen) {
    final now = DateTime.now();
    final difference = now.difference(lastSeen);

    if (difference.inMinutes < 1) {
      return 'Active now';
    } else if (difference.inMinutes < 60) {
      return 'Active ${difference.inMinutes}m ago';
    } else if (difference.inHours < 24) {
      return 'Active ${difference.inHours}h ago';
    } else {
      return 'Active ${difference.inDays}d ago';
    }
  }

  void _navigateToUserProfile(String userId) {
    if (!mounted || userId.trim().isEmpty) return;
    context.push('/profile/$userId');
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showInfoDialog() {
    showDialog(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.info, color: Colors.blue),
                SizedBox(width: 8),
                Text('Online Users Info'),
              ],
            ),
            content: const Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'This screen shows users who have been active in the last 15 minutes.',
                  style: TextStyle(fontSize: 14),
                ),
                SizedBox(height: 12),
                Text(
                  'Features:',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 8),
                Text('• Tap any user to view their profile'),
                Text('• Message button to start chatting'),
                Text('• Online status updates in real time'),
                Text('• Pull down to refresh the list'),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Got it'),
              ),
            ],
          ),
    );
  }
}
