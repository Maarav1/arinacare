import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});

  static const String _lastUpdated = '2026-12-19';

  void _handleBack(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  void _onAgreePressed(BuildContext context) {
    if (context.canPop()) {
      context.pop(true);
    } else {
      context.go('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Terms of Service'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => _handleBack(context),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Last Updated: $_lastUpdated',
                    style: TextStyle(
                      fontStyle: FontStyle.italic,
                      color: Colors.grey.shade600,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Welcome to ArinaCave. By creating an account or using our services, you agree to these Terms of Service. Please read them carefully.',
                    style: TextStyle(fontSize: 16, height: 1.5),
                  ),
                  const SizedBox(height: 24),
                  _buildSectionTitle('1. Eligibility'),
                  _buildSectionContent(
                    'You must be at least 18 years old to use ArinaCave. By creating an account, you represent and warrant that you meet this age requirement.',
                  ),
                  const SizedBox(height: 20),
                  _buildSectionTitle('2. User Conduct'),
                  _buildSectionContent(
                    'You agree not to engage in any of the following prohibited activities:',
                  ),
                  _buildBulletPoint(
                    'Posting nudity, pornography, or sexually explicit content',
                  ),
                  _buildBulletPoint(
                    'Harassment, bullying, or threats of any kind',
                  ),
                  _buildBulletPoint(
                    'Hate speech or discrimination based on race, gender, religion, or nationality',
                  ),
                  _buildBulletPoint(
                    'Sharing private personal information without consent',
                  ),
                  _buildBulletPoint('Impersonating any person or entity'),
                  _buildBulletPoint('Any illegal activity or solicitation'),
                  const SizedBox(height: 20),
                  _buildSectionTitle('3. Account Use'),
                  _buildSectionContent(
                    'You are responsible for maintaining the confidentiality of your login credentials and for all activities that occur under your account.',
                  ),
                  _buildBulletPoint(
                    'You must use accurate identity details on your profile',
                  ),
                  _buildBulletPoint(
                    'You may not create multiple abusive accounts or share your account with others',
                  ),
                  _buildBulletPoint(
                    'You must keep your account information accurate and current',
                  ),
                  const SizedBox(height: 20),
                  _buildSectionTitle('4. Content'),
                  _buildSectionContent(
                    'We reserve the right to remove any content that violates these Terms or that we deem harmful or inappropriate.',
                  ),
                  _buildBulletPoint(
                    'You retain ownership of content you post, and grant ArinaCave a license to display and distribute it within the platform',
                  ),
                  _buildBulletPoint(
                    'Users are solely responsible for their own user-generated content',
                  ),
                  const SizedBox(height: 20),
                  _buildSectionTitle('5. Privacy'),
                  _buildSectionContent(
                    'Your personal data is handled in accordance with our Privacy Policy. By using ArinaCave, you consent to the collection and use of your information as described in our Privacy Policy.',
                  ),
                  const SizedBox(height: 20),
                  _buildSectionTitle('6. Termination'),
                  _buildSectionContent(
                    'We reserve the right to suspend or terminate your account at any time if we determine you have violated these Terms of Service or engaged in harmful conduct.',
                  ),
                  const SizedBox(height: 20),
                  _buildSectionTitle('7. Changes to Terms'),
                  _buildSectionContent(
                    'We may update these Terms from time to time. Continued use of the app after updates constitutes acceptance of the revised Terms.',
                  ),
                  const SizedBox(height: 20),
                  _buildSectionTitle('8. Disclaimer'),
                  _buildSectionContent(
                    'This service is provided "as is" without warranties of any kind. We do not guarantee uninterrupted availability at any particular time or location.',
                  ),
                  const SizedBox(height: 30),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: FilledButton(
                      onPressed: () => _onAgreePressed(context),
                      child: const Text(
                        'I Agree to the Terms of Service',
                        style: TextStyle(fontSize: 16),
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

  Widget _buildSectionTitle(String text) {
    return Text(
      text,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
    );
  }

  Widget _buildSectionContent(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Text(text, style: const TextStyle(fontSize: 15.5, height: 1.5)),
    );
  }

  Widget _buildBulletPoint(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 16.0, top: 4.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('• ', style: TextStyle(fontSize: 16)),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 15.5, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}