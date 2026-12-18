// lib/services/firebase_service.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

class FirebaseService {
  static FirebaseService? _instance;

  factory FirebaseService() {
    _instance ??= FirebaseService._internal();
    return _instance!;
  }

  FirebaseService._internal();

  // Check if Firebase has been initialized on the current platform
  bool get isFirebaseAvailable {
    try {
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  // Get Firebase instances
  FirebaseAuth get auth => FirebaseAuth.instance;
  FirebaseFirestore get firestore => FirebaseFirestore.instance;

  // Safe current user getters
  User? get currentUser =>
      isFirebaseAvailable ? FirebaseAuth.instance.currentUser : null;

  String? get currentUserId => currentUser?.uid;

  // Check if user is authenticated
  bool get isAuthenticated => currentUser != null;
}
