import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  bool _isLoading = true;
  bool _isBusy = false;

  bool _emailVisibility = false;
  bool _phoneVisibility = false;
  bool _showOnlineStatus = true;
  bool _emailVerified = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final user = _auth.currentUser;
    if (user == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    try {
      await user.reload();
    } catch (_) {}

    final refreshedUser = _auth.currentUser;
    _emailVerified = refreshedUser?.emailVerified ?? false;

    try {
      final doc = await _firestore.collection('users').doc(user.uid).get();
      final data = doc.data() ?? {};

      if (mounted) {
        setState(() {
          _emailVisibility = data['emailVisibility'] == true;
          _phoneVisibility = data['phoneVisibility'] == true;
          _showOnlineStatus = data['isOnline'] != false;
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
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

  Future<void> _updatePrivacyField(String field, bool value) async {
    final user = _auth.currentUser;
    if (user == null) return;

    try {
      await _firestore.collection('users').doc(user.uid).set({
        field: value,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {
      _showSnack('Could not save setting. Check connection.', isError: true);
      await _loadSettings();
    }
  }

  Future<void> _sendPasswordReset() async {
    final email = _auth.currentUser?.email ?? '';
    if (email.isEmpty) {
      _showSnack('No email found for this account.', isError: true);
      return;
    }

    setState(() => _isBusy = true);
    try {
      await _auth.sendPasswordResetEmail(email: email);
      _showSnack('Password reset email sent to $email');
    } on FirebaseAuthException catch (e) {
      final msg =
          e.code == 'too-many-requests'
              ? 'Too many requests. Please wait before trying again.'
              : 'Failed to send reset email.';
      _showSnack(msg, isError: true);
    } catch (_) {
      _showSnack('Failed to send reset email.', isError: true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _resendVerification() async {
    final user = _auth.currentUser;
    if (user == null) return;

    setState(() => _isBusy = true);
    try {
      await user.sendEmailVerification();
      _showSnack('Verification email sent! Check your inbox.');
    } on FirebaseAuthException catch (e) {
      final msg =
          e.code == 'too-many-requests'
              ? 'Too many requests. Please wait a minute.'
              : 'Could not send verification email.';
      _showSnack(msg, isError: true);
    } catch (_) {
      _showSnack('Could not send verification email.', isError: true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _clearImageCache() {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    _showSnack('Image cache cleared');
  }

  Future<void> _signOut() async {
    if (_isBusy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Sign Out'),
            content: const Text('Are you sure you want to sign out?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: FilledButton.styleFrom(backgroundColor: Colors.red),
                child: const Text('Sign Out'),
              ),
            ],
          ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isBusy = true);
    try {
      final uid = _auth.currentUser?.uid;
      if (uid != null) {
        try {
          await _firestore
              .collection('users')
              .doc(uid)
              .set({
                'isOnline': false,
                'lastSeen': FieldValue.serverTimestamp(),
              }, SetOptions(merge: true))
              .timeout(const Duration(seconds: 3));
        } catch (_) {}
      }

      await _auth.signOut();
      if (mounted) context.go('/login');
    } catch (_) {
      _showSnack('Error signing out. Please try again.', isError: true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _deleteAccount() async {
    final user = _auth.currentUser;
    if (user == null || _isBusy) return;

    final email = user.email ?? '';
    if (email.isEmpty) {
      _showSnack(
        'Cannot delete account without email verification.',
        isError: true,
      );
      return;
    }

    final passwordController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final String? password = await showDialog<String>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Delete Account'),
            content: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'This will permanently delete your account and profile data. This action cannot be undone.\n\nEnter your password to confirm:',
                    style: TextStyle(fontSize: 14),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: passwordController,
                    obscureText: true,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Password',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.lock_outline),
                    ),
                    validator:
                        (val) =>
                            (val == null || val.isEmpty)
                                ? 'Password is required'
                                : null,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (formKey.currentState?.validate() ?? false) {
                    Navigator.pop(ctx, passwordController.text);
                  }
                },
                style: FilledButton.styleFrom(backgroundColor: Colors.red),
                child: const Text('Delete Permanently'),
              ),
            ],
          ),
    );

    passwordController.dispose();

    if (password == null || password.isEmpty || !mounted) return;

    setState(() => _isBusy = true);
    try {
      final credential = EmailAuthProvider.credential(
        email: email,
        password: password,
      );
      await user.reauthenticateWithCredential(credential);

      // Remove user profile document while still authenticated
      try {
        await _firestore.collection('users').doc(user.uid).delete();
      } catch (_) {}

      await user.delete();

      if (mounted) {
        _showSnack('Your account has been deleted.');
        context.go('/login');
      }
    } on FirebaseAuthException catch (e) {
      String msg = 'Could not delete account.';
      if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
        msg = 'Incorrect password.';
      } else if (e.code == 'requires-recent-login') {
        msg = 'Please sign out and sign back in before deleting your account.';
      } else if (e.code == 'network-request-failed') {
        msg = 'Network error. Please check your internet connection.';
      }
      _showSnack(msg, isError: true);
    } catch (_) {
      _showSnack('Failed to delete account. Please try again.', isError: true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _auth.currentUser;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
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
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child:
                _isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : Stack(
                      children: [
                        ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            _buildSectionHeader('Account'),
                            Card(
                              child: Column(
                                children: [
                                  ListTile(
                                    leading: const Icon(
                                      Icons.person_outline,
                                      color: Colors.blue,
                                    ),
                                    title: const Text('Edit Profile'),
                                    subtitle: const Text(
                                      'Update name, bio, interests & location',
                                    ),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: () => context.push('/edit-profile'),
                                  ),
                                  const Divider(height: 1),
                                  ListTile(
                                    leading: Icon(
                                      _emailVerified
                                          ? Icons.verified_user_outlined
                                          : Icons.mark_email_unread_outlined,
                                      color:
                                          _emailVerified
                                              ? Colors.green
                                              : Colors.orange,
                                    ),
                                    title: const Text('Email Verification'),
                                    subtitle: Text(
                                      _emailVerified
                                          ? 'Verified (${user?.email ?? ''})'
                                          : 'Not verified — tap to resend email',
                                    ),
                                    trailing:
                                        _emailVerified
                                            ? const Icon(
                                              Icons.check_circle,
                                              color: Colors.green,
                                              size: 20,
                                            )
                                            : TextButton(
                                              onPressed:
                                                  _isBusy
                                                      ? null
                                                      : _resendVerification,
                                              child: const Text('Verify'),
                                            ),
                                    onTap:
                                        _emailVerified || _isBusy
                                            ? null
                                            : _resendVerification,
                                  ),
                                  const Divider(height: 1),
                                  ListTile(
                                    leading: const Icon(
                                      Icons.lock_reset,
                                      color: Colors.deepPurple,
                                    ),
                                    title: const Text('Reset Password'),
                                    subtitle: const Text(
                                      'Send a password reset link to your email',
                                    ),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: _isBusy ? null : _sendPasswordReset,
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 20),
                            _buildSectionHeader('Privacy'),
                            Card(
                              child: Column(
                                children: [
                                  SwitchListTile(
                                    title: const Text('Show Online Status'),
                                    subtitle: const Text(
                                      'Let others see when you are active',
                                    ),
                                    value: _showOnlineStatus,
                                    activeTrackColor: Colors.blue,
                                    onChanged: (val) {
                                      setState(() => _showOnlineStatus = val);
                                      _updatePrivacyField('isOnline', val);
                                    },
                                  ),
                                  const Divider(height: 1),
                                  SwitchListTile(
                                    title: const Text('Show Email on Profile'),
                                    subtitle: const Text(
                                      'Allow other users to view your email',
                                    ),
                                    value: _emailVisibility,
                                    activeTrackColor: Colors.blue,
                                    onChanged: (val) {
                                      setState(() => _emailVisibility = val);
                                      _updatePrivacyField(
                                        'emailVisibility',
                                        val,
                                      );
                                    },
                                  ),
                                  const Divider(height: 1),
                                  SwitchListTile(
                                    title: const Text('Show Phone on Profile'),
                                    subtitle: const Text(
                                      'Allow other users to view your phone number',
                                    ),
                                    value: _phoneVisibility,
                                    activeTrackColor: Colors.blue,
                                    onChanged: (val) {
                                      setState(() => _phoneVisibility = val);
                                      _updatePrivacyField(
                                        'phoneVisibility',
                                        val,
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 20),
                            _buildSectionHeader('Storage & Legal'),
                            Card(
                              child: Column(
                                children: [
                                  ListTile(
                                    leading: const Icon(
                                      Icons.cleaning_services_outlined,
                                      color: Colors.teal,
                                    ),
                                    title: const Text('Clear Image Cache'),
                                    subtitle: const Text(
                                      'Free up temporary memory cache',
                                    ),
                                    onTap: _clearImageCache,
                                  ),
                                  const Divider(height: 1),
                                  ListTile(
                                    leading: const Icon(
                                      Icons.privacy_tip_outlined,
                                      color: Colors.green,
                                    ),
                                    title: const Text('Privacy Policy'),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: () => context.push('/privacy'),
                                  ),
                                  const Divider(height: 1),
                                  ListTile(
                                    leading: const Icon(
                                      Icons.description_outlined,
                                      color: Colors.indigo,
                                    ),
                                    title: const Text('Terms of Service'),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: () => context.push('/terms'),
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 20),
                            _buildSectionHeader('Session & Danger Zone'),
                            Card(
                              child: Column(
                                children: [
                                  ListTile(
                                    leading: const Icon(
                                      Icons.exit_to_app,
                                      color: Colors.orange,
                                    ),
                                    title: const Text('Sign Out'),
                                    onTap: _isBusy ? null : _signOut,
                                  ),
                                  const Divider(height: 1),
                                  ListTile(
                                    leading: const Icon(
                                      Icons.delete_forever_outlined,
                                      color: Colors.red,
                                    ),
                                    title: const Text(
                                      'Delete Account',
                                      style: TextStyle(
                                        color: Colors.red,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    subtitle: const Text(
                                      'Permanently remove your account and profile',
                                    ),
                                    onTap: _isBusy ? null : _deleteAccount,
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 24),
                            const Center(
                              child: Text(
                                'ArinaCave v1.0.0',
                                style: TextStyle(
                                  color: Colors.grey,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            const SizedBox(height: 24),
                          ],
                        ),
                        if (_isBusy)
                          Container(
                            color: Colors.black26,
                            child: const Center(
                              child: CircularProgressIndicator(),
                            ),
                          ),
                      ],
                    ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: Colors.grey.shade600,
        ),
      ),
    );
  }
}
