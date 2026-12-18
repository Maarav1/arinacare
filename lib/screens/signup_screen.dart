import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shimmer/shimmer.dart';

import '../constants/app_constants.dart';
import '../services/validation_service.dart';
import '../widgets/signup_form_fields.dart';

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _formKey = GlobalKey<FormState>();
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final ImagePicker _picker = ImagePicker();

  // State variables
  File? _profileImage;
  Uint8List? _imageBytes;
  String? _imageName;
  bool _isLoading = false;
  bool _isSubmitting = false;
  bool _emailVerified = false;
  bool _agreedToTerms = false;
  bool _obscurePassword = true;

  // Form fields
  String _firstName = '';
  String _lastName = '';
  String _gender = AppConstants.genderOptions.first;
  String _interestedIn = AppConstants.interestedInOptions.first;
  String _relationshipStatus = AppConstants.relationshipOptions.first;
  String _occupation = AppConstants.occupationOptions.first;
  String _educationLevel = AppConstants.educationOptions.first;
  String _countryOfOrigin = '';
  String _countryOfResidence = '';
  String _city = '';
  String _email = '';
  String _password = '';
  String _phoneNumber = '';
  final List<String> _hobbies = [];
  DateTime? _dateOfBirth;

  // Focus nodes
  final FocusNode _firstNameFocus = FocusNode();
  final FocusNode _lastNameFocus = FocusNode();
  final FocusNode _countryOriginFocus = FocusNode();
  final FocusNode _countryResidenceFocus = FocusNode();
  final FocusNode _cityFocus = FocusNode();
  final FocusNode _emailFocus = FocusNode();
  final FocusNode _phoneFocus = FocusNode();
  final FocusNode _passwordFocus = FocusNode();

  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _firstNameFocus.dispose();
    _lastNameFocus.dispose();
    _countryOriginFocus.dispose();
    _countryResidenceFocus.dispose();
    _cityFocus.dispose();
    _emailFocus.dispose();
    _phoneFocus.dispose();
    _passwordFocus.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _showForgotPasswordDialog() async {
    final emailController = TextEditingController();
    final dialogFormKey = GlobalKey<FormState>();

    final shouldSend = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Reset Password'),
          content: Form(
            key: dialogFormKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Enter your email address to receive a password reset link:',
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: emailController,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.email),
                  ),
                  keyboardType: TextInputType.emailAddress,
                  autofocus: true,
                  validator: ValidationService.validateEmail,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (dialogFormKey.currentState?.validate() ?? false) {
                  FocusScope.of(dialogContext).unfocus();
                  Navigator.pop(dialogContext, true);
                }
              },
              child: const Text('Send Reset Link'),
            ),
          ],
        );
      },
    );

    final emailToReset = emailController.text.trim();
    emailController.dispose();

    if (shouldSend == true && mounted && emailToReset.isNotEmpty) {
      await _sendPasswordResetEmail(emailToReset);
    }
  }

  Future<void> _sendPasswordResetEmail(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email);
      if (mounted) {
        _showSuccessSnackBar('Password reset email sent! Check your inbox.');
      }
    } catch (e) {
      if (mounted) {
        _showErrorSnackBar('Failed to send reset email: ${e.toString()}');
      }
    }
  }

  // Works identically on Android, iOS, and Web without WebImageHelper
  Future<void> _pickImage() async {
    try {
      FocusScope.of(context).unfocus();

      final pickedFile = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: AppConstants.maxImageSize,
        maxHeight: AppConstants.maxImageSize,
        imageQuality: AppConstants.imageQuality,
      );

      if (pickedFile == null) return;

      final bytes = await pickedFile.readAsBytes();
      if (bytes.lengthInBytes > 5 * 1024 * 1024) {
        if (mounted) {
          _showErrorSnackBar('Image must be less than 5MB');
        }
        return;
      }

      if (!mounted) return;
      final fileName =
          pickedFile.name.isNotEmpty ? pickedFile.name : 'profile.jpg';

      setState(() {
        _imageBytes = bytes;
        _imageName = fileName;
        // On web, keep a File reference for ValidationService compatibility;
        // actual preview and upload always use _imageBytes on all platforms.
        _profileImage = kIsWeb ? File(fileName) : File(pickedFile.path);
      });
      _showSuccessSnackBar('Photo selected successfully!');
    } catch (e) {
      if (mounted) {
        _showErrorSnackBar('Failed to pick image: ${e.toString()}');
      }
    }
  }

  Future<String?> _uploadProfileImage(String userId) async {
    if (_imageBytes == null) return null;

    try {
      final HttpsCallable callable = FirebaseFunctions.instance.httpsCallable(
        'generateCloudinarySignature',
      );

      final results = await callable();
      final signature = results.data['signature'].toString();
      final timestamp = results.data['timestamp'].toString();
      final apiKey = results.data['api_key'].toString();
      final cloudName = results.data['cloud_name'].toString();
      final folder = results.data['folder'].toString();

      final uploadUrl =
          'https://api.cloudinary.com/v1_1/$cloudName/image/upload';

      final request =
          http.MultipartRequest('POST', Uri.parse(uploadUrl))
            ..fields['api_key'] = apiKey
            ..fields['timestamp'] = timestamp
            ..fields['signature'] = signature
            ..fields['folder'] = folder
            ..files.add(
              http.MultipartFile.fromBytes(
                'file',
                _imageBytes!,
                filename: _imageName ?? 'profile.jpg',
              ),
            );

      final response = await request.send();
      final responseData = await response.stream.bytesToString();
      final jsonResponse = json.decode(responseData);

      if (response.statusCode == 200 && jsonResponse['secure_url'] != null) {
        return jsonResponse['secure_url'] as String;
      }
      throw Exception('Upload failed: ${response.reasonPhrase}');
    } catch (e) {
      debugPrint('Error uploading to Cloudinary: $e');
      throw Exception('Image upload failed. Please try again.');
    }
  }

  Future<void> _saveUserData(String userId, String? profileImageUrl) async {
    final firstName = _firstName.trim();
    final lastName = _lastName.trim();
    final fullName = '$firstName $lastName'.trim();
    final email = _email.trim();
    final userNameHandle =
        email
            .split('@')
            .first
            .replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '')
            .toLowerCase();

    final userData = <String, dynamic>{
      'firstName': firstName,
      'lastName': lastName,
      'fullName': fullName,
      'userName': userNameHandle,
      'email': email,
      'userEmail': email,
      'gender': _gender,
      'interestedIn': _interestedIn,
      'relationshipStatus': _relationshipStatus,
      'occupation': _occupation,
      'educationLevel': _educationLevel,
      'countryOfOrigin': _countryOfOrigin.trim(),
      'countryOfResidence': _countryOfResidence.trim(),
      'city': _city.trim(),
      'phoneNumber': _phoneNumber.trim(),
      'hobbies': List<String>.from(_hobbies),
      'profilePictureUrl': profileImageUrl ?? '',
      'isOnline': true,
      'lastSeen': FieldValue.serverTimestamp(),
      'unreadNotificationCount': 0,
      'emailVerified': false,
      'emailVisibility': false,
      'phoneVisibility': false,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (_dateOfBirth != null) {
      userData['dateOfBirth'] = Timestamp.fromDate(_dateOfBirth!);
    }

    await _firestore
        .collection('users')
        .doc(userId)
        .set(userData, SetOptions(merge: true));
  }

  Future<void> _signUp() async {
    FocusScope.of(context).unfocus();

    // Trigger inline form field error highlights
    _formKey.currentState?.validate();

    final validationResults = ValidationService.validateSignupForm(
      firstName: _firstName.trim(),
      lastName: _lastName.trim(),
      email: _email.trim(),
      password: _password,
      countryOfOrigin: _countryOfOrigin.trim(),
      countryOfResidence: _countryOfResidence.trim(),
      city: _city.trim(),
      dateOfBirth: _dateOfBirth,
      hobbies: _hobbies,
      profileImage: _profileImage,
      agreedToTerms: _agreedToTerms,
      phoneNumber: _phoneNumber.trim(),
    );

    if (!ValidationService.isFormValid(validationResults)) {
      final firstError = ValidationService.getFirstValidationError(
        validationResults,
      );
      _showErrorSnackBar(firstError ?? 'Please complete all required fields');
      return;
    }

    if (!_agreedToTerms) {
      _showErrorSnackBar('You must agree to the terms and conditions');
      return;
    }

    setState(() => _isSubmitting = true);
    User? createdUser;

    try {
      final userCredential = await _auth.createUserWithEmailAndPassword(
        email: _email.trim(),
        password: _password,
      );
      createdUser = userCredential.user;
      if (createdUser == null) {
        throw Exception('Failed to create user account.');
      }

      // Set Firebase Auth displayName
      final fullName = '${_firstName.trim()} ${_lastName.trim()}'.trim();
      await createdUser.updateDisplayName(fullName);

      // Upload profile image & save Firestore profile
      final profileImageUrl = await _uploadProfileImage(createdUser.uid);
      await _saveUserData(createdUser.uid, profileImageUrl);

      // Send verification email (do not fail signup if throttled)
      try {
        await createdUser.sendEmailVerification();
      } catch (e) {
        debugPrint('Verification email send warning: $e');
      }

      if (!mounted) return;
      setState(() {
        _emailVerified = false;
        _isSubmitting = false;
      });
      _showSuccessSnackBar(
        'Account created! Verification email sent. Please check your inbox.',
      );
      _showVerificationScreen();
    } on FirebaseAuthException catch (e) {
      String errorMessage;
      switch (e.code) {
        case 'email-already-in-use':
          errorMessage =
              'This email is already registered. Please sign in instead.';
          break;
        case 'weak-password':
          errorMessage =
              'Password is too weak. Please choose a stronger password.';
          break;
        case 'invalid-email':
          errorMessage = 'Invalid email address. Please check and try again.';
          break;
        case 'operation-not-allowed':
          errorMessage =
              'Email/password accounts are not enabled. Please contact support.';
          break;
        case 'network-request-failed':
          errorMessage =
              'Network error. Please check your connection and try again.';
          break;
        default:
          errorMessage = 'Signup failed: ${e.message}';
      }
      if (mounted) {
        _showErrorSnackBar(errorMessage);
        setState(() => _isSubmitting = false);
      }
    } catch (e) {
      // Rollback partial Auth user if image upload or Firestore write failed
      if (createdUser != null) {
        try {
          await createdUser.delete();
        } catch (_) {}
      }
      if (mounted) {
        _showErrorSnackBar('Signup failed: ${e.toString()}');
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _checkEmailVerification({BuildContext? dialogContext}) async {
    setState(() => _isLoading = true);
    try {
      await _auth.currentUser?.reload();
      final currentUser = _auth.currentUser;

      if (currentUser != null && currentUser.emailVerified) {
        try {
          await _firestore.collection('users').doc(currentUser.uid).set({
            'emailVerified': true,
          }, SetOptions(merge: true));
        } catch (_) {}

        if (dialogContext != null && dialogContext.mounted) {
          Navigator.pop(dialogContext);
        }
        if (mounted) {
          setState(() => _emailVerified = true);
          _showSuccessSnackBar('Email verified successfully!');
          context.go('/home');
        }
      } else {
        if (mounted) {
          _showErrorSnackBar(
            'Email not verified yet. Please check your inbox.',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        _showErrorSnackBar('Error checking verification: ${e.toString()}');
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _showVerificationScreen() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder:
          (dialogCtx) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.mark_email_read, color: Colors.blue),
                SizedBox(width: 8),
                Expanded(child: Text('Verify Your Email')),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  "We've sent a verification email to:",
                  style: TextStyle(fontSize: 15),
                ),
                const SizedBox(height: 8),
                Text(
                  _email.trim(),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: Colors.blue,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Please check your inbox and click the verification link to activate your account.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey),
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.info_outline, color: Colors.blue, size: 20),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          "Check your spam folder if you don't see the email.",
                          style: TextStyle(fontSize: 12, color: Colors.blue),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogCtx);
                  context.go('/login');
                },
                child: const Text('Go to Login'),
              ),
              TextButton(
                onPressed: _resendVerificationEmail,
                child: const Text('Resend Email'),
              ),
              FilledButton(
                onPressed:
                    () => _checkEmailVerification(dialogContext: dialogCtx),
                child: const Text("I've Verified"),
              ),
            ],
          ),
    );
  }

  Future<void> _resendVerificationEmail() async {
    try {
      final user = _auth.currentUser;
      if (user != null) {
        await user.sendEmailVerification();
        if (mounted) {
          _showSuccessSnackBar('Verification email resent!');
        }
      }
    } catch (e) {
      if (mounted) {
        _showErrorSnackBar('Failed to resend verification: ${e.toString()}');
      }
    }
  }

  Future<void> _selectDate() async {
    FocusScope.of(context).unfocus();
    await Future.delayed(AppConstants.keyboardDismissDelay);
    if (!mounted) return;

    final now = DateTime.now();
    final eighteenYearsAgo = DateTime(now.year - 18, now.month, now.day);

    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _dateOfBirth ?? eighteenYearsAgo,
      firstDate: DateTime(1900),
      lastDate: eighteenYearsAgo,
      builder: (BuildContext context, Widget? child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(viewInsets: EdgeInsets.zero),
          child: Theme(
            data: ThemeData.light().copyWith(
              colorScheme: const ColorScheme.light(
                primary: Colors.blue,
                onPrimary: Colors.white,
                surface: Colors.white,
                onSurface: Colors.black,
              ),
              dialogTheme: DialogThemeData(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                backgroundColor: Colors.white,
                elevation: 4,
              ),
            ),
            child: child!,
          ),
        );
      },
    );

    if (picked != null && picked != _dateOfBirth && mounted) {
      setState(() => _dateOfBirth = picked);
    }
  }

  void _showSuccessSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.green.shade700,
        duration: AppConstants.snackBarDuration,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showErrorSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red.shade700,
        duration: AppConstants.snackBarDuration,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  bool get _isFormReady {
    return _imageBytes != null &&
        _dateOfBirth != null &&
        _hobbies.isNotEmpty &&
        _agreedToTerms &&
        _firstName.trim().isNotEmpty &&
        _lastName.trim().isNotEmpty &&
        _countryOfOrigin.trim().isNotEmpty &&
        _countryOfResidence.trim().isNotEmpty &&
        _city.trim().isNotEmpty &&
        _email.trim().isNotEmpty &&
        _password.length >= AppConstants.minPasswordLength;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(AppConstants.signupTitle),
        centerTitle: true,
        elevation: 0,
        backgroundColor: Colors.transparent,
        actions: [
          TextButton(
            onPressed: _showForgotPasswordDialog,
            child: const Text(AppConstants.forgotPassword),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child:
                _isLoading
                    ? _buildShimmerLoader()
                    : _emailVerified
                    ? _buildVerifiedView()
                    : _buildSignupForm(),
          ),
        ),
      ),
    );
  }

  Widget _buildShimmerLoader() {
    return Padding(
      padding: const EdgeInsets.all(AppConstants.defaultPadding),
      child: Shimmer.fromColors(
        baseColor: Colors.grey[300]!,
        highlightColor: Colors.grey[100]!,
        child: ListView(
          children: [
            const SizedBox(height: AppConstants.defaultPadding),
            const CircleAvatar(
              radius: AppConstants.avatarRadius,
              backgroundColor: Colors.white,
            ),
            const SizedBox(height: AppConstants.largePadding),
            ...List.generate(8, (index) => _buildShimmerField()),
          ],
        ),
      ),
    );
  }

  Widget _buildShimmerField() {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppConstants.defaultPadding),
      child: Container(
        height: 60,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );
  }

  Widget _buildVerifiedView() {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.check_circle, size: 80, color: Colors.green),
          const SizedBox(height: AppConstants.largePadding),
          const Text(
            'Email Verified!',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppConstants.defaultPadding),
          const Text(
            'Your email has been successfully verified. You can now access all features.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, color: Colors.grey),
          ),
          const SizedBox(height: 32),
          FilledButton(
            onPressed: () => context.go('/home'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              minimumSize: const Size(200, 50),
            ),
            child: const Text('Continue to App'),
          ),
        ],
      ),
    );
  }

  Widget _buildSignupForm() {
    return IgnorePointer(
      ignoring: _isSubmitting,
      child: AnimatedOpacity(
        opacity: _isSubmitting ? 0.6 : 1.0,
        duration: AppConstants.buttonAnimationDuration,
        child: GestureDetector(
          onTap: () => FocusScope.of(context).unfocus(),
          child: Padding(
            padding: const EdgeInsets.all(AppConstants.defaultPadding),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      controller: _scrollController,
                      physics: const BouncingScrollPhysics(),
                      child: Column(
                        children: [
                          _buildProfilePictureSection(),
                          const SizedBox(height: AppConstants.largePadding),
                          _buildPersonalInfoSection(),
                          const SizedBox(height: 20),
                          _buildAboutMeSection(),
                          const SizedBox(height: 20),
                          _buildHobbiesSection(),
                          const SizedBox(height: 20),
                          _buildLocationSection(),
                          const SizedBox(height: 20),
                          _buildContactSection(),
                          const SizedBox(height: 20),
                          _buildTermsAgreement(),
                          const SizedBox(height: AppConstants.largePadding),
                        ],
                      ),
                    ),
                  ),
                  _buildSubmitButton(),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text('Already have an account? '),
                      TextButton(
                        onPressed: () => context.go('/login'),
                        child: const Text('Log In'),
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

  Widget _buildProfilePictureSection() {
    final ImageProvider? imageProvider =
        _imageBytes != null ? MemoryImage(_imageBytes!) : null;

    return Semantics(
      label: 'Profile picture upload section',
      button: true,
      child: Column(
        children: [
          GestureDetector(
            onTap: _isSubmitting ? null : _pickImage,
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: imageProvider == null ? Colors.red : Colors.green,
                  width: 2.5,
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CircleAvatar(
                    radius: 56,
                    backgroundColor: Colors.grey[200],
                    backgroundImage: imageProvider,
                    child:
                        imageProvider == null
                            ? const Icon(
                              Icons.person_add,
                              size: 40,
                              color: Colors.grey,
                            )
                            : null,
                  ),
                  if (imageProvider != null)
                    Positioned(
                      bottom: 4,
                      right: 4,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                          color: Colors.blue,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.edit,
                          size: 16,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  if (_isSubmitting)
                    Positioned.fill(
                      child: ClipOval(
                        child: Container(
                          color: Colors.black54,
                          child: const Center(
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppConstants.smallPadding),
          Text(
            imageProvider == null
                ? 'Upload Profile Photo*'
                : 'Photo uploaded ✓',
            style: TextStyle(
              color: imageProvider == null ? Colors.red : Colors.green,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPersonalInfoSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Personal Information',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: AppConstants.defaultPadding),
        Row(
          children: [
            Expanded(
              child: CustomTextField(
                label: 'First Name*',
                icon: Icons.person,
                keyboardType: TextInputType.name,
                textInputAction: TextInputAction.next,
                focusNode: _firstNameFocus,
                nextFocusNode: _lastNameFocus,
                validator:
                    (val) => ValidationService.validateName(val, 'First Name'),
                onChanged: (val) => setState(() => _firstName = val),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: CustomTextField(
                label: 'Last Name*',
                icon: Icons.person_outline,
                keyboardType: TextInputType.name,
                textInputAction: TextInputAction.next,
                focusNode: _lastNameFocus,
                nextFocusNode: _countryOriginFocus,
                validator:
                    (val) => ValidationService.validateName(val, 'Last Name'),
                onChanged: (val) => setState(() => _lastName = val),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppConstants.defaultPadding),
        DatePickerField(
          selectedDate: _dateOfBirth,
          onTap: _selectDate,
          errorText: ValidationService.validateDateOfBirth(_dateOfBirth),
        ),
      ],
    );
  }

  Widget _buildAboutMeSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'About Me',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: AppConstants.defaultPadding),
        CustomDropdownField<String>(
          label: 'Gender*',
          value: _gender,
          items: AppConstants.genderOptions,
          icon: Icons.transgender,
          validator:
              (val) => ValidationService.validateRequiredField(val, 'Gender'),
          onChanged: (val) {
            if (val != null) setState(() => _gender = val);
          },
          displayText: (val) => val,
        ),
        const SizedBox(height: AppConstants.defaultPadding),
        CustomDropdownField<String>(
          label: 'Relationship Status*',
          value: _relationshipStatus,
          items: AppConstants.relationshipOptions,
          icon: Icons.family_restroom,
          validator:
              (val) => ValidationService.validateRequiredField(
                val,
                'Relationship Status',
              ),
          onChanged: (val) {
            if (val != null) setState(() => _relationshipStatus = val);
          },
          displayText: (val) => val,
        ),
        const SizedBox(height: AppConstants.defaultPadding),
        CustomDropdownField<String>(
          label: 'Interested In*',
          value: _interestedIn,
          items: AppConstants.interestedInOptions,
          icon: Icons.favorite,
          validator:
              (val) =>
                  ValidationService.validateRequiredField(val, 'Interested In'),
          onChanged: (val) {
            if (val != null) setState(() => _interestedIn = val);
          },
          displayText: (val) => val,
        ),
        const SizedBox(height: AppConstants.defaultPadding),
        CustomDropdownField<String>(
          label: 'Occupation*',
          value: _occupation,
          items: AppConstants.occupationOptions,
          icon: Icons.work,
          validator:
              (val) =>
                  ValidationService.validateRequiredField(val, 'Occupation'),
          onChanged: (val) {
            if (val != null) setState(() => _occupation = val);
          },
          displayText: (val) => val,
        ),
        const SizedBox(height: AppConstants.defaultPadding),
        CustomDropdownField<String>(
          label: 'Education Level*',
          value: _educationLevel,
          items: AppConstants.educationOptions,
          icon: Icons.school,
          validator:
              (val) => ValidationService.validateRequiredField(
                val,
                'Education Level',
              ),
          onChanged: (val) {
            if (val != null) setState(() => _educationLevel = val);
          },
          displayText: (val) => val,
        ),
      ],
    );
  }

  Widget _buildHobbiesSection() {
    return HobbiesSelectionGrid(
      selectedHobbies: _hobbies,
      onHobbySelected:
          (hobby, selected) => setState(() {
            if (selected) {
              if (!_hobbies.contains(hobby)) _hobbies.add(hobby);
            } else {
              _hobbies.remove(hobby);
            }
          }),
      errorText: ValidationService.validateHobbies(_hobbies),
    );
  }

  Widget _buildLocationSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Location',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: AppConstants.defaultPadding),
        CustomTextField(
          label: 'Country of Origin*',
          icon: Icons.flag,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.next,
          focusNode: _countryOriginFocus,
          nextFocusNode: _countryResidenceFocus,
          validator: (val) => ValidationService.validateCountry(val),
          onChanged: (val) => setState(() => _countryOfOrigin = val),
        ),
        const SizedBox(height: AppConstants.defaultPadding),
        CustomTextField(
          label: 'Country of Residence*',
          icon: Icons.location_on,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.next,
          focusNode: _countryResidenceFocus,
          nextFocusNode: _cityFocus,
          validator: (val) => ValidationService.validateCountry(val),
          onChanged: (val) => setState(() => _countryOfResidence = val),
        ),
        const SizedBox(height: AppConstants.defaultPadding),
        CustomTextField(
          label: 'City/Town*',
          icon: Icons.location_city,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.next,
          focusNode: _cityFocus,
          nextFocusNode: _emailFocus,
          validator: (val) => ValidationService.validateCity(val),
          onChanged: (val) => setState(() => _city = val),
        ),
      ],
    );
  }

  Widget _buildContactSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Contact Information',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: AppConstants.defaultPadding),
        CustomTextField(
          label: 'Email*',
          icon: Icons.email,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          focusNode: _emailFocus,
          nextFocusNode: _phoneFocus,
          validator: ValidationService.validateEmail,
          onChanged: (val) => setState(() => _email = val),
        ),
        const SizedBox(height: AppConstants.defaultPadding),
        CustomTextField(
          label: 'Phone Number',
          icon: Icons.phone,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.next,
          focusNode: _phoneFocus,
          nextFocusNode: _passwordFocus,
          validator: ValidationService.validatePhoneNumber,
          onChanged: (val) => setState(() => _phoneNumber = val),
        ),
        const SizedBox(height: AppConstants.defaultPadding),
        TextFormField(
          focusNode: _passwordFocus,
          decoration: InputDecoration(
            labelText: 'Password*',
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.lock),
            suffixIcon: IconButton(
              icon: Icon(
                _obscurePassword ? Icons.visibility : Icons.visibility_off,
              ),
              onPressed:
                  () => setState(() => _obscurePassword = !_obscurePassword),
            ),
            helperText:
                'Minimum ${AppConstants.minPasswordLength} characters with uppercase, lowercase, number & special character',
            helperMaxLines: 2,
          ),
          obscureText: _obscurePassword,
          textInputAction: TextInputAction.done,
          validator: ValidationService.validatePassword,
          onChanged: (val) => setState(() => _password = val),
          onFieldSubmitted: (_) => FocusScope.of(context).unfocus(),
        ),
      ],
    );
  }

  Widget _buildTermsAgreement() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Checkbox(
          value: _agreedToTerms,
          onChanged:
              _isSubmitting
                  ? null
                  : (value) => setState(() => _agreedToTerms = value ?? false),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  children: [
                    const Text('I agree to the '),
                    GestureDetector(
                      onTap: () => context.push('/terms'),
                      child: const Text(
                        'Terms of Service',
                        style: TextStyle(
                          color: Colors.blue,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                    const Text(' and '),
                    GestureDetector(
                      onTap: () => context.push('/privacy'),
                      child: const Text(
                        'Privacy Policy',
                        style: TextStyle(
                          color: Colors.blue,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ],
                ),
                if (!_agreedToTerms)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      'You must agree to the terms',
                      style: TextStyle(color: Colors.red, fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSubmitButton() {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          backgroundColor:
              _isFormReady
                  ? Theme.of(context).primaryColor
                  : Colors.grey.shade600,
          foregroundColor: Colors.white,
        ),
        onPressed: _isSubmitting ? null : _signUp,
        child:
            _isSubmitting
                ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
                : const Text(
                  AppConstants.createAccount,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
      ),
    );
  }
}
