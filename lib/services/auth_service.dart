import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // Current user & auth state stream
  User? get currentUser => _auth.currentUser;
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  // Safely backfill any missing fields on existing user documents
  Future<void> ensureUserDocument(User user) async {
    try {
      final userRef = _firestore.collection('users').doc(user.uid);
      final doc = await userRef.get();
      final data = doc.data() ?? {};

      final email = user.email ?? '';
      final fallbackName =
          (user.displayName != null && user.displayName!.trim().isNotEmpty)
              ? user.displayName!.trim()
              : (email.isNotEmpty ? email.split('@').first : 'User');
      final fallbackHandle =
          email
              .split('@')
              .first
              .replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '')
              .toLowerCase();

      await userRef.set({
        if (!data.containsKey('fullName')) 'fullName': fallbackName,
        if (!data.containsKey('userName'))
          'userName': fallbackHandle.isNotEmpty ? fallbackHandle : 'user',
        if (!data.containsKey('email')) 'email': email,
        if (!data.containsKey('userEmail')) 'userEmail': email,
        if (!data.containsKey('profilePictureUrl')) 'profilePictureUrl': '',
        if (!data.containsKey('unreadNotificationCount'))
          'unreadNotificationCount': 0,
        'emailVerified': user.emailVerified,
        'isOnline': true,
        'lastSeen': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('ensureUserDocument skipped: $e');
    }
  }

  // Sign in with email and password
  Future<UserCredential> signInWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );

      if (credential.user != null) {
        await ensureUserDocument(credential.user!);
      }

      return credential;
    } on FirebaseAuthException catch (e) {
      throw _getAuthErrorMessage(e.code);
    } catch (_) {
      throw 'An unexpected error occurred. Please try again.';
    }
  }

  // Create user with email and password
  Future<UserCredential?> signUpWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final userCredential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );

      // Send email verification without failing account creation if throttled
      try {
        await userCredential.user?.sendEmailVerification();
      } catch (e) {
        debugPrint('Verification email warning: $e');
      }

      return userCredential;
    } on FirebaseAuthException catch (e) {
      throw _getAuthErrorMessage(e.code);
    } catch (_) {
      throw 'An unexpected error occurred. Please try again.';
    }
  }

  // Sign out cleanly and update offline status
  Future<void> signOut() async {
    final uid = _auth.currentUser?.uid;
    if (uid != null) {
      try {
        await _firestore.collection('users').doc(uid).set({
          'isOnline': false,
          'lastSeen': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (_) {}
    }
    await _auth.signOut();
  }

  // Send password reset email
  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw _getAuthErrorMessage(e.code);
    } catch (_) {
      throw 'Failed to send password reset email. Please try again.';
    }
  }

  // Check email verification status
  Future<bool> isEmailVerified() async {
    try {
      await _auth.currentUser?.reload();
      final user = _auth.currentUser;
      final verified = user?.emailVerified ?? false;
      if (user != null && verified) {
        try {
          await _firestore.collection('users').doc(user.uid).set({
            'emailVerified': true,
          }, SetOptions(merge: true));
        } catch (_) {}
      }
      return verified;
    } catch (e) {
      debugPrint('Error reloading user: $e');
      return _auth.currentUser?.emailVerified ?? false;
    }
  }

  // Resend verification email
  Future<void> resendVerificationEmail() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw 'No signed-in user found. Please sign in again.';
    }

    try {
      await user.sendEmailVerification();
    } on FirebaseAuthException catch (e) {
      throw _getAuthErrorMessage(e.code);
    } catch (_) {
      throw 'Failed to resend verification email. Please try again.';
    }
  }

  // Error message mapping
  String _getAuthErrorMessage(String code) {
    switch (code) {
      case 'email-already-in-use':
        return 'This email is already registered. Please use a different email or sign in.';
      case 'invalid-email':
        return 'The email address is not valid. Please check and try again.';
      case 'operation-not-allowed':
        return 'Email/password accounts are not enabled. Please contact support.';
      case 'weak-password':
        return 'The password is too weak. Please choose a stronger password.';
      case 'user-disabled':
        return 'This account has been disabled. Please contact support.';
      case 'user-not-found':
        return 'No account found with this email. Please sign up first.';
      case 'wrong-password':
        return 'Incorrect password. Please try again.';
      case 'invalid-credential':
        return 'Incorrect email or password. Please check and try again.';
      case 'too-many-requests':
        return 'Too many attempts. Please try again later.';
      case 'network-request-failed':
        return 'Network error. Please check your internet connection.';
      case 'requires-recent-login':
        return 'Please sign out and sign back in to complete this action.';
      default:
        return 'An authentication error occurred. Please try again.';
    }
  }
}
