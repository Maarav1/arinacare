import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shimmer/shimmer.dart';

class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key});

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FirebaseFunctions _functions = FirebaseFunctions.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  String _searchQuery = '';
  bool _showFriendsList = true;
  final Map<String, String> _requestStatus = {};
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _searchDebounceTimer;

  User? get _currentUser => FirebaseAuth.instance.currentUser;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    _searchFocusNode.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (!_searchFocusNode.hasFocus && _searchQuery.isEmpty && mounted) {
      setState(() => _showFriendsList = true);
    }
  }

  void _onSearchChanged() {
    if (_searchDebounceTimer?.isActive ?? false) {
      _searchDebounceTimer?.cancel();
    }

    _searchDebounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) {
        setState(() {
          _searchQuery = _searchController.text.trim();
          _showFriendsList = _searchQuery.isEmpty;
        });
      }
    });
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _searchFocusNode.removeListener(_onFocusChange);
    _searchFocusNode.dispose();
    _searchDebounceTimer?.cancel();
    super.dispose();
  }

  static DateTime? _parseDate(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String && raw.isNotEmpty) return DateTime.tryParse(raw);
    return null;
  }

  Future<void> _sendFriendRequest(
    String recipientId,
    String recipientName,
  ) async {
    final user = _currentUser;
    if (user == null) {
      _showErrorSnackBar('Please sign in to add friends');
      return;
    }

    if (recipientId == user.uid) {
      _showErrorSnackBar('You cannot send a friend request to yourself');
      return;
    }

    if (_requestStatus[recipientId] == 'sending') return;

    setState(() {
      _requestStatus[recipientId] = 'sending';
    });

    try {
      try {
        final HttpsCallable callable = _functions.httpsCallable(
          'sendFriendRequest',
        );
        final result = await callable
            .call({'toUserId': recipientId, 'currentUserId': user.uid})
            .timeout(const Duration(seconds: 10));

        final data = result.data as Map?;
        if (data?['success'] == true) {
          if (!mounted) return;
          _showSuccessSnackBar('Friend request sent successfully!');
          setState(() => _requestStatus[recipientId] = 'sent');
          return;
        }
      } on FirebaseFunctionsException {
        // Fall through to direct Firestore fallback
      } on TimeoutException {
        // Fall through to direct Firestore fallback
      }

      final requestId = '${user.uid}_$recipientId';
      final existing =
          await _firestore.collection('friend_requests').doc(requestId).get();
      if (existing.exists) {
        if (!mounted) return;
        _showSuccessSnackBar('Friend request already sent');
        setState(() => _requestStatus[recipientId] = 'sent');
        return;
      }

      await _firestore.collection('friend_requests').doc(requestId).set({
        'from': user.uid,
        'to': recipientId,
        'senderId': user.uid,
        'receiverId': recipientId,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
        'fromName': user.displayName ?? user.email?.split('@').first ?? 'User',
        'toName': recipientName,
      });

      if (!mounted) return;
      _showSuccessSnackBar('Friend request sent successfully!');
      setState(() => _requestStatus[recipientId] = 'sent');
    } catch (_) {
      if (!mounted) return;
      setState(() => _requestStatus[recipientId] = 'error');
      _showErrorSnackBar('Failed to send friend request. Please try again.');
    }
  }

  void _showSuccessSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.green.shade600,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  void _showErrorSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red.shade600,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        action: SnackBarAction(
          label: 'Dismiss',
          textColor: Colors.white,
          onPressed: () => ScaffoldMessenger.of(context).hideCurrentSnackBar(),
        ),
      ),
    );
  }

  String _resolveDisplayName(Map<String, dynamic> data) {
    final full = (data['fullName'] as String?)?.trim() ?? '';
    if (full.isNotEmpty) return full;

    final firstName = (data['firstName'] as String?)?.trim() ?? '';
    final lastName = (data['lastName'] as String?)?.trim() ?? '';
    final combined = '$firstName $lastName'.trim();
    if (combined.isNotEmpty) return combined;

    final email =
        (data['email'] as String?) ?? (data['userEmail'] as String?) ?? '';
    final prefix = email.split('@').first.trim();
    return prefix.isNotEmpty ? prefix : 'User';
  }

  Widget _buildFriendListItem(
    DocumentSnapshot friend, {
    required bool isCurrentFriend,
  }) {
    final data = (friend.data() as Map<String, dynamic>?) ?? {};
    final profilePictureUrl = (data['profilePictureUrl'] as String?) ?? '';
    final displayName = _resolveDisplayName(data);
    final email =
        (data['email'] as String?) ?? (data['userEmail'] as String?) ?? '';
    final userId = friend.id;
    final requestStatus = _requestStatus[userId] ?? '';
    final lastSeen = _parseDate(data['lastSeen']);
    final isRecentlyOnline =
        data['isOnline'] == true &&
        lastSeen != null &&
        DateTime.now().difference(lastSeen).inMinutes <= 15;

    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.15)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ListTile(
        leading: Stack(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: colorScheme.primary.withValues(alpha: 0.12),
              backgroundImage:
                  profilePictureUrl.isNotEmpty
                      ? CachedNetworkImageProvider(profilePictureUrl)
                      : null,
              child:
                  profilePictureUrl.isEmpty
                      ? Text(
                        displayName.isNotEmpty
                            ? displayName[0].toUpperCase()
                            : 'U',
                        style: TextStyle(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      )
                      : null,
            ),
            if (isCurrentFriend && isRecentlyOnline)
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
        title: Text(
          displayName,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (email.isNotEmpty)
              Text(
                email,
                style: TextStyle(
                  color: colorScheme.onSurface.withValues(alpha: 0.65),
                  fontSize: 13.5,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            if (isCurrentFriend)
              Text(
                isRecentlyOnline
                    ? 'Online now'
                    : lastSeen != null
                    ? 'Last seen ${_formatLastSeen(lastSeen)}'
                    : 'Offline',
                style: TextStyle(
                  color: isRecentlyOnline ? Colors.green : Colors.grey,
                  fontSize: 12,
                ),
              ),
          ],
        ),
        trailing:
            isCurrentFriend
                ? _buildFriendOptions(userId, data)
                : _buildFriendRequestButton(userId, displayName, requestStatus),
        onTap: () => context.push('/userProfile/$userId'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      ),
    );
  }

  String _formatLastSeen(DateTime lastSeen) {
    final now = DateTime.now();
    final difference = now.difference(lastSeen);

    if (difference.inMinutes < 1) return 'just now';
    if (difference.inMinutes < 60) return '${difference.inMinutes}m ago';
    if (difference.inHours < 24) return '${difference.inHours}h ago';
    if (difference.inDays < 7) return '${difference.inDays}d ago';
    return '${(difference.inDays / 7).floor()}w ago';
  }

  Future<void> _openDirectChat(
    String otherUserId,
    Map<String, dynamic> otherData,
  ) async {
    final me = _currentUser;
    if (me == null) {
      _showErrorSnackBar('Please sign in to send messages');
      return;
    }

    final participants = [me.uid, otherUserId]..sort();
    final chatRoomId = participants.join('_');
    final otherName = _resolveDisplayName(otherData);
    final otherAvatar = (otherData['profilePictureUrl'] as String?) ?? '';

    try {
      String myName = me.displayName ?? me.email?.split('@').first ?? 'User';
      String myAvatar = '';
      try {
        final myDoc = await _firestore.collection('users').doc(me.uid).get();
        if (myDoc.exists && myDoc.data() != null) {
          myName = _resolveDisplayName(myDoc.data()!);
          myAvatar = (myDoc.data()!['profilePictureUrl'] as String?) ?? '';
        }
      } catch (_) {}

      final roomRef = _firestore.collection('chat_rooms').doc(chatRoomId);
      final existing = await roomRef.get();

      await roomRef.set({
        'participants': participants,
        'participantNames': {me.uid: myName, otherUserId: otherName},
        'participantAvatars': {me.uid: myAvatar, otherUserId: otherAvatar},
        if (!existing.exists) ...{
          'lastMessage': '',
          'lastMessageTime': FieldValue.serverTimestamp(),
          'createdAt': FieldValue.serverTimestamp(),
        },
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (mounted) {
        context.push('/chat/$chatRoomId');
      }
    } catch (_) {
      _showErrorSnackBar('Could not open chat');
    }
  }

  Widget _buildFriendOptions(String userId, Map<String, dynamic> userData) {
    return PopupMenuButton<String>(
      icon: Icon(
        Icons.more_vert,
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
      ),
      onSelected: (value) {
        if (value == 'remove') {
          _removeFriend(userId);
        } else if (value == 'message') {
          _openDirectChat(userId, userData);
        }
      },
      itemBuilder:
          (context) => const [
            PopupMenuItem(
              value: 'message',
              child: Row(
                children: [
                  Icon(Icons.message, size: 20, color: Colors.blue),
                  SizedBox(width: 8),
                  Text('Send Message'),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'remove',
              child: Row(
                children: [
                  Icon(Icons.person_remove, color: Colors.red, size: 20),
                  SizedBox(width: 8),
                  Text('Remove Friend', style: TextStyle(color: Colors.red)),
                ],
              ),
            ),
          ],
    );
  }

  Widget _buildFriendRequestButton(
    String userId,
    String displayName,
    String requestStatus,
  ) {
    final buttonColor = Theme.of(context).colorScheme.primary;

    switch (requestStatus) {
      case 'sending':
        return SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation<Color>(buttonColor),
          ),
        );
      case 'sent':
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.green.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.green),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.check, color: Colors.green, size: 16),
              SizedBox(width: 4),
              Text(
                'Sent',
                style: TextStyle(
                  color: Colors.green,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        );
      case 'error':
        return IconButton(
          icon: const Icon(Icons.refresh, color: Colors.orange),
          onPressed: () => _sendFriendRequest(userId, displayName),
          tooltip: 'Retry',
        );
      default:
        return FilledButton.tonal(
          onPressed: () => _sendFriendRequest(userId, displayName),
          style: FilledButton.styleFrom(
            backgroundColor: buttonColor.withValues(alpha: 0.12),
            foregroundColor: buttonColor,
          ),
          child: const Text('Add Friend'),
        );
    }
  }

  Future<void> _removeFriend(String friendId) async {
    final uid = _currentUser?.uid;
    if (uid == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Remove Friend'),
            content: const Text('Are you sure you want to remove this friend?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text(
                  'Remove',
                  style: TextStyle(color: Colors.red),
                ),
              ),
            ],
          ),
    );

    if (confirmed == true) {
      try {
        final batch = _firestore.batch();
        batch.delete(
          _firestore
              .collection('users')
              .doc(uid)
              .collection('friends')
              .doc(friendId),
        );
        batch.delete(
          _firestore
              .collection('users')
              .doc(friendId)
              .collection('friends')
              .doc(uid),
        );
        await batch.commit();

        if (!mounted) return;
        _showSuccessSnackBar('Friend removed successfully');
      } catch (_) {
        if (!mounted) return;
        _showErrorSnackBar('Error removing friend');
      }
    }
  }

  Widget _buildSearchField() {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Container(
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: BorderRadius.circular(25),
          border: Border.all(color: Colors.grey.withValues(alpha: 0.2)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: TextField(
          controller: _searchController,
          focusNode: _searchFocusNode,
          decoration: InputDecoration(
            hintText: 'Search friends by name or email...',
            prefixIcon: Icon(
              Icons.search,
              color: colorScheme.onSurface.withValues(alpha: 0.6),
            ),
            border: InputBorder.none,
            suffixIcon:
                _searchQuery.isNotEmpty
                    ? IconButton(
                      icon: Icon(
                        Icons.clear,
                        color: colorScheme.onSurface.withValues(alpha: 0.6),
                      ),
                      onPressed: () {
                        _searchController.clear();
                        _searchFocusNode.unfocus();
                        setState(() {
                          _searchQuery = '';
                          _showFriendsList = true;
                        });
                      },
                    )
                    : null,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 16,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFriendsCount(int count) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(Icons.people, color: colorScheme.primary, size: 24),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$count ${count == 1 ? 'Friend' : 'Friends'}',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: colorScheme.primary,
                ),
              ),
              Text(
                count == 0
                    ? 'Start building your network!'
                    : 'Your friend circle',
                style: TextStyle(
                  fontSize: 12,
                  color: colorScheme.onSurface.withValues(alpha: 0.65),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildShimmerLoader() {
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: 6,
      itemBuilder: (context, index) {
        return Shimmer.fromColors(
          baseColor: Colors.grey.shade300,
          highlightColor: Colors.grey.shade100,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade400,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: double.infinity,
                        height: 16,
                        color: Colors.grey.shade400,
                      ),
                      const SizedBox(height: 8),
                      Container(
                        width: 120,
                        height: 12,
                        color: Colors.grey.shade400,
                      ),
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

  Widget _buildEmptyState(bool isSearch) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isSearch ? Icons.search_off : Icons.people_outline,
              size: 72,
              color: onSurface.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 16),
            Text(
              isSearch ? 'No users found' : 'No friends yet',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: onSurface.withValues(alpha: 0.8),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              isSearch
                  ? 'Try searching with different keywords'
                  : 'Search for people or tap Add Friends above!',
              textAlign: TextAlign.center,
              style: TextStyle(color: onSurface.withValues(alpha: 0.6)),
            ),
            if (!isSearch) ...[
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () {
                  setState(() {
                    _searchController.clear();
                    _showFriendsList = false;
                  });
                  _searchFocusNode.requestFocus();
                },
                icon: const Icon(Icons.search),
                label: const Text('Find Friends'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final uid = _currentUser?.uid;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Friends',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: Theme.of(context).colorScheme.surface,
        elevation: 0,
        // Always show back button that safely returns to previous screen or Home
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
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
            icon: const Icon(Icons.person_add_alt_1),
            onPressed: () => context.push('/add'),
            tooltip: 'Add Friends',
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child:
                uid == null
                    ? const Center(
                      child: Text('Please sign in to view friends.'),
                    )
                    : Column(
                      children: [
                        _buildSearchField(),
                        if (_showFriendsList)
                          StreamBuilder<QuerySnapshot>(
                            stream:
                                _firestore
                                    .collection('users')
                                    .doc(uid)
                                    .collection('friends')
                                    .snapshots(),
                            builder: (context, friendsSnapshot) {
                              final friendsCount =
                                  friendsSnapshot.data?.docs.length ?? 0;
                              return _buildFriendsCount(friendsCount);
                            },
                          ),
                        Expanded(
                          child:
                              _showFriendsList
                                  ? _buildFriendsList(uid)
                                  : _buildSearchResults(uid),
                        ),
                      ],
                    ),
          ),
        ),
      ),
    );
  }

  Widget _buildFriendsList(String uid) {
    return StreamBuilder<QuerySnapshot>(
      stream:
          _firestore
              .collection('users')
              .doc(uid)
              .collection('friends')
              .snapshots(),
      builder: (context, friendsSnapshot) {
        if (friendsSnapshot.connectionState == ConnectionState.waiting &&
            !friendsSnapshot.hasData) {
          return _buildShimmerLoader();
        }

        if (friendsSnapshot.hasError) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline, size: 64, color: Colors.red),
                const SizedBox(height: 16),
                Text(
                  'Error loading friends',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: () => setState(() {}),
                  child: const Text('Try Again'),
                ),
              ],
            ),
          );
        }

        final friends = friendsSnapshot.data?.docs ?? [];
        if (friends.isEmpty) {
          return _buildEmptyState(false);
        }

        return FutureBuilder<List<DocumentSnapshot>>(
          future: Future.wait(
            friends.map(
              (friendDoc) =>
                  _firestore.collection('users').doc(friendDoc.id).get(),
            ),
          ),
          builder: (context, userSnapshot) {
            if (userSnapshot.connectionState == ConnectionState.waiting) {
              return _buildShimmerLoader();
            }

            if (userSnapshot.hasError) {
              return Center(child: Text('Error: ${userSnapshot.error}'));
            }

            final validUsers =
                (userSnapshot.data ?? [])
                    .where((doc) => doc.exists && doc.data() != null)
                    .toList();

            if (validUsers.isEmpty) {
              return _buildEmptyState(false);
            }

            return RefreshIndicator(
              onRefresh: () async => setState(() {}),
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: validUsers.length,
                separatorBuilder: (context, index) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  return _buildFriendListItem(
                    validUsers[index],
                    isCurrentFriend: true,
                  );
                },
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSearchResults(String uid) {
    if (_searchQuery.isEmpty) {
      return _buildEmptyState(true);
    }

    final normalizedQuery = _searchQuery.toLowerCase();

    return FutureBuilder<List<dynamic>>(
      future: Future.wait([
        _firestore.collection('users').limit(150).get(),
        _firestore.collection('users').doc(uid).collection('friends').get(),
      ]),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _buildShimmerLoader();
        }

        if (snapshot.hasError || !snapshot.hasData) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('Could not search users.'),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: () => setState(() {}),
                  child: const Text('Retry'),
                ),
              ],
            ),
          );
        }

        final usersSnap = snapshot.data![0] as QuerySnapshot;
        final friendsSnap = snapshot.data![1] as QuerySnapshot;

        final existingIds = friendsSnap.docs.map((d) => d.id).toSet()..add(uid);

        final results =
            usersSnap.docs.where((userDoc) {
              if (existingIds.contains(userDoc.id)) return false;
              final data = (userDoc.data() as Map<String, dynamic>?) ?? {};
              final firstName =
                  (data['firstName'] ?? '').toString().toLowerCase();
              final lastName =
                  (data['lastName'] ?? '').toString().toLowerCase();
              final fullName =
                  (data['fullName'] ?? '').toString().toLowerCase();
              final email =
                  (data['email'] ?? data['userEmail'] ?? '')
                      .toString()
                      .toLowerCase();
              final displayName =
                  (data['displayName'] ?? '').toString().toLowerCase();
              final userName =
                  (data['userName'] ?? '').toString().toLowerCase();

              return firstName.contains(normalizedQuery) ||
                  lastName.contains(normalizedQuery) ||
                  fullName.contains(normalizedQuery) ||
                  email.contains(normalizedQuery) ||
                  displayName.contains(normalizedQuery) ||
                  userName.contains(normalizedQuery);
            }).toList();

        if (results.isEmpty) {
          return _buildEmptyState(true);
        }

        return ListView.separated(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: results.length,
          separatorBuilder: (context, index) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            return _buildFriendListItem(results[index], isCurrentFriend: false);
          },
        );
      },
    );
  }
}
