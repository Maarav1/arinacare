import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

class PictureScreen extends StatefulWidget {
  const PictureScreen({super.key});

  @override
  State<PictureScreen> createState() => _PictureScreenState();
}

class _PictureScreenState extends State<PictureScreen> {
  static const int _maxImageBytes = 5 * 1024 * 1024; // 5 MB
  static const Duration _requestTimeout = Duration(seconds: 30);

  final ImagePicker _picker = ImagePicker();
  final FirebaseStorage _storage = FirebaseStorage.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseFunctions _functions = FirebaseFunctions.instance;

  bool _loadingCurrent = true;
  bool _picking = false;
  bool _uploading = false;

  String? _currentAvatarUrl;
  Uint8List? _selectedBytes;
  String? _selectedFileName;

  @override
  void initState() {
    super.initState();
    _loadCurrentPicture();
  }

  Future<void> _loadCurrentPicture() async {
    final user = _auth.currentUser;
    if (user == null) {
      if (mounted) setState(() => _loadingCurrent = false);
      return;
    }

    try {
      final doc = await _firestore.collection('users').doc(user.uid).get();
      final data = doc.data() ?? {};
      final url = (data['profilePictureUrl'] as String?)?.trim() ?? '';
      if (mounted) {
        setState(() {
          _currentAvatarUrl = url.isNotEmpty ? url : user.photoURL;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _currentAvatarUrl = user.photoURL;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loadingCurrent = false);
      }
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

  void _handleClose(bool updated) {
    if (context.canPop()) {
      context.pop(updated);
    } else {
      context.go('/profile');
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    if (_picking || _uploading) return;

    setState(() => _picking = true);
    try {
      final effectiveSource = kIsWeb ? ImageSource.gallery : source;
      final XFile? picked = await _picker.pickImage(
        source: effectiveSource,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 85,
      );

      if (picked == null) return;

      final bytes = await picked.readAsBytes();
      if (bytes.isEmpty) {
        _showSnack('Selected image is empty.', isError: true);
        return;
      }
      if (bytes.lengthInBytes > _maxImageBytes) {
        _showSnack('Image must be less than 5 MB.', isError: true);
        return;
      }

      final cleanName =
          picked.name.trim().isNotEmpty ? picked.name.trim() : 'profile.jpg';

      if (mounted) {
        setState(() {
          _selectedBytes = bytes;
          _selectedFileName = cleanName;
        });
      }
    } on PlatformException catch (e) {
      String message = 'Unable to access image. Please try again.';
      if (e.code == 'camera_access_denied') {
        message = 'Camera permission denied. Enable it in device settings.';
      } else if (e.code == 'photo_access_denied') {
        message = 'Photo library permission denied. Enable it in settings.';
      }
      _showSnack(message, isError: true);
    } catch (_) {
      _showSnack('Failed to select image. Please try again.', isError: true);
    } finally {
      if (mounted) {
        setState(() => _picking = false);
      }
    }
  }

  Future<Map<String, dynamic>> _fetchCloudinarySignature() async {
    try {
      final callable = _functions.httpsCallable('generateCloudinarySignature');
      final result = await callable().timeout(const Duration(seconds: 20));
      return Map<String, dynamic>.from(result.data as Map);
    } catch (_) {
      const functionsUrl =
          'https://us-central1-lifematters-c466d.cloudfunctions.net/generateCloudinarySignature';
      final response = await http.post(
        Uri.parse(functionsUrl),
        headers: {'Content-Type': 'application/json'},
      ).timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw Exception('Signature server error (${response.statusCode})');
      }
      final decoded = json.decode(response.body) as Map<String, dynamic>;
      if (decoded['success'] == false) {
        throw Exception(decoded['error'] ?? 'Failed to authorize upload');
      }
      return decoded;
    }
  }

  Future<String> _uploadToCloudinary(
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
      throw Exception('Incomplete Cloudinary upload configuration');
    }

    final uploadUrl = 'https://api.cloudinary.com/v1_1/$cloudName/image/upload';
    final request = http.MultipartRequest('POST', Uri.parse(uploadUrl))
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

    final response = await request.send().timeout(_requestTimeout);
    final body = await response.stream.bytesToString();
    final decoded = json.decode(body) as Map<String, dynamic>;

    if (response.statusCode == 200 && decoded['secure_url'] != null) {
      return decoded['secure_url'].toString();
    }

    final errorMessage = decoded['error']?['message']?.toString() ??
        'Upload failed (${response.statusCode})';
    throw Exception(errorMessage);
  }

  Future<String> _uploadToFirebaseStorageFallback(
    String userId,
    Uint8List bytes,
  ) async {
    final ref = _storage.ref('profile_pictures/$userId.jpg');
    final metadata = SettableMetadata(
      contentType: 'image/jpeg',
      customMetadata: {'uploadedBy': userId},
    );
    await ref.putData(bytes, metadata).timeout(_requestTimeout);
    final url = await ref.getDownloadURL();
    return '$url?v=${DateTime.now().millisecondsSinceEpoch}';
  }

  Future<void> uploadProfilePicture() async {
    if (_uploading) return;

    final user = _auth.currentUser;
    if (user == null) {
      _showSnack('Please sign in to update your profile picture.',
          isError: true);
      return;
    }

    if (_selectedBytes == null) {
      await _pickImage(ImageSource.gallery);
      if (_selectedBytes == null || !mounted) return;
    }

    setState(() => _uploading = true);

    try {
      final bytes = _selectedBytes!;
      final fileName = _selectedFileName ?? 'profile.jpg';

      String downloadUrl;
      try {
        downloadUrl = await _uploadToCloudinary(user.uid, bytes, fileName);
      } catch (_) {
        downloadUrl = await _uploadToFirebaseStorageFallback(user.uid, bytes);
      }

      if (_currentAvatarUrl != null && _currentAvatarUrl!.isNotEmpty) {
        try {
          await CachedNetworkImage.evictFromCache(_currentAvatarUrl!);
        } catch (_) {}
      }

      await _firestore.collection('users').doc(user.uid).set({
        'profilePictureUrl': downloadUrl,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      try {
        await user.updatePhotoURL(downloadUrl);
      } catch (_) {}

      if (!mounted) return;
      _showSnack('Profile picture updated!');
      _handleClose(true);
    } catch (_) {
      _showSnack(
        'Failed to upload profile picture. Check your connection and try again.',
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() => _uploading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _auth.currentUser;
    final hasSelection = _selectedBytes != null;

    ImageProvider? previewProvider;
    if (_selectedBytes != null) {
      previewProvider = MemoryImage(_selectedBytes!);
    } else if (_currentAvatarUrl != null && _currentAvatarUrl!.isNotEmpty) {
      previewProvider = CachedNetworkImageProvider(_currentAvatarUrl!);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Update Profile Picture'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: _uploading ? null : () => _handleClose(false),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: user == null
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.account_circle_outlined,
                          size: 72,
                          color: Colors.grey,
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Please sign in to update your profile picture.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 16),
                        ),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: () => context.go('/login'),
                          child: const Text('Sign In'),
                        ),
                      ],
                    ),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Stack(
                          alignment: Alignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: hasSelection
                                      ? Colors.green
                                      : Colors.blue.shade200,
                                  width: 3,
                                ),
                              ),
                              child: CircleAvatar(
                                radius: 84,
                                backgroundColor: Colors.grey.shade200,
                                backgroundImage: previewProvider,
                                child: _loadingCurrent
                                    ? const CircularProgressIndicator()
                                    : previewProvider == null
                                        ? const Icon(
                                            Icons.person,
                                            size: 72,
                                            color: Colors.grey,
                                          )
                                        : null,
                              ),
                            ),
                            if (_uploading)
                              Positioned.fill(
                                child: ClipOval(
                                  child: Container(
                                    color: Colors.black54,
                                    child: const Center(
                                      child: CircularProgressIndicator(
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text(
                          hasSelection
                              ? 'Preview ready — tap Save to update'
                              : 'Select a clear photo for your profile',
                          style: TextStyle(
                            color: hasSelection
                                ? Colors.green.shade700
                                : Colors.grey.shade600,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 28),
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: OutlinedButton.icon(
                            onPressed: (_uploading || _picking)
                                ? null
                                : () => _pickImage(ImageSource.gallery),
                            icon: const Icon(Icons.photo_library_outlined),
                            label: Text(
                              hasSelection
                                  ? 'Choose Different Photo'
                                  : 'Choose from Gallery',
                            ),
                          ),
                        ),
                        if (!kIsWeb) ...[
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            height: 48,
                            child: OutlinedButton.icon(
                              onPressed: (_uploading || _picking)
                                  ? null
                                  : () => _pickImage(ImageSource.camera),
                              icon: const Icon(Icons.camera_alt_outlined),
                              label: const Text('Take a Photo'),
                            ),
                          ),
                        ],
                        if (hasSelection) ...[
                          const SizedBox(height: 20),
                          SizedBox(
                            width: double.infinity,
                            height: 50,
                            child: FilledButton.icon(
                              onPressed:
                                  _uploading ? null : uploadProfilePicture,
                              icon: _uploading
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.cloud_upload_outlined),
                              label: Text(
                                _uploading
                                    ? 'Uploading...'
                                    : 'Save Profile Picture',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextButton(
                          onPressed:
                              _uploading ? null : () => _handleClose(false),
                          child: const Text('Cancel'),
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
