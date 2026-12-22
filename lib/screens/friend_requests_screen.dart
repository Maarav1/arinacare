import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class FriendRequestsScreen extends StatefulWidget {
  const FriendRequestsScreen({super.key});

  @override
  State<FriendRequestsScreen> createState() => _FriendRequestsScreenState();
}

class _FriendRequestsScreenState extends State<FriendRequestsScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseFunctions _functions = FirebaseFunctions.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  final Set<String> _processingIds = {};

  User? get _currentUser => _auth.currentUser;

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

    return DateFormat('MMM d, y').format(time);
  }

  void _showSnack(String message, {bool isError = false}) {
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
      context.go('/friends');
    }
  }

  Future<void> _acceptFriendRequest(
    String requestId,
    String senderId,
    String senderName,
  ) async {
    final user = _currentUser;
    if (user == null || _processingIds.contains(requestId)) return;

    setState(() => _processingIds.add(requestId));

    try {
      bool handledByFunction = false;
      try {
        final callable = _functions.httpsCallable('acceptFriendRequest');
        final result = await callable
            .call({'requestId': requestId})
            .timeout(const Duration(seconds: 6));
        final data = result.data as Map?;
        if (data?['success'] == true) {
          handledByFunction = true;
        }
      } catch (_) {}

      if (!handledByFunction) {
        final reqRef = _firestore.collection('friend_requests').doc(requestId);
        final batch = _firestore.batch();

        batch.update(reqRef, {
          'status': 'accepted',
          'acceptedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });

        // Add to both users' friends subcollection
        batch.set(
          _firestore
              .collection('users')
              .doc(user.uid)
              .collection('friends')
              .doc(senderId),
          {
            'friendId': senderId,
            'timestamp': FieldValue.serverTimestamp(),
            'createdAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );

        batch.set(
          _firestore
              .collection('users')
              .doc(senderId)
              .collection('friends')
              .doc(user.uid),
          {
            'friendId': user.uid,
            'timestamp': FieldValue.serverTimestamp(),
            'createdAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );

        await batch.commit();

        // Send accepted notification to sender
        try {
          String myName =
              user.displayName?.trim().isNotEmpty == true
                  ? user.displayName!.trim()
                  : (user.email?.split('@').first ?? 'Someone');

          final meDoc =
              await _firestore.collection('users').doc(user.uid).get();
          if (meDoc.exists && meDoc.data() != null) {
            final d = meDoc.data()!;
            final full = (d['fullName'] as String?)?.trim() ?? '';
            if (full.isNotEmpty) {
              myName = full;
            } else {
              final first = (d['firstName'] as String?)?.trim() ?? '';
              if (first.isNotEmpty) myName = first;
            }
          }

          await _firestore.collection('notifications').add({
            'type': 'friend_request_accepted',
            'targetUserId': senderId,
            'triggeredByUserId': user.uid,
            'triggeredByName': myName,
            'title': 'Friend Request Accepted',
            'body': '$myName accepted your friend request',
            'isRead': false,
            'timestamp': FieldValue.serverTimestamp(),
          });

          await _firestore.collection('users').doc(senderId).set({
            'unreadNotificationCount': FieldValue.increment(1),
          }, SetOptions(merge: true));
        } catch (_) {}
      }

      _showSnack('You and $senderName are now friends!');
    } catch (_) {
      _showSnack('Failed to accept request. Please try again.', isError: true);
    } finally {
      if (mounted) {
        setState(() => _processingIds.remove(requestId));
      }
    }
  }

  Future<void> _declineFriendRequest(String requestId) async {
    if (_processingIds.contains(requestId)) return;

    setState(() => _processingIds.add(requestId));

    try {
      bool handledByFunction = false;
      try {
        final callable = _functions.httpsCallable('declineFriendRequest');
        final result = await callable
            .call({'requestId': requestId})
            .timeout(const Duration(seconds: 6));
        final data = result.data as Map?;
        if (data?['success'] == true) {
          handledByFunction = true;
        }
      } catch (_) {}

      if (!handledByFunction) {
        await _firestore.collection('friend_requests').doc(requestId).delete();
      }

      _showSnack('Friend request declined');
    } catch (_) {
      _showSnack('Failed to decline request', isError: true);
    } finally {
      if (mounted) {
        setState(() => _processingIds.remove(requestId));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = _currentUser?.uid;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Friend Requests'),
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
                currentUserId == null
                    ? const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.person_off, size: 64, color: Colors.grey),
                          SizedBox(height: 16),
                          Text('Please sign in to view friend requests'),
                        ],
                      ),
                    )
                    : StreamBuilder<QuerySnapshot>(
                      stream:
                          _firestore
                              .collection('friend_requests')
                              .where(
                                Filter.or(
                                  Filter(
                                    'receiverId',
                                    isEqualTo: currentUserId,
                                  ),
                                  Filter('to', isEqualTo: currentUserId),
                                ),
                              )
                              .snapshots(),
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24.0),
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
                                    'Could not load friend requests',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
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

                        if (snapshot.connectionState ==
                                ConnectionState.waiting &&
                            !snapshot.hasData) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }

                        final allDocs = snapshot.data?.docs ?? [];
                        // Filter for pending status in memory and sort by date descending
                        final pendingRequests =
                            allDocs.where((doc) {
                                final d =
                                    (doc.data() as Map<String, dynamic>?) ?? {};
                                return (d['status']
                                        ?.toString()
                                        .toLowerCase()) ==
                                    'pending';
                              }).toList()
                              ..sort((a, b) {
                                final dataA =
                                    (a.data() as Map<String, dynamic>?) ?? {};
                                final dataB =
                                    (b.data() as Map<String, dynamic>?) ?? {};
                                final timeA = _parseDate(
                                  dataA['timestamp'] ?? dataA['createdAt'],
                                );
                                final timeB = _parseDate(
                                  dataB['timestamp'] ?? dataB['createdAt'],
                                );
                                return timeB.compareTo(timeA);
                              });

                        if (pendingRequests.isEmpty) {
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
                                        Icons.person_add_disabled_outlined,
                                        size: 64,
                                        color: Colors.grey,
                                      ),
                                      SizedBox(height: 16),
                                      Text(
                                        'No pending friend requests',
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.grey,
                                        ),
                                      ),
                                      SizedBox(height: 8),
                                      Text(
                                        'When someone sends you a friend request,\nit will appear here.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: Colors.grey,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        }

                        return RefreshIndicator(
                          onRefresh: () async => setState(() {}),
                          child: ListView.builder(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 10,
                            ),
                            itemCount: pendingRequests.length,
                            itemBuilder: (context, index) {
                              final request = pendingRequests[index];
                              final data =
                                  (request.data() as Map<String, dynamic>?) ??
                                  {};
                              final senderId =
                                  (data['senderId'] ?? data['from'])
                                      ?.toString() ??
                                  '';
                              final senderName =
                                  (data['senderName'] ?? data['fromName'])
                                      ?.toString()
                                      .trim() ??
                                  'User';
                              final senderImage =
                                  (data['senderImage'] ??
                                          data['fromImage'] ??
                                          '')
                                      .toString()
                                      .trim();
                              final timestamp = _parseDate(
                                data['timestamp'] ?? data['createdAt'],
                              );

                              final isProcessing = _processingIds.contains(
                                request.id,
                              );
                              final initial =
                                  senderName.isNotEmpty
                                      ? senderName[0].toUpperCase()
                                      : 'U';

                              void openProfile() {
                                if (senderId.isNotEmpty) {
                                  context.push('/userProfile/$senderId');
                                }
                              }

                              return Card(
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 5,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 6,
                                  ),
                                  leading: GestureDetector(
                                    onTap: openProfile,
                                    child: CircleAvatar(
                                      radius: 24,
                                      backgroundColor: Colors.blue.shade100,
                                      backgroundImage:
                                          senderImage.isNotEmpty
                                              ? CachedNetworkImageProvider(
                                                senderImage,
                                              )
                                              : null,
                                      child:
                                          senderImage.isEmpty
                                              ? Text(
                                                initial,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  color: Colors.blue,
                                                  fontSize: 16,
                                                ),
                                              )
                                              : null,
                                    ),
                                  ),
                                  title: GestureDetector(
                                    onTap: openProfile,
                                    child: Text(
                                      senderName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15.5,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  subtitle: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Sent you a friend request',
                                        style: TextStyle(fontSize: 13),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        _formatTimestamp(timestamp),
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: Colors.grey.shade600,
                                        ),
                                      ),
                                    ],
                                  ),
                                  trailing:
                                      isProcessing
                                          ? const SizedBox(
                                            width: 24,
                                            height: 24,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                          : Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              IconButton(
                                                icon: Container(
                                                  padding: const EdgeInsets.all(
                                                    6,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        Colors.green.shade100,
                                                    shape: BoxShape.circle,
                                                  ),
                                                  child: const Icon(
                                                    Icons.check,
                                                    color: Colors.green,
                                                    size: 18,
                                                  ),
                                                ),
                                                onPressed:
                                                    () => _acceptFriendRequest(
                                                      request.id,
                                                      senderId,
                                                      senderName,
                                                    ),
                                                tooltip: 'Accept',
                                              ),
                                              const SizedBox(width: 4),
                                              IconButton(
                                                icon: Container(
                                                  padding: const EdgeInsets.all(
                                                    6,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: Colors.red.shade100,
                                                    shape: BoxShape.circle,
                                                  ),
                                                  child: const Icon(
                                                    Icons.close,
                                                    color: Colors.red,
                                                    size: 18,
                                                  ),
                                                ),
                                                onPressed:
                                                    () => _declineFriendRequest(
                                                      request.id,
                                                    ),
                                                tooltip: 'Decline',
                                              ),
                                            ],
                                          ),
                                ),
                              );
                            },
                          ),
                        );
                      },
                    ),
          ),
        ),
      ),
    );
  }
}
