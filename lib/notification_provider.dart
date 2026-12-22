import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

class NotificationProvider with ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<QuerySnapshot>? _notificationSubscription;

  int _unreadCount = 0;
  bool _isDisposed = false;

  int get unreadCount => _unreadCount;

  NotificationProvider() {
    _startListening();
  }

  void _safeNotify() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  void _startListening() {
    _authSubscription = _auth.authStateChanges().listen((user) {
      if (user != null) {
        _setupNotificationStream(user.uid);
      } else {
        _notificationSubscription?.cancel();
        _notificationSubscription = null;
        _unreadCount = 0;
        _safeNotify();
      }
    }, onError: (_) {});
  }

  void _setupNotificationStream(String userId) {
    _notificationSubscription?.cancel();
    _notificationSubscription = _firestore
        .collection('notifications')
        .where('targetUserId', isEqualTo: userId)
        .where('isRead', isEqualTo: false)
        .snapshots()
        .listen((snapshot) {
          _unreadCount = snapshot.docs.length;
          _safeNotify();
        }, onError: (_) {});
  }

  Future<void> markAllAsRead() async {
    final uid = _auth.currentUser?.uid;
    _unreadCount = 0;
    _safeNotify();

    if (uid == null) return;

    try {
      final unreadDocs =
          await _firestore
              .collection('notifications')
              .where('targetUserId', isEqualTo: uid)
              .where('isRead', isEqualTo: false)
              .get();

      if (unreadDocs.docs.isNotEmpty) {
        final batch = _firestore.batch();
        for (final doc in unreadDocs.docs) {
          batch.update(doc.reference, {'isRead': true});
        }
        await batch.commit();
      }

      await _firestore.collection('users').doc(uid).set({
        'unreadNotificationCount': 0,
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  @override
  void dispose() {
    _isDisposed = true;
    _authSubscription?.cancel();
    _notificationSubscription?.cancel();
    super.dispose();
  }
}
