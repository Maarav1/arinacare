import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const String _notifyEmail = 'denismarav@gmail.com';
  static const String _emailJsServiceId = 'service_guyffdy';
  static const String _emailJsTemplateId = 'template_bkpreuo';
  static const String _emailJsPublicKey = 'j8-N6ONzNgp_ZSdOV';

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  bool _isLoading = true;
  bool _isBusy = false;

  bool _emailVisibility = false;
  bool _phoneVisibility = false;
  bool _showOnlineStatus = true;
  bool _emailVerified = false;

  bool _deletionScheduled = false;
  DateTime? _deletionScheduledFor;
  String? _deletionReason;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSettings());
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

      final status = data['deletionStatus'] as String?;
      final scheduledTs = data['deletionScheduledFor'];
      DateTime? scheduledDate;
      if (scheduledTs is Timestamp) {
        scheduledDate = scheduledTs.toDate();
      }

      if (mounted) {
        setState(() {
          _emailVisibility = data['emailVisibility'] == true;
          _phoneVisibility = data['phoneVisibility'] == true;
          _showOnlineStatus = data['isOnline'] != false;
          _deletionScheduled = status == 'scheduled' && scheduledDate != null;
          _deletionScheduledFor = scheduledDate;
          _deletionReason = data['deletionReason'] as String?;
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

    await _performSignOut();
  }

  Future<void> _performSignOut() async {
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

  Future<void> _sendDeletionNotificationEmail({
    required String category,
    required String userId,
    required String userName,
    required String userEmail,
    required String message,
  }) async {
    try {
      await http
          .post(
            Uri.parse('https://api.emailjs.com/api/v1.0/email/send'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'service_id': _emailJsServiceId,
              'template_id': _emailJsTemplateId,
              'user_id': _emailJsPublicKey,
              'template_params': {
                'to_email': _notifyEmail,
                'from_name': userName.isNotEmpty ? userName : userEmail,
                'reply_to': userEmail.isNotEmpty ? userEmail : 'noreply@arinacave.app',
                'category': category,
                'user_id': userId,
                'message': message,
              },
            }),
          )
          .timeout(const Duration(seconds: 12));
    } catch (_) {
      // Best-effort email notification; never block Firestore state update
    }
  }

  String _formatDate(DateTime dt) {
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '${dt.year}-$m-$d';
  }

  int _daysRemaining(DateTime target) {
    final diff = target.difference(DateTime.now()).inDays;
    return diff < 0 ? 0 : diff + 1;
  }

  Future<void> _requestAccountDeletion() async {
    final user = _auth.currentUser;
    if (user == null || _isBusy) return;

    final email = user.email ?? '';
    final hasPasswordProvider = user.providerData.any(
      (p) => p.providerId == 'password',
    );

    const reasons = [
      'Taking a temporary break',
      'Privacy or safety concerns',
      'Too many notifications or distractions',
      'App bugs or technical issues',
      'I have another account',
      'Found another platform',
      'Other',
    ];

    const returnOptions = [
      'Maybe later',
      'Probably not',
      'Not sure yet',
    ];

    String selectedReason = reasons.first;
    String selectedReturn = returnOptions.first;
    bool understoodGracePeriod = false;

    final detailsController = TextEditingController();
    final confirmController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final result = await showDialog<Map<String, String>>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, dialogSetState) => AlertDialog(
          title: const Text('Request Account Deletion'),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'Your account will NOT be deleted immediately. It will be scheduled for permanent deletion after 30 days, and you can cancel anytime before then.',
                      style: TextStyle(fontSize: 12.5, color: Colors.black87),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    '1. Why do you want your account deleted?',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  InputDecorator(
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 2,
                      ),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: selectedReason,
                        isExpanded: true,
                        items: reasons
                            .map(
                              (r) => DropdownMenuItem<String>(
                                value: r,
                                child: Text(r, style: const TextStyle(fontSize: 13)),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            dialogSetState(() => selectedReason = val);
                          }
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    '2. Could you see yourself returning later?',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  InputDecorator(
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 2,
                      ),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: selectedReturn,
                        isExpanded: true,
                        items: returnOptions
                            .map(
                              (o) => DropdownMenuItem<String>(
                                value: o,
                                child: Text(o, style: const TextStyle(fontSize: 13)),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            dialogSetState(() => selectedReturn = val);
                          }
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    '3. Tell us briefly what we could improve:',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: detailsController,
                    maxLines: 3,
                    maxLength: 400,
                    decoration: const InputDecoration(
                      hintText: 'Please share your reason...',
                      border: OutlineInputBorder(),
                    ),
                    validator: (val) {
                      if (val == null || val.trim().length < 5) {
                        return 'Please enter at least 5 characters';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: confirmController,
                    obscureText: hasPasswordProvider,
                    decoration: InputDecoration(
                      labelText:
                          hasPasswordProvider
                              ? 'Enter your password to confirm'
                              : 'Type DELETE to confirm',
                      border: const OutlineInputBorder(),
                      prefixIcon: Icon(
                        hasPasswordProvider
                            ? Icons.lock_outline
                            : Icons.warning_amber_outlined,
                      ),
                    ),
                    validator: (val) {
                      final text = val?.trim() ?? '';
                      if (hasPasswordProvider) {
                        return text.isEmpty ? 'Password is required' : null;
                      }
                      return text.toUpperCase() == 'DELETE'
                          ? null
                          : 'Please type DELETE to confirm';
                    },
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: understoodGracePeriod,
                    onChanged: (val) {
                      dialogSetState(() => understoodGracePeriod = val == true);
                    },
                    title: const Text(
                      'I understand my account will be deleted in 30 days unless I cancel.',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (!(formKey.currentState?.validate() ?? false)) return;
                if (!understoodGracePeriod) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Please confirm that you understand the 30-day grace period.',
                      ),
                    ),
                  );
                  return;
                }
                Navigator.pop(ctx, {
                  'reason': selectedReason,
                  'returnLikelihood': selectedReturn,
                  'details': detailsController.text.trim(),
                  'credential': confirmController.text,
                });
              },
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              child: const Text('Schedule 30-Day Deletion'),
            ),
          ],
        ),
      ),
    );

    Future.delayed(const Duration(milliseconds: 300), () {
      detailsController.dispose();
      confirmController.dispose();
    });

    if (result == null || !mounted) return;

    setState(() => _isBusy = true);
    try {
      if (hasPasswordProvider && email.isNotEmpty) {
        final credential = EmailAuthProvider.credential(
          email: email,
          password: result['credential'] ?? '',
        );
        await user.reauthenticateWithCredential(credential);
      }

      final now = DateTime.now();
      final scheduledFor = now.add(const Duration(days: 30));
      final reason = result['reason'] ?? 'Other';
      final returnLikelihood = result['returnLikelihood'] ?? 'Not sure yet';
      final details = result['details'] ?? '';

      await _firestore.collection('users').doc(user.uid).set({
        'deletionStatus': 'scheduled',
        'deletionRequestedAt': FieldValue.serverTimestamp(),
        'deletionScheduledFor': Timestamp.fromDate(scheduledFor),
        'deletionReason': reason,
        'deletionReturnLikelihood': returnLikelihood,
        'deletionDetails': details,
        'isOnline': false,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      await _firestore.collection('deletion_requests').doc(user.uid).set({
        'userId': user.uid,
        'userEmail': email,
        'userName': user.displayName ?? '',
        'status': 'scheduled',
        'reason': reason,
        'returnLikelihood': returnLikelihood,
        'details': details,
        'requestedAt': FieldValue.serverTimestamp(),
        'scheduledFor': Timestamp.fromDate(scheduledFor),
      });

      await _sendDeletionNotificationEmail(
        category: 'Account Deletion Requested (30-Day Grace)',
        userId: user.uid,
        userName: user.displayName ?? email,
        userEmail: email,
        message: '''
Notification only — no manual action required.
If the user does not cancel within 30 days, their account is scheduled for deletion on ${_formatDate(scheduledFor)}.

User ID: ${user.uid}
User Email: $email
Display Name: ${user.displayName ?? 'N/A'}

--- Exit Survey Answers ---
Reason: $reason
Might Return Later: $returnLikelihood
Additional Details:
$details

Requested Date: ${_formatDate(now)}
Scheduled Deletion Date: ${_formatDate(scheduledFor)}
''',
      );

      if (!mounted) return;
      setState(() {
        _deletionScheduled = true;
        _deletionScheduledFor = scheduledFor;
        _deletionReason = reason;
        _showOnlineStatus = false;
      });

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Deletion Scheduled'),
          content: Text(
            'Your account is scheduled to be permanently deleted on ${_formatDate(scheduledFor)} (in 30 days).\n\n'
            'If you change your mind before that date, come back to Settings and tap "Cancel Account Deletion".',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Stay Here'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                unawaited(_performSignOut());
              },
              child: const Text('Sign Out'),
            ),
          ],
        ),
      );
    } on FirebaseAuthException catch (e) {
      String msg = 'Could not schedule deletion.';
      if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
        msg = 'Incorrect password.';
      } else if (e.code == 'requires-recent-login') {
        msg = 'Please sign out and sign back in before continuing.';
      } else if (e.code == 'network-request-failed') {
        msg = 'Network error. Please check your internet connection.';
      }
      _showSnack(msg, isError: true);
    } catch (_) {
      _showSnack(
        'Failed to schedule account deletion. Please try again.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _cancelAccountDeletion() async {
    final user = _auth.currentUser;
    if (user == null || _isBusy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel Account Deletion'),
        content: const Text(
          'Would you like to cancel your deletion request and keep your ArinaCave account?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Scheduled'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Keep My Account'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isBusy = true);
    try {
      await _firestore.collection('users').doc(user.uid).set({
        'deletionStatus': 'cancelled',
        'deletionCancelledAt': FieldValue.serverTimestamp(),
        'deletionScheduledFor': FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      await _firestore.collection('deletion_requests').doc(user.uid).set({
        'status': 'cancelled',
        'cancelledAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      await _sendDeletionNotificationEmail(
        category: 'Account Deletion Cancelled',
        userId: user.uid,
        userName: user.displayName ?? (user.email ?? 'User'),
        userEmail: user.email ?? '',
        message: '''
Notification only:
User ID ${user.uid} (${user.email ?? 'no email'}) cancelled their scheduled account deletion and chose to keep their account.
''',
      );

      if (!mounted) return;
      setState(() {
        _deletionScheduled = false;
        _deletionScheduledFor = null;
        _deletionReason = null;
      });
      _showSnack('Account deletion cancelled. Welcome back!');
    } catch (_) {
      _showSnack('Could not cancel deletion. Please try again.', isError: true);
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
                            if (_deletionScheduled &&
                                _deletionScheduledFor != null) ...[
                              Card(
                                color: Colors.red.shade50,
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.schedule_outlined,
                                            color: Colors.red.shade700,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              'Account Deletion Scheduled',
                                              style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: Colors.red.shade800,
                                                fontSize: 15,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        'Your account will be permanently deleted on ${_formatDate(_deletionScheduledFor!)} '
                                        '(${_daysRemaining(_deletionScheduledFor!)} days remaining).'
                                        '${_deletionReason != null ? '\nReason: $_deletionReason' : ''}',
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                      const SizedBox(height: 12),
                                      SizedBox(
                                        width: double.infinity,
                                        child: FilledButton.icon(
                                          onPressed:
                                              _isBusy
                                                  ? null
                                                  : _cancelAccountDeletion,
                                          icon: const Icon(Icons.restore),
                                          label: const Text(
                                            'Cancel Account Deletion',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],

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
                                      unawaited(
                                        _updatePrivacyField('isOnline', val),
                                      );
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
                                      unawaited(
                                        _updatePrivacyField(
                                          'emailVisibility',
                                          val,
                                        ),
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
                                      unawaited(
                                        _updatePrivacyField(
                                          'phoneVisibility',
                                          val,
                                        ),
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
                                  if (_deletionScheduled)
                                    ListTile(
                                      leading: const Icon(
                                        Icons.restore,
                                        color: Colors.green,
                                      ),
                                      title: const Text(
                                        'Cancel Account Deletion',
                                        style: TextStyle(
                                          color: Colors.green,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      subtitle: Text(
                                        _deletionScheduledFor != null
                                            ? 'Scheduled for ${_formatDate(_deletionScheduledFor!)}'
                                            : 'Restore your account',
                                      ),
                                      onTap:
                                          _isBusy
                                              ? null
                                              : _cancelAccountDeletion,
                                    )
                                  else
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
                                        'Schedule permanent deletion (30-day grace period)',
                                      ),
                                      onTap:
                                          _isBusy
                                              ? null
                                              : _requestAccountDeletion,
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