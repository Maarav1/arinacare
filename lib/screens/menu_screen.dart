import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class MenuScreen extends StatefulWidget {
  const MenuScreen({super.key});

  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends State<MenuScreen> {
  bool _isSigningOut = false;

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

  Future<void> _handleSignOut() async {
    if (_isSigningOut) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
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

    setState(() => _isSigningOut = true);

    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser != null) {
        // Best-effort offline status update; never block sign-out if this fails
        try {
          await FirebaseFirestore.instance
              .collection('users')
              .doc(currentUser.uid)
              .set({
                'isOnline': false,
                'lastSeen': FieldValue.serverTimestamp(),
              }, SetOptions(merge: true))
              .timeout(const Duration(seconds: 3));
        } catch (_) {}
      }

      await FirebaseAuth.instance.signOut();

      if (mounted) {
        context.go('/login');
      }
    } catch (_) {
      if (mounted) {
        _showSnack('Error signing out. Please try again.', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isSigningOut = false);
      }
    }
  }


  void _showHelpDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Help & Support'),
        content: const Text(
          'Need help with your account, posts, or privacy?\n\n'
          '• Pull down on feeds to refresh content.\n'
          '• Update your profile anytime from My Profile → Edit.\n'
          '• If your session gets out of sync, Sign Out and sign back in.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _showAboutDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('About ArinaCave'),
        content: const Text(
          'ArinaCave v1.0.0\n\n'
          'Connect with friends, share posts, listen to live radio, read news, and browse the web—all in one app.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final User? currentUser = FirebaseAuth.instance.currentUser;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Menu'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0,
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
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (currentUser != null)
                  FutureBuilder<DocumentSnapshot>(
                    future: FirebaseFirestore.instance
                        .collection('users')
                        .doc(currentUser.uid)
                        .get(),
                    builder: (context, snapshot) {
                      String userName =
                          currentUser.displayName?.trim().isNotEmpty == true
                              ? currentUser.displayName!.trim()
                              : (currentUser.email?.split('@')[0] ?? 'User');
                      String profileImageUrl = '';

                      if (snapshot.hasData && snapshot.data!.exists) {
                        final data =
                            (snapshot.data!.data() as Map<String, dynamic>?) ??
                            {};
                        userName =
                            (data['fullName'] as String?)?.trim().isNotEmpty ==
                                    true
                                ? (data['fullName'] as String).trim()
                                : (data['firstName'] as String?)
                                            ?.trim()
                                            .isNotEmpty ==
                                        true
                                    ? (data['firstName'] as String).trim()
                                    : userName;
                        profileImageUrl =
                            (data['profilePictureUrl'] as String?) ?? '';
                      }

                      final initial = userName.isNotEmpty
                          ? userName[0].toUpperCase()
                          : 'U';

                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            radius: 24,
                            backgroundImage: profileImageUrl.isNotEmpty
                                ? CachedNetworkImageProvider(profileImageUrl)
                                : null,
                            backgroundColor: Colors.blue.shade100,
                            child: profileImageUrl.isEmpty
                                ? Text(
                                    initial,
                                    style: const TextStyle(
                                      color: Colors.blue,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  )
                                : null,
                          ),
                          title: Text(
                            userName,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                            ),
                          ),
                          subtitle: Text(currentUser.email ?? ''),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.push('/profile'),
                        ),
                      );
                    },
                  ),

                const SizedBox(height: 20),

                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Text(
                    'Features',
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),

                _buildMenuItem(
                  icon: Icons.smart_toy,
                  iconColor: Colors.purple,
                  title: 'AI Assistant',
                  subtitle: 'Get help from AI assistant',
                  onTap: () => context.push('/ai'),
                ),
                _buildMenuItem(
                  icon: Icons.newspaper,
                  iconColor: Colors.blueGrey,
                  title: 'Web News',
                  subtitle: 'Browse news websites',
                  onTap: () => context.push('/news'),
                ),
                _buildMenuItem(
                  icon: Icons.public,
                  iconColor: Colors.blue,
                  title: 'ArinaCave Browser',
                  subtitle: 'Browse the web with ArinaCave browser',
                  onTap: () => context.push('/browser'),
                ),
                _buildMenuItem(
                  icon: Icons.article,
                  iconColor: Colors.blueAccent,
                  title: 'Smart News',
                  subtitle: 'Fast news from multiple sources',
                  onTap: () => context.push('/news-api'),
                ),
                _buildMenuItem(
                  icon: Icons.radio,
                  iconColor: Colors.red,
                  title: 'Radio',
                  subtitle: 'Listen to live radio stations',
                  onTap: () => context.push('/radio'),
                ),
                _buildMenuItem(
                  icon: Icons.settings,
                  iconColor: Colors.grey,
                  title: 'Settings',
                  subtitle: 'Account settings and preferences',
                  onTap: () => context.push('/settings')
                ),
                _buildMenuItem(
                  icon: Icons.help_outline,
                  iconColor: Colors.orange,
                  title: 'Help & Support',
                  subtitle: 'Get help and tips',
                  onTap: _showHelpDialog,
                ),
                _buildMenuItem(
                  icon: Icons.info_outline,
                  iconColor: Colors.teal,
                  title: 'About',
                  subtitle: 'About ArinaCave app',
                  onTap: _showAboutDialog,
                ),
                _buildMenuItem(
                  icon: Icons.privacy_tip_outlined,
                  iconColor: Colors.green,
                  title: 'Privacy Policy',
                  subtitle: 'View our privacy policy',
                  onTap: () => context.push('/privacy'),
                ),
                _buildMenuItem(
                  icon: Icons.description_outlined,
                  iconColor: Colors.indigo,
                  title: 'Terms of Service',
                  subtitle: 'Read terms and conditions',
                  onTap: () => context.push('/terms'),
                ),

                const SizedBox(height: 24),

                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: ElevatedButton.icon(
                    onPressed: _isSigningOut ? null : _handleSignOut,
                    icon: _isSigningOut
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.red,
                            ),
                          )
                        : const Icon(Icons.exit_to_app),
                    label: Text(_isSigningOut ? 'Signing Out...' : 'Sign Out'),
                    style: ElevatedButton.styleFrom(
                      foregroundColor: Colors.red,
                      backgroundColor: Colors.red.shade50,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 20),
                const Center(
                  child: Text(
                    'ArinaCave v1.0.0',
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMenuItem({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: iconColor),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right, color: Colors.grey),
        onTap: onTap,
      ),
    );
  }
}