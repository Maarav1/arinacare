import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class VerifyScreen extends StatefulWidget {
  const VerifyScreen({
    super.key,
    required this.userEmail,
  });

  final String userEmail;

  @override
  State<VerifyScreen> createState() => _VerifyScreenState();
}

class _VerifyScreenState extends State<VerifyScreen> {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  bool _isLoading = false;
  bool _isResending = false;
  bool _emailResent = false;
  int _resendCooldown = 0;
  Timer? _cooldownTimer;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    super.dispose();
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    setState(() => _resendCooldown = 30);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendCooldown <= 1) {
        timer.cancel();
        setState(() => _resendCooldown = 0);
      } else {
        setState(() => _resendCooldown--);
      }
    });
  }

  void _showSnack(String message, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _verifyEmail() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);

    try {
      await _auth.currentUser?.reload();
      final user = _auth.currentUser;

      if (user == null) {
        _showSnack(
          'Session expired. Please sign in again.',
          Colors.red.shade700,
        );
        if (mounted) context.go('/login');
        return;
      }

      if (user.emailVerified) {
        try {
          await FirebaseFirestore.instance
              .collection('users')
              .doc(user.uid)
              .set({'emailVerified': true}, SetOptions(merge: true));
        } catch (_) {}

        if (!mounted) return;
        _showSnack('Email verified successfully!', Colors.green.shade700);
        context.go('/home');
      } else {
        _showSnack(
          'Email not verified yet. Please check your inbox.',
          Colors.orange.shade800,
        );
      }
    } on FirebaseAuthException catch (e) {
      final msg = e.code == 'network-request-failed'
          ? 'Network error. Please check your internet connection.'
          : 'Verification check failed. Please try again.';
      _showSnack(msg, Colors.red.shade700);
    } catch (_) {
      _showSnack(
        'Verification failed. Please try again.',
        Colors.red.shade700,
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _resendVerificationEmail() async {
    if (_isResending || _resendCooldown > 0) return;

    final user = _auth.currentUser;
    if (user == null) {
      _showSnack(
        'Session expired. Please sign in again.',
        Colors.red.shade700,
      );
      if (mounted) context.go('/login');
      return;
    }

    setState(() => _isResending = true);

    try {
      await user.sendEmailVerification();
      if (!mounted) return;
      setState(() => _emailResent = true);
      _startCooldown();
      _showSnack('Verification email resent!', Colors.green.shade700);
    } on FirebaseAuthException catch (e) {
      final msg = e.code == 'too-many-requests'
          ? 'Too many requests. Please wait a minute before trying again.'
          : 'Failed to resend email. Please try again.';
      _showSnack(msg, Colors.red.shade700);
    } catch (_) {
      _showSnack('Failed to resend email. Please try again.', Colors.red.shade700);
    } finally {
      if (mounted) {
        setState(() => _isResending = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Verify Email'),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const SizedBox(height: 24),
                  Icon(
                    Icons.mark_email_unread_outlined,
                    size: 80,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Verify Your Email Address',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    "We've sent a verification email to:",
                    style: TextStyle(fontSize: 16, color: Colors.grey),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.userEmail,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: Colors.blue,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Please check your inbox and click the verification link to activate your account.',
                    style: TextStyle(fontSize: 16),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 28),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.blue.shade100),
                    ),
                    child: const Column(
                      children: [
                        Icon(
                          Icons.lightbulb_outline,
                          color: Colors.blue,
                          size: 24,
                        ),
                        SizedBox(height: 8),
                        Text(
                          "Tip: Check your spam or junk folder if you don't see the email.",
                          style: TextStyle(fontSize: 14, color: Colors.blue),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 36),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _isLoading ? null : _verifyEmail,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      child: _isLoading
                          ? const SizedBox(
                              height: 22,
                              width: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              "I've Verified My Email",
                              style: TextStyle(fontSize: 16),
                            ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: (_isResending || _resendCooldown > 0)
                          ? null
                          : _resendVerificationEmail,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: _isResending
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.email_outlined, size: 20),
                                const SizedBox(width: 8),
                                Text(
                                  _resendCooldown > 0
                                      ? 'Resend in ${_resendCooldown}s'
                                      : 'Resend Verification Email',
                                ),
                                if (_emailResent && _resendCooldown == 0)
                                  const Padding(
                                    padding: EdgeInsets.only(left: 8),
                                    child: Icon(
                                      Icons.check,
                                      size: 16,
                                      color: Colors.green,
                                    ),
                                  ),
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextButton(
                    onPressed: () => context.go('/login'),
                    child: const Text('Back to Login'),
                  ),
                  const SizedBox(height: 16),
                  ExpansionTile(
                    title: const Text('Having trouble?'),
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Common issues:',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 8),
                            const Text('1. Email went to spam folder'),
                            const Text('2. Wrong email address entered'),
                            const Text('3. Verification link expired'),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () {
                                _showSnack(
                                  'Contact support at: support@arina.app',
                                  Colors.blueGrey.shade700,
                                );
                              },
                              icon: const Icon(Icons.support_agent),
                              label: const Text('Contact Support'),
                            ),
                          ],
                        ),
                      ),
                    ],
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