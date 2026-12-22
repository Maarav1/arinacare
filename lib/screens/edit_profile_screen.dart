import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shimmer/shimmer.dart';

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseFunctions _functions = FirebaseFunctions.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;
  final ImagePicker _picker = ImagePicker();

  // Media state (Web and Mobile compatible)
  File? _newProfileImage;
  Uint8List? _newProfileImageBytes;
  String? _newProfileImageName;
  String? _currentProfileImageUrl;

  bool _isLoading = false;
  bool _isSaving = false;

  // Form state
  String _firstName = '';
  String _lastName = '';
  String _gender = _genderOptions.first;
  String _interestedIn = _interestedInOptions.last;
  String _relationshipStatus = _relationshipOptions.first;
  String _occupation = _occupationOptions.first;
  String _educationLevel = _educationOptions[1];
  String _countryOfOrigin = '';
  String _countryOfResidence = '';
  String _city = '';
  String _phoneNumber = '';
  List<String> _hobbies = [];
  DateTime? _dateOfBirth;

  // Standardized configuration options
  static const List<String> _genderOptions = ['Male', 'Female', 'Other'];

  static const List<String> _interestedInOptions = [
    'Marriage',
    'Dating',
    'Relationship',
    'Friendship',
  ];

  static const List<String> _relationshipOptions = [
    'Single',
    'Married',
    'Divorced',
    'Widowed',
    'Single Parent',
    'Other',
  ];

  static const List<String> _occupationOptions = [
    'Employed',
    'Business',
    'Student',
    'Unemployed',
    'Retired',
  ];

  static const List<String> _educationOptions = [
    'Primary',
    'Secondary',
    'Diploma',
    'Degree',
    'Masters',
    'PhD',
  ];

  static const List<String> _hobbyOptions = [
    'Reading',
    'Sports',
    'Music',
    'Travel',
    'Cooking',
    'Gardening',
    'Photography',
    'Art',
    'Dancing',
    'Gaming',
  ];

  @override
  void initState() {
    super.initState();
    _loadCurrentProfile();
  }

  void _showSnackBar(String message, {bool isError = false}) {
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

  String _sanitizeDropdownValue(
    String? rawValue,
    List<String> validOptions,
    String fallback,
  ) {
    if (rawValue == null || rawValue.trim().isEmpty) return fallback;
    final trimmed = rawValue.trim();
    for (final option in validOptions) {
      if (option.toLowerCase() == trimmed.toLowerCase()) {
        return option;
      }
    }
    return fallback;
  }

  Future<void> _loadCurrentProfile() async {
    setState(() => _isLoading = true);
    try {
      final user = _auth.currentUser;
      if (user == null) {
        if (mounted) {
          _showSnackBar('Please sign in to edit your profile', isError: true);
          context.go('/login');
        }
        return;
      }

      final doc = await _firestore.collection('users').doc(user.uid).get();
      final data = doc.data() ?? {};

      final loadedFirstName =
          (data['firstName'] as String?)?.trim() ??
          (user.displayName?.split(' ').first ?? '');
      final loadedLastName =
          (data['lastName'] as String?)?.trim() ??
          (user.displayName != null && user.displayName!.contains(' ')
              ? user.displayName!.split(' ').sublist(1).join(' ')
              : '');

      DateTime? parsedDob;
      if (data['dateOfBirth'] != null) {
        final rawDob = data['dateOfBirth'];
        if (rawDob is Timestamp) {
          parsedDob = rawDob.toDate();
        } else if (rawDob is String) {
          parsedDob = DateTime.tryParse(rawDob);
        }
      }

      List<String> parsedHobbies = [];
      if (data['hobbies'] is List) {
        parsedHobbies =
            (data['hobbies'] as List)
                .map((e) => e?.toString() ?? '')
                .where((e) => e.isNotEmpty)
                .toList();
      }

      if (mounted) {
        setState(() {
          _firstName = loadedFirstName;
          _lastName = loadedLastName;
          _gender = _sanitizeDropdownValue(
            data['gender']?.toString(),
            _genderOptions,
            _genderOptions.first,
          );
          _interestedIn = _sanitizeDropdownValue(
            data['interestedIn']?.toString(),
            _interestedInOptions,
            _interestedInOptions.last,
          );
          _relationshipStatus = _sanitizeDropdownValue(
            data['relationshipStatus']?.toString(),
            _relationshipOptions,
            _relationshipOptions.first,
          );
          _occupation = _sanitizeDropdownValue(
            data['occupation']?.toString(),
            _occupationOptions,
            _occupationOptions.first,
          );
          _educationLevel = _sanitizeDropdownValue(
            data['educationLevel']?.toString(),
            _educationOptions,
            _educationOptions[1],
          );
          _countryOfOrigin = (data['countryOfOrigin'] as String?)?.trim() ?? '';
          _countryOfResidence =
              (data['countryOfResidence'] as String?)?.trim() ?? '';
          _city = (data['city'] as String?)?.trim() ?? '';
          _phoneNumber = (data['phoneNumber'] as String?)?.trim() ?? '';
          _hobbies = parsedHobbies;
          _currentProfileImageUrl =
              (data['profilePictureUrl'] as String?)?.trim();
          _dateOfBirth = parsedDob;
        });
      }
    } catch (e) {
      if (mounted) {
        _showSnackBar('Failed to load profile details', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _pickImage() async {
    try {
      final pickedFile = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 85,
      );

      if (pickedFile == null) return;

      final bytes = await pickedFile.readAsBytes();
      if (bytes.lengthInBytes > 5 * 1024 * 1024) {
        _showSnackBar('Image must be under 5MB', isError: true);
        return;
      }

      final fileName =
          pickedFile.name.isNotEmpty ? pickedFile.name : 'profile.jpg';

      if (mounted) {
        setState(() {
          _newProfileImageBytes = bytes;
          _newProfileImageName = fileName;
          _newProfileImage = kIsWeb ? null : File(pickedFile.path);
        });
      }
    } catch (_) {
      if (mounted) {
        _showSnackBar(
          'Could not select image. Please try again.',
          isError: true,
        );
      }
    }
  }

  Future<Map<String, dynamic>> _fetchCloudinarySignature() async {
    try {
      final callable = _functions.httpsCallable('generateCloudinarySignature');
      final result = await callable().timeout(const Duration(seconds: 15));
      final data = Map<String, dynamic>.from(result.data as Map);
      return data;
    } catch (_) {
      const functionsUrl =
          'https://us-central1-lifematters-c466d.cloudfunctions.net/generateCloudinarySignature';
      final response = await http
          .post(
            Uri.parse(functionsUrl),
            headers: {'Content-Type': 'application/json'},
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw Exception(
          'Cloud signature endpoint returned ${response.statusCode}',
        );
      }
      final decoded = json.decode(response.body) as Map<String, dynamic>;
      if (decoded['success'] == false) {
        throw Exception(decoded['error'] ?? 'Signature failed');
      }
      return decoded;
    }
  }

  Future<String?> _uploadImageToCloudinary(
    String userId,
    Uint8List bytes,
    String fileName,
  ) async {
    final sigData = await _fetchCloudinarySignature();

    final signature = sigData['signature']?.toString() ?? '';
    final timestamp = sigData['timestamp']?.toString() ?? '';
    final apiKey = sigData['api_key']?.toString() ?? '';
    final cloudName = sigData['cloud_name']?.toString() ?? '';
    final folder = sigData['folder']?.toString() ?? '';

    if (signature.isEmpty ||
        timestamp.isEmpty ||
        apiKey.isEmpty ||
        cloudName.isEmpty) {
      throw Exception('Server signature parameters missing');
    }

    final uploadUrl = 'https://api.cloudinary.com/v1_1/$cloudName/image/upload';
    final request =
        http.MultipartRequest('POST', Uri.parse(uploadUrl))
          ..fields['api_key'] = apiKey
          ..fields['timestamp'] = timestamp
          ..fields['signature'] = signature
          ..files.add(
            http.MultipartFile.fromBytes(
              'file',
              bytes,
              filename:
                  'profile_${userId}_${DateTime.now().millisecondsSinceEpoch}_$fileName',
            ),
          );

    if (folder.isNotEmpty && folder != 'null') {
      request.fields['folder'] = folder;
    }

    final response = await request.send().timeout(const Duration(seconds: 35));
    final responseBody = await response.stream.bytesToString();
    final jsonResult = json.decode(responseBody) as Map<String, dynamic>;

    if (response.statusCode == 200 && jsonResult['secure_url'] != null) {
      return jsonResult['secure_url'] as String;
    }

    final message =
        jsonResult['error']?['message']?.toString() ??
        'Cloudinary upload failed with status ${response.statusCode}';
    throw Exception(message);
  }

  Future<String?> _uploadImageFallbackStorage(
    String userId,
    Uint8List bytes,
  ) async {
    final storageRef = _storage.ref().child('profile_pictures/$userId.jpg');
    final metadata = SettableMetadata(
      contentType: 'image/jpeg',
      customMetadata: {'uploadedBy': userId},
    );
    await storageRef.putData(bytes, metadata);
    final downloadUrl = await storageRef.getDownloadURL();
    return '$downloadUrl?v=${DateTime.now().millisecondsSinceEpoch}';
  }

  Future<String?> _uploadProfileImage(String userId) async {
    // Read and verify the bytes reference
    final bytes = _newProfileImageBytes;
    if (bytes == null) {
      return _currentProfileImageUrl;
    }

    // Verify local File if available on mobile platforms to ensure valid access
    if (!kIsWeb && _newProfileImage != null) {
      try {
        if (!await _newProfileImage!.exists()) {
          // Fall back gracefully to bytes in memory
        }
      } catch (_) {}
    }

    final fileName = _newProfileImageName ?? 'profile.jpg';

    // 1. Primary storage: Cloudinary via secure signature
    try {
      final secureUrl = await _uploadImageToCloudinary(userId, bytes, fileName);
      if (secureUrl != null && secureUrl.isNotEmpty) {
        if (_currentProfileImageUrl != null &&
            _currentProfileImageUrl!.isNotEmpty) {
          try {
            await CachedNetworkImage.evictFromCache(_currentProfileImageUrl!);
          } catch (_) {}
        }
        return secureUrl;
      }
    } catch (_) {
      // 2. Secondary fallback storage: Firebase Storage
      try {
        final storageUrl = await _uploadImageFallbackStorage(userId, bytes);
        if (storageUrl != null && storageUrl.isNotEmpty) {
          return storageUrl;
        }
      } catch (storageError) {
        throw Exception('All image storage attempts failed: $storageError');
      }
    }

    return _currentProfileImageUrl;
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) {
      _showSnackBar(
        'Please complete all required fields correctly',
        isError: true,
      );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);

    try {
      final user = _auth.currentUser;
      if (user == null) {
        throw Exception('Active session expired. Please sign in again.');
      }

      final userId = user.uid;

      // Upload profile image if altered
      String? updatedProfileImageUrl = _currentProfileImageUrl;
      if (_newProfileImageBytes != null) {
        updatedProfileImageUrl = await _uploadProfileImage(userId);
      }

      final cleanFirst = _firstName.trim();
      final cleanLast = _lastName.trim();
      final cleanFullName = '$cleanFirst $cleanLast'.trim();

      final updateData = <String, dynamic>{
        'firstName': cleanFirst,
        'lastName': cleanLast,
        'fullName': cleanFullName,
        'gender': _gender,
        'interestedIn': _interestedIn,
        'relationshipStatus': _relationshipStatus,
        'occupation': _occupation,
        'educationLevel': _educationLevel,
        'countryOfOrigin': _countryOfOrigin.trim(),
        'countryOfResidence': _countryOfResidence.trim(),
        'city': _city.trim(),
        'phoneNumber': _phoneNumber.trim(),
        'hobbies': _hobbies,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (_dateOfBirth != null) {
        updateData['dateOfBirth'] = Timestamp.fromDate(_dateOfBirth!);
      }

      if (updatedProfileImageUrl != null && updatedProfileImageUrl.isNotEmpty) {
        updateData['profilePictureUrl'] = updatedProfileImageUrl;
      }

      // Update Firestore document atomically
      await _firestore
          .collection('users')
          .doc(userId)
          .set(updateData, SetOptions(merge: true));

      // Synchronize Firebase Auth Display Name
      try {
        await user.updateDisplayName(cleanFullName);
      } catch (_) {}

      if (!mounted) return;
      _showSnackBar('Profile updated successfully!');

      // Return true so parent screens trigger a fresh data load
      context.pop(true);
    } catch (e) {
      if (mounted) {
        _showSnackBar('Failed to update profile: $e', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _selectDate(BuildContext context) async {
    FocusScope.of(context).unfocus();

    final now = DateTime.now();
    final eighteenYearsAgo = DateTime(now.year - 18, now.month, now.day);

    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate:
          _dateOfBirth != null && _dateOfBirth!.isBefore(eighteenYearsAgo)
              ? _dateOfBirth!
              : eighteenYearsAgo,
      firstDate: DateTime(1900),
      lastDate: eighteenYearsAgo,
      helpText: 'SELECT YOUR DATE OF BIRTH',
      builder: (context, child) {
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

  void _handleBack() {
    if (context.canPop()) {
      context.pop(false);
    } else {
      context.go('/profile');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit Profile'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: _handleBack,
        ),
        actions: [
          IconButton(
            icon:
                _isSaving
                    ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                    : const Icon(Icons.check),
            onPressed: _isSaving ? null : _saveProfile,
            tooltip: 'Save Profile',
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child:
                _isLoading
                    ? _buildShimmerLoader()
                    : SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 16,
                      ),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildProfilePictureSection(),
                            const SizedBox(height: 24),
                            _buildSectionTitle('Personal Information'),
                            const SizedBox(height: 12),
                            _buildPersonalInfoSection(),
                            const SizedBox(height: 24),
                            _buildSectionTitle('About Me'),
                            const SizedBox(height: 12),
                            _buildAboutMeSection(),
                            const SizedBox(height: 24),
                            _buildSectionTitle('Hobbies & Interests'),
                            const SizedBox(height: 12),
                            _buildHobbiesSection(),
                            const SizedBox(height: 24),
                            _buildSectionTitle('Location'),
                            const SizedBox(height: 12),
                            _buildLocationSection(),
                            const SizedBox(height: 24),
                            _buildSectionTitle('Contact Details'),
                            const SizedBox(height: 12),
                            _buildContactSection(),
                            const SizedBox(height: 32),
                            _buildSaveButton(),
                            const SizedBox(height: 20),
                          ],
                        ),
                      ),
                    ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.bold,
        color: Colors.black87,
      ),
    );
  }

  Widget _buildShimmerLoader() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Shimmer.fromColors(
        baseColor: Colors.grey.shade300,
        highlightColor: Colors.grey.shade100,
        child: Column(
          children: [
            const SizedBox(height: 16),
            const CircleAvatar(radius: 60, backgroundColor: Colors.white),
            const SizedBox(height: 24),
            ...List.generate(
              6,
              (index) => Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  height: 56,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProfilePictureSection() {
    ImageProvider? imageProvider;
    if (_newProfileImageBytes != null) {
      imageProvider = MemoryImage(_newProfileImageBytes!);
    } else if (!kIsWeb && _newProfileImage != null) {
      imageProvider = FileImage(_newProfileImage!);
    } else if (_currentProfileImageUrl != null &&
        _currentProfileImageUrl!.isNotEmpty) {
      imageProvider = CachedNetworkImageProvider(_currentProfileImageUrl!);
    }

    return Column(
      children: [
        GestureDetector(
          onTap: _isSaving ? null : _pickImage,
          child: Stack(
            alignment: Alignment.bottomRight,
            children: [
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.blue.shade300, width: 2),
                ),
                child: CircleAvatar(
                  radius: 60,
                  backgroundColor: Colors.grey.shade200,
                  backgroundImage: imageProvider,
                  child:
                      imageProvider == null
                          ? const Icon(
                            Icons.person,
                            size: 55,
                            color: Colors.grey,
                          )
                          : null,
                ),
              ),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(
                  color: Colors.blue,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.camera_alt,
                  size: 18,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: _isSaving ? null : _pickImage,
          icon: const Icon(Icons.edit, size: 16),
          label: const Text('Change Photo'),
        ),
      ],
    );
  }

  Widget _buildPersonalInfoSection() {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: TextFormField(
                initialValue: _firstName,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'First Name*',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.person_outline),
                ),
                validator: (val) {
                  final trimmed = val?.trim() ?? '';
                  if (trimmed.isEmpty) return 'First name is required';
                  if (trimmed.length < 2) return 'Min 2 characters';
                  return null;
                },
                onChanged: (val) => _firstName = val,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                initialValue: _lastName,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Last Name*',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.person_outline),
                ),
                validator: (val) {
                  final trimmed = val?.trim() ?? '';
                  if (trimmed.isEmpty) return 'Last name is required';
                  if (trimmed.length < 2) return 'Min 2 characters';
                  return null;
                },
                onChanged: (val) => _lastName = val,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        InkWell(
          onTap: () => _selectDate(context),
          borderRadius: BorderRadius.circular(4),
          child: InputDecorator(
            decoration: const InputDecoration(
              labelText: 'Date of Birth (18+)',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.calendar_today_outlined),
            ),
            child: Text(
              _dateOfBirth != null
                  ? '${_dateOfBirth!.year}-${_dateOfBirth!.month.toString().padLeft(2, '0')}-${_dateOfBirth!.day.toString().padLeft(2, '0')}'
                  : 'Select Date of Birth',
              style: TextStyle(
                color:
                    _dateOfBirth != null
                        ? Colors.black87
                        : Colors.grey.shade600,
                fontSize: 16,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAboutMeSection() {
    return Column(
      children: [
        _buildDropdownFormField(
          label: 'Gender',
          currentValue: _gender,
          items: _genderOptions,
          prefixIcon: Icons.transgender,
          isRequired: true,
          onChanged: (val) {
            if (val != null) setState(() => _gender = val);
          },
        ),
        const SizedBox(height: 16),
        _buildDropdownFormField(
          label: 'Relationship Status',
          currentValue: _relationshipStatus,
          items: _relationshipOptions,
          prefixIcon: Icons.family_restroom_outlined,
          onChanged: (val) {
            if (val != null) setState(() => _relationshipStatus = val);
          },
        ),
        const SizedBox(height: 16),
        _buildDropdownFormField(
          label: 'Interested In',
          currentValue: _interestedIn,
          items: _interestedInOptions,
          prefixIcon: Icons.favorite_border,
          onChanged: (val) {
            if (val != null) setState(() => _interestedIn = val);
          },
        ),
        const SizedBox(height: 16),
        _buildDropdownFormField(
          label: 'Occupation',
          currentValue: _occupation,
          items: _occupationOptions,
          prefixIcon: Icons.work_outline,
          onChanged: (val) {
            if (val != null) setState(() => _occupation = val);
          },
        ),
        const SizedBox(height: 16),
        _buildDropdownFormField(
          label: 'Education Level',
          currentValue: _educationLevel,
          items: _educationOptions,
          prefixIcon: Icons.school_outlined,
          onChanged: (val) {
            if (val != null) setState(() => _educationLevel = val);
          },
        ),
      ],
    );
  }

  Widget _buildHobbiesSection() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children:
          _hobbyOptions.map((hobby) {
            final isSelected = _hobbies.contains(hobby);
            return FilterChip(
              label: Text(hobby),
              selected: isSelected,
              checkmarkColor: Colors.white,
              selectedColor: Colors.blue.shade600,
              labelStyle: TextStyle(
                color: isSelected ? Colors.white : Colors.black87,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
              ),
              onSelected: (selected) {
                setState(() {
                  if (selected) {
                    if (!_hobbies.contains(hobby)) _hobbies.add(hobby);
                  } else {
                    _hobbies.remove(hobby);
                  }
                });
              },
            );
          }).toList(),
    );
  }

  Widget _buildLocationSection() {
    return Column(
      children: [
        TextFormField(
          initialValue: _countryOfOrigin,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Country of Origin',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.flag_outlined),
          ),
          onChanged: (val) => _countryOfOrigin = val,
        ),
        const SizedBox(height: 16),
        TextFormField(
          initialValue: _countryOfResidence,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Country of Residence',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.location_on_outlined),
          ),
          onChanged: (val) => _countryOfResidence = val,
        ),
        const SizedBox(height: 16),
        TextFormField(
          initialValue: _city,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'City / Town',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.location_city_outlined),
          ),
          onChanged: (val) => _city = val,
        ),
      ],
    );
  }

  Widget _buildContactSection() {
    return TextFormField(
      initialValue: _phoneNumber,
      keyboardType: TextInputType.phone,
      decoration: const InputDecoration(
        labelText: 'Phone Number',
        border: OutlineInputBorder(),
        prefixIcon: Icon(Icons.phone_outlined),
        hintText: '+1234567890',
      ),
      onChanged: (val) => _phoneNumber = val,
    );
  }

  Widget _buildSaveButton() {
    return SizedBox(
      height: 52,
      child: FilledButton(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          backgroundColor: Colors.blue.shade700,
        ),
        onPressed: _isSaving ? null : _saveProfile,
        child:
            _isSaving
                ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
                : const Text(
                  'SAVE PROFILE',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                  ),
                ),
      ),
    );
  }

  Widget _buildDropdownFormField({
    required String label,
    required String currentValue,
    required List<String> items,
    required ValueChanged<String?> onChanged,
    IconData? prefixIcon,
    bool isRequired = false,
  }) {
    final sanitizedValue =
        items.contains(currentValue)
            ? currentValue
            : (items.isNotEmpty ? items.first : null);

    return DropdownButtonFormField<String>(
      value: sanitizedValue,
      decoration: InputDecoration(
        labelText: isRequired ? '$label*' : label,
        border: const OutlineInputBorder(),
        prefixIcon: prefixIcon != null ? Icon(prefixIcon) : null,
      ),
      items:
          items.map((item) {
            return DropdownMenuItem<String>(value: item, child: Text(item));
          }).toList(),
      onChanged: onChanged,
      validator:
          isRequired
              ? (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Please select $label';
                }
                return null;
              }
              : null,
    );
  }
}
