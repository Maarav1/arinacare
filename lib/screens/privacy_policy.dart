import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  static const String _lastUpdated = '2026-12-19';

  void _handleClose(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Privacy Policy'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0.5,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => _handleClose(context),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Privacy Policy',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: Colors.blue,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Last Updated: $_lastUpdated',
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                  const SizedBox(height: 28),
                  _buildSection(
                    title: '1. Introduction',
                    content:
                        'Welcome to ArinaCave. We are committed to protecting your personal information and your right to privacy. If you have any questions or concerns about this privacy policy or our practices regarding your personal information, please contact us.',
                  ),
                  _buildSection(
                    title: '2. Information We Collect',
                    content:
                        'We collect personal information that you voluntarily provide to us when you register on the app, update your profile, publish posts, or communicate with other users.\n\n'
                        '• Account & contact data (first name, last name, email address, optional phone number)\n'
                        '• Profile details (gender, interests, relationship status, occupation, education)\n'
                        '• Location details you enter (country, city)\n'
                        '• Profile pictures and media you upload\n'
                        '• Hobbies, preferences, posts, comments, and messages',
                  ),
                  _buildSection(
                    title: '3. How We Use Your Information',
                    content:
                        'We use the information collected via ArinaCave to:\n\n'
                        '• Create and manage your account and authentication\n'
                        '• Provide, operate, and maintain app features (posts, messaging, radio, news, and browser)\n'
                        '• Enable user-to-user connections and notifications\n'
                        '• Monitor crashes and improve app stability and security',
                  ),
                  _buildSection(
                    title: '4. Third-Party Services & Advertising',
                    content:
                        'ArinaCave uses trusted third-party services that may collect limited device or usage data in accordance with their own privacy policies:\n\n'
                        '• Google Firebase (Authentication, Cloud Firestore, Analytics, Crashlytics)\n'
                        '• Google AdMob / AdSense (to display advertisements)\n'
                        '• Cloudinary (to store uploaded images)\n\n'
                        'We do not sell your personal information to third parties.',
                  ),
                  _buildSection(
                    title: '5. How Do We Keep Your Information Safe?',
                    content:
                        'We use encrypted connections (HTTPS/TLS) and Firebase security controls designed to protect your personal information. However, no electronic transmission or storage method is 100% immune to risk.',
                  ),
                  _buildSection(
                    title: '6. Your Privacy Rights & Account Deletion',
                    content:
                        'You have the right to:\n\n'
                        '• Access and update your profile information at any time\n'
                        '• Control visibility of your email, phone number, and online status in Settings\n'
                        '• Permanently delete your account and profile directly in-app via Settings → Delete Account, or by contacting us by email',
                  ),
                  _buildSection(
                    title: '7. Data Retention',
                    content:
                        'We retain your personal information only for as long as your account remains active or as needed to provide the service, comply with legal obligations, or resolve disputes.',
                  ),
                  _buildSection(
                    title: '8. Updates to This Policy',
                    content:
                        'We may update this privacy policy from time to time. The updated version will be indicated by an updated "Last Updated" date and will take effect once published in the app.',
                  ),
                  _buildSection(
                    title: '9. Contact Us',
                    content:
                        'If you have questions, requests, or comments about this policy, please contact us at:\n\n'
                        'Email: privacy@arinacave.com',
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => _handleClose(context),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'I Understand',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSection({required String title, required String content}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.blue,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            content,
            style: const TextStyle(
              fontSize: 15.5,
              height: 1.5,
              color: Colors.black87,
            ),
          ),
        ],
      ),
    );
  }
}
