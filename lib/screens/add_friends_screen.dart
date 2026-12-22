import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class AddFriendsScreen extends StatefulWidget {
  const AddFriendsScreen({super.key});

  @override
  State<AddFriendsScreen> createState() => _AddFriendsScreenState();
}

class _AddFriendsScreenState extends State<AddFriendsScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  User? get _currentUser => FirebaseAuth.instance.currentUser;

  String _searchQuery = '';
  final Map<String, String> _requestStatus = {};
  final Set<String> _processingRequests = {};

  @override
  void initState() {
    super.initState();
    _loadExistingRequests();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadExistingRequests() async {
    final user = _currentUser;
    if (user == null) return;

    final statusMap = <String, String>{};

    try {
      // Sent requests (senderId / receiverId)
      final sentRequests = await _firestore
          .collection('friend_requests')
          .where('senderId', isEqualTo: user.uid)
          .get();

      for (final doc in sentRequests.docs) {
        final data = doc.data();
        final receiverId = data['receiverId']?.toString() ?? '';
        final status = data['status']?.toString() ?? '';
        if (receiverId.isNotEmpty && status.isNotEmpty) {
          statusMap[receiverId] = status;
        }
      }

      // Sent requests using legacy from / to fields
      final sentFromRequests = await _firestore
          .collection('friend_requests')
          .where('from', isEqualTo: user.uid)
          .get();

      for (final doc in sentFromRequests.docs) {
        final data = doc.data();
        final toId = data['to']?.toString() ?? '';
        final status = data['status']?.toString() ?? '';
        if (toId.isNotEmpty && status.isNotEmpty) {
          statusMap[toId] = status;
        }
      }

      // Accepted received requests
      final receivedRequests = await _firestore
          .collection('friend_requests')
          .where('receiverId', isEqualTo: user.uid)
          .where('status', isEqualTo: 'accepted')
          .get();

      for (final doc in receivedRequests.docs) {
        final senderId = doc.data()['senderId']?.toString() ?? '';
        if (senderId.isNotEmpty) {
          statusMap[senderId] = 'accepted';
        }
      }

      // Friends subcollection (used by FriendsScreen & ProfileScreen)
      final friendsSub = await _firestore
          .collection('users')
          .doc(user.uid)
          .collection('friends')
          .get();

      for (final doc in friendsSub.docs) {
        statusMap[doc.id] = 'accepted';
      }

      // Legacy top-level friends document
      final friendsDoc =
          await _firestore.collection('friends').doc(user.uid).get();
      if (friendsDoc.exists) {
        final friends =
            friendsDoc.data()?['friends'] as Map<String, dynamic>? ?? {};
        for (final friendId in friends.keys) {
          statusMap[friendId] = 'accepted';
        }
      }

      if (mounted) {
        setState(() {
          _requestStatus
            ..clear()
            ..addAll(statusMap);
        });
      }
    } catch (_) {}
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

  Future<void> _sendFriendRequest(
    String receiverId,
    String receiverName,
  ) async {
    final user = _currentUser;
    if (user == null ||
        receiverId == user.uid ||
        _processingRequests.contains(receiverId)) {
      return;
    }

    setState(() {
      _processingRequests.add(receiverId);
    });

    try {
      final existingRequest = await _firestore
          .collection('friend_requests')
          .where('senderId', isEqualTo: user.uid)
          .where('receiverId', isEqualTo: receiverId)
          .limit(1)
          .get();

      if (existingRequest.docs.isNotEmpty) {
        if (mounted) {
          setState(() {
            _requestStatus[receiverId] =
                existingRequest.docs.first.data()['status']?.toString() ??
                'pending';
          });
          _showSnackBar('Friend request already sent', isError: true);
        }
        return;
      }

      String senderName =
          user.displayName?.trim().isNotEmpty == true
              ? user.displayName!.trim()
              : (user.email?.split('@').first ?? 'User');
      String senderImage = '';

      try {
        final senderDoc =
            await _firestore.collection('users').doc(user.uid).get();
        if (senderDoc.exists && senderDoc.data() != null) {
          senderName = _resolveDisplayName(senderDoc.data()!);
          senderImage =
              (senderDoc.data()!['profilePictureUrl'] as String?) ?? '';
        }
      } catch (_) {}

      final reqRef = await _firestore.collection('friend_requests').add({
        'senderId': user.uid,
        'receiverId': receiverId,
        'from': user.uid,
        'to': receiverId,
        'senderName': senderName,
        'toName': receiverName,
        'senderImage': senderImage,
        'status': 'pending',
        'timestamp': FieldValue.serverTimestamp(),
        'createdAt': FieldValue.serverTimestamp(),
      });

      try {
        await _firestore.collection('notifications').add({
          'type': 'friend_request',
          'targetUserId': receiverId,
          'triggeredByUserId': user.uid,
          'triggeredByName': senderName,
          'title': 'New Friend Request',
          'body': '$senderName sent you a friend request',
          'isRead': false,
          'timestamp': FieldValue.serverTimestamp(),
          'friendRequestId': reqRef.id,
        });

        await _firestore.collection('users').doc(receiverId).set({
          'unreadNotificationCount': FieldValue.increment(1),
        }, SetOptions(merge: true));
      } catch (_) {}

      if (mounted) {
        setState(() {
          _requestStatus[receiverId] = 'pending';
        });
        _showSnackBar('Friend request sent to $receiverName');
      }
    } catch (_) {
      _showSnackBar('Failed to send request. Please try again.', isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _processingRequests.remove(receiverId);
        });
      }
    }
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

  Widget _buildUserListItem(DocumentSnapshot user) {
    final data = (user.data() as Map<String, dynamic>?) ?? {};
    final userId = user.id;
    final profilePictureUrl = (data['profilePictureUrl'] as String?) ?? '';
    final email =
        (data['email'] as String?) ?? (data['userEmail'] as String?) ?? '';
    final displayName = _resolveDisplayName(data);
    final isCurrentUser = userId == _currentUser?.uid;
    final requestStatus = _requestStatus[userId];
    final isProcessing = _processingRequests.contains(userId);

    if (isCurrentUser) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.16)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ListTile(
        leading: GestureDetector(
          onTap: () => _navigateToProfile(userId),
          child: CircleAvatar(
            radius: 24,
            backgroundColor: Colors.blue.shade100,
            backgroundImage: profilePictureUrl.isNotEmpty
                ? CachedNetworkImageProvider(profilePictureUrl)
                : null,
            child: profilePictureUrl.isEmpty
                ? Text(
                    displayName.isNotEmpty ? displayName[0].toUpperCase() : '?',
                    style: const TextStyle(
                      color: Colors.blue,
                      fontWeight: FontWeight.bold,
                    ),
                  )
                : null,
          ),
        ),
        title: Text(
          displayName,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: email.isNotEmpty
            ? Text(
                email,
                style: TextStyle(color: Colors.grey.shade600, fontSize: 13.5),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              )
            : null,
        trailing: _buildActionButton(
          userId,
          displayName,
          requestStatus,
          isProcessing,
        ),
        onTap: () => _navigateToProfile(userId),
      ),
    );
  }

  Widget _buildActionButton(
    String userId,
    String displayName,
    String? status,
    bool isProcessing,
  ) {
    if (isProcessing) {
      return const SizedBox(
        width: 24,
        height: 24,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }

    switch (status) {
      case 'pending':
        return const FilledButton.tonal(
          onPressed: null,
          child: Text('Request Sent', style: TextStyle(fontSize: 12)),
        );
      case 'accepted':
        return const FilledButton.tonal(
          onPressed: null,
          child: Text('Friends', style: TextStyle(fontSize: 12)),
        );
      default:
        return FilledButton(
          onPressed: () => _sendFriendRequest(userId, displayName),
          style: FilledButton.styleFrom(
            backgroundColor: Colors.blue.shade600,
            foregroundColor: Colors.white,
          ),
          child: const Text('Add Friend', style: TextStyle(fontSize: 12)),
        );
    }
  }

  void _navigateToProfile(String userId) {
    if (!mounted || userId.trim().isEmpty) return;
    context.push('/userProfile/$userId');
  }

  void _handleBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/friends');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: context.canPop(),
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        _handleBack();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'Add Friends',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
          ),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: _handleBack,
          ),
          elevation: 0,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(25),
                      ),
                      child: TextField(
                        controller: _searchController,
                        decoration: InputDecoration(
                          hintText: 'Search by name or email...',
                          border: InputBorder.none,
                          prefixIcon: const Icon(
                            Icons.search,
                            color: Colors.grey,
                          ),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(
                                    Icons.clear,
                                    color: Colors.grey,
                                  ),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                )
                              : null,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 15,
                          ),
                        ),
                        onChanged: (value) => setState(
                          () => _searchQuery = value.trim().toLowerCase(),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: StreamBuilder<QuerySnapshot>(
                      stream: _firestore
                          .collection('users')
                          .limit(150)
                          .snapshots(),
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.error_outline,
                                  size: 64,
                                  color: Colors.grey,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  'Error loading users',
                                  style: TextStyle(
                                    color: Colors.grey.shade600,
                                    fontSize: 16,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }

                        if (snapshot.connectionState ==
                                ConnectionState.waiting &&
                            !snapshot.hasData) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }

                        final users = snapshot.data?.docs ?? [];
                        final filteredUsers = users.where((user) {
                          if (user.id == _currentUser?.uid) return false;
                          if (_searchQuery.isEmpty) return true;

                          final data =
                              (user.data() as Map<String, dynamic>?) ?? {};
                          final first =
                              (data['firstName'] ?? '')
                                  .toString()
                                  .toLowerCase();
                          final last =
                              (data['lastName'] ?? '')
                                  .toString()
                                  .toLowerCase();
                          final full =
                              (data['fullName'] ?? '').toString().toLowerCase();
                          final email =
                              (data['email'] ?? data['userEmail'] ?? '')
                                  .toString()
                                  .toLowerCase();
                          final userName =
                              (data['userName'] ?? '').toString().toLowerCase();

                          return first.contains(_searchQuery) ||
                              last.contains(_searchQuery) ||
                              full.contains(_searchQuery) ||
                              email.contains(_searchQuery) ||
                              userName.contains(_searchQuery);
                        }).toList();

                        if (filteredUsers.isEmpty) {
                          return Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.people_outline,
                                  size: 64,
                                  color: Colors.grey,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  _searchQuery.isEmpty
                                      ? 'No other users found'
                                      : 'No users found for "$_searchQuery"',
                                  style: TextStyle(
                                    color: Colors.grey.shade600,
                                    fontSize: 16,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          );
                        }

                        return ListView.builder(
                          padding: const EdgeInsets.only(bottom: 16),
                          itemCount: filteredUsers.length,
                          itemBuilder: (context, index) {
                            return _buildUserListItem(filteredUsers[index]);
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}