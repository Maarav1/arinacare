import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shimmer/shimmer.dart';

DateTime? _parseFirestoreDate(dynamic raw) {
  if (raw is Timestamp) return raw.toDate();
  if (raw is DateTime) return raw;
  if (raw is String && raw.isNotEmpty) return DateTime.tryParse(raw);
  return null;
}

class UserProfile {
  final String uid;
  final String? firstName;
  final String? lastName;
  final String? profilePictureUrl;
  final String? gender;
  final String? relationshipStatus;
  final String? occupation;
  final String? educationLevel;
  final String? countryOfOrigin;
  final String? city;
  final String? countryOfResidence;
  final String? interestedIn;
  final List<String>? hobbies;
  final String? email;
  final String? phoneNumber;
  final DateTime? updatedAt;
  final DateTime? dateOfBirth;
  final int likesCount;
  final bool isOnline;

  UserProfile({
    required this.uid,
    this.firstName,
    this.lastName,
    this.profilePictureUrl,
    this.gender,
    this.relationshipStatus,
    this.occupation,
    this.educationLevel,
    this.countryOfOrigin,
    this.city,
    this.countryOfResidence,
    this.interestedIn,
    this.hobbies,
    this.email,
    this.phoneNumber,
    this.updatedAt,
    this.dateOfBirth,
    this.likesCount = 0,
    this.isOnline = false,
  });

  factory UserProfile.fromFirestore(DocumentSnapshot doc) {
    final data = (doc.data() as Map<String, dynamic>?) ?? {};
    return UserProfile(
      uid: doc.id,
      firstName: data['firstName'] as String?,
      lastName: data['lastName'] as String?,
      profilePictureUrl: data['profilePictureUrl'] as String?,
      gender: data['gender'] as String?,
      relationshipStatus: data['relationshipStatus'] as String?,
      occupation: data['occupation'] as String?,
      educationLevel: data['educationLevel'] as String?,
      countryOfOrigin: data['countryOfOrigin'] as String?,
      city: data['city'] as String?,
      countryOfResidence: data['countryOfResidence'] as String?,
      interestedIn: data['interestedIn'] as String?,
      hobbies: List<String>.from(data['hobbies'] ?? []),
      email: (data['email'] as String?) ?? (data['userEmail'] as String?),
      phoneNumber: data['phoneNumber'] as String?,
      updatedAt: _parseFirestoreDate(data['updatedAt']),
      dateOfBirth: _parseFirestoreDate(data['dateOfBirth']),
      likesCount: (data['likesCount'] as num?)?.toInt() ?? 0,
      isOnline: (data['isOnline'] as bool?) ?? false,
    );
  }

  String get fullName => [firstName, lastName]
      .where((n) => n != null && n.trim().isNotEmpty)
      .map((n) => n!.trim())
      .join(' ');

  String get location => [city, countryOfResidence]
      .where((l) => l != null && l.trim().isNotEmpty)
      .map((l) => l!.trim())
      .join(', ');

  int? get age {
    if (dateOfBirth == null) return null;
    final now = DateTime.now();
    int years = now.year - dateOfBirth!.year;
    if (now.month < dateOfBirth!.month ||
        (now.month == dateOfBirth!.month && now.day < dateOfBirth!.day)) {
      years--;
    }
    return years >= 0 ? years : null;
  }
}

class ProfileScreen extends StatefulWidget {
  final String? userId;

  const ProfileScreen({super.key, this.userId});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseFunctions _functions = FirebaseFunctions.instance;
  final ImagePicker _picker = ImagePicker();

  UserProfile? _userProfile;
  bool _isLoading = true;
  bool _isUploadingPhoto = false;
  bool _isCurrentUser = false;
  bool _hasError = false;
  bool _isLiked = false;
  bool _isFriend = false;
  bool _friendRequestPending = false;
  int _likesCount = 0;
  bool _isPerformingAction = false;

  @override
  void initState() {
    super.initState();
    _loadUserData();
  }

  @override
  void didUpdateWidget(covariant ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) {
      _loadUserData();
    }
  }

  Future<void> _loadUserData() async {
    try {
      if (mounted) {
        setState(() {
          _isLoading = true;
          _hasError = false;
        });
      }

      final currentUserId = _auth.currentUser?.uid;
      if (currentUserId == null) {
        if (mounted) setState(() => _hasError = true);
        return;
      }

      final targetUserId = widget.userId ?? currentUserId;
      _isCurrentUser = targetUserId == currentUserId;

      if (widget.userId != null && widget.userId == currentUserId) {
        if (mounted) {
          context.go('/profile');
          return;
        }
      }

      final doc = await _firestore.collection('users').doc(targetUserId).get();

      if (!doc.exists) {
        if (mounted) {
          setState(() => _hasError = true);
          _showSnackBar('User profile not found');
        }
        return;
      }

      final userProfile = UserProfile.fromFirestore(doc);

      int likesCountFromDB = userProfile.likesCount;
      try {
        final likeCountDoc =
            await _firestore.collection('like_counts').doc(targetUserId).get();
        final likeCountData = likeCountDoc.data();
        if (likeCountData != null && likeCountData['count'] != null) {
          likesCountFromDB = ((likeCountData['count'] as num?)?.toInt() ?? 0)
              .clamp(0, 999999999);
        }
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _userProfile = userProfile;
        _likesCount = likesCountFromDB;
      });

      if (!_isCurrentUser) {
        await _loadSocialStatus(targetUserId);
      }
    } catch (e) {
      debugPrint('Error loading profile: $e');
      if (mounted) {
        setState(() => _hasError = true);
        _showSnackBar('Failed to load profile');
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _shareProfile() {
    if (_userProfile == null) return;

    final profileUrl = 'https://maarav1.github.io/profile/${_userProfile!.uid}';

    showDialog(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Share Profile'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Share this link:'),
                const SizedBox(height: 8),
                SelectableText(
                  profileUrl,
                  style: const TextStyle(color: Colors.blue),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
              TextButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: profileUrl));
                  Navigator.pop(ctx);
                  _showSnackBar('Link copied to clipboard');
                },
                child: const Text('Copy Link'),
              ),
            ],
          ),
    );
  }

  Future<void> _loadSocialStatus(String targetUserId) async {
    final currentUserId = _auth.currentUser?.uid;
    if (currentUserId == null) return;

    try {
      final likeDoc =
          await _firestore
              .collection('users')
              .doc(targetUserId)
              .collection('likes')
              .doc(currentUserId)
              .get();

      if (mounted) {
        setState(() => _isLiked = likeDoc.exists);
      }

      await _checkFriendStatus(targetUserId);
    } catch (e) {
      debugPrint('Error loading social status: $e');
    }
  }

  Future<void> _checkFriendStatus(String targetUserId) async {
    final currentUserId = _auth.currentUser?.uid;
    if (currentUserId == null) return;

    final friendDoc =
        await _firestore
            .collection('users')
            .doc(currentUserId)
            .collection('friends')
            .doc(targetUserId)
            .get();

    if (friendDoc.exists) {
      if (mounted) {
        setState(() {
          _isFriend = true;
          _friendRequestPending = false;
        });
      }
      return;
    }

    final requestQuery =
        await _firestore
            .collection('friend_requests')
            .where('senderId', isEqualTo: currentUserId)
            .where('receiverId', isEqualTo: targetUserId)
            .where('status', isEqualTo: 'pending')
            .limit(1)
            .get();

    if (mounted) {
      setState(() {
        _isFriend = false;
        _friendRequestPending = requestQuery.docs.isNotEmpty;
      });
    }
  }

  Future<void> _toggleLike() async {
    if (_isPerformingAction ||
        _isCurrentUser ||
        _auth.currentUser == null ||
        _userProfile == null) {
      return;
    }

    setState(() => _isPerformingAction = true);

    final wasLiked = _isLiked;
    final oldLikesCount = _likesCount;

    setState(() {
      _isLiked = !wasLiked;
      _likesCount =
          wasLiked
              ? (oldLikesCount - 1).clamp(0, 999999999)
              : oldLikesCount + 1;
    });

    try {
      final currentUserId = _auth.currentUser!.uid;
      final targetUserId = _userProfile!.uid;

      final likeRef = _firestore
          .collection('users')
          .doc(targetUserId)
          .collection('likes')
          .doc(currentUserId);

      final likeCountRef = _firestore
          .collection('like_counts')
          .doc(targetUserId);

      final batch = _firestore.batch();
      if (wasLiked) {
        batch.delete(likeRef);
        batch.set(likeCountRef, {
          'count': FieldValue.increment(-1),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } else {
        batch.set(likeRef, {
          'timestamp': FieldValue.serverTimestamp(),
          'likerId': currentUserId,
        });
        batch.set(likeCountRef, {
          'count': FieldValue.increment(1),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
      await batch.commit();
    } catch (e) {
      debugPrint('Error toggling like: $e');
      if (mounted) {
        setState(() {
          _isLiked = wasLiked;
          _likesCount = oldLikesCount;
        });
        _showSnackBar('Failed to update like');
      }
    } finally {
      if (mounted) setState(() => _isPerformingAction = false);
    }
  }

  Future<void> _sendFriendRequest() async {
    if (_isPerformingAction ||
        _isCurrentUser ||
        _auth.currentUser == null ||
        _userProfile == null) {
      return;
    }

    setState(() => _isPerformingAction = true);

    try {
      final HttpsCallable callable = _functions.httpsCallable(
        'sendFriendRequest',
      );
      final result = await callable.call({
        'toUserId': _userProfile!.uid,
        'currentUserId': _auth.currentUser!.uid,
      });

      final data = result.data as Map?;
      if (data?['success'] == true) {
        if (mounted) {
          _showSnackBar('Friend request sent successfully');
          setState(() => _friendRequestPending = true);
        }
      } else {
        _showSnackBar(
          (data?['message'] as String?) ?? 'Failed to send request',
        );
      }
    } catch (e) {
      debugPrint('Error sending friend request: $e');
      _showSnackBar('Failed to send friend request');
    } finally {
      if (mounted) setState(() => _isPerformingAction = false);
    }
  }

  Future<Map<String, dynamic>> _getCloudinarySignature() async {
    try {
      final callable = _functions.httpsCallable('generateCloudinarySignature');
      final result = await callable();
      return Map<String, dynamic>.from(result.data as Map);
    } catch (_) {
      const functionsUrl =
          'https://us-central1-lifematters-c466d.cloudfunctions.net/generateCloudinarySignature';
      final response = await http
          .post(
            Uri.parse(functionsUrl),
            headers: {'Content-Type': 'application/json'},
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw Exception('Signature request failed (${response.statusCode})');
      }
      final responseData = json.decode(response.body) as Map<String, dynamic>;
      if (responseData['success'] == false) {
        throw Exception(responseData['error'] ?? 'Signature error');
      }
      return responseData;
    }
  }

  Future<String?> _uploadProfileImageBytes(
    String userId,
    Uint8List bytes,
    String fileName,
  ) async {
    try {
      if (bytes.lengthInBytes > 5 * 1024 * 1024) {
        _showSnackBar('Image too large. Please select an image under 5MB.');
        return null;
      }

      final sigData = await _getCloudinarySignature();
      final signature = sigData['signature'].toString();
      final timestamp = sigData['timestamp'].toString();
      final apiKey = sigData['api_key'].toString();
      final cloudName = sigData['cloud_name'].toString();
      final folder = sigData['folder'].toString();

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
                bytes,
                filename:
                    'profile_${userId}_${DateTime.now().millisecondsSinceEpoch}_$fileName',
              ),
            );

      final cloudinaryResponse = await request.send().timeout(
        const Duration(seconds: 30),
      );
      final responseDataString =
          await cloudinaryResponse.stream.bytesToString();
      final jsonResponse =
          json.decode(responseDataString) as Map<String, dynamic>;

      if (cloudinaryResponse.statusCode == 200 &&
          jsonResponse['secure_url'] != null) {
        return jsonResponse['secure_url'] as String;
      }
      final errorMsg = jsonResponse['error']?['message'] ?? 'Upload failed';
      throw Exception(errorMsg);
    } catch (e) {
      debugPrint('Error uploading to Cloudinary: $e');
      _showSnackBar('Failed to upload image');
      return null;
    }
  }

  Future<void> _pickImage() async {
    if (_isUploadingPhoto) return;
    try {
      final pickedFile = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 85,
      );

      if (pickedFile == null) return;

      final bytes = await pickedFile.readAsBytes();
      final fileName =
          pickedFile.name.isNotEmpty ? pickedFile.name : 'photo.jpg';

      await _updateProfilePicture(bytes, fileName);
    } catch (e) {
      _showSnackBar('Failed to pick image');
    }
  }

  Future<void> _updateProfilePicture(Uint8List bytes, String fileName) async {
    final userId = _auth.currentUser?.uid;
    if (userId == null) return;

    try {
      if (mounted) setState(() => _isUploadingPhoto = true);

      final profileImageUrl = await _uploadProfileImageBytes(
        userId,
        bytes,
        fileName,
      );
      if (profileImageUrl != null) {
        await _firestore.collection('users').doc(userId).set({
          'profilePictureUrl': profileImageUrl,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        await _loadUserData();
        _showSnackBar('Profile picture updated successfully');
      }
    } catch (e) {
      debugPrint('Error updating profile picture: $e');
      _showSnackBar('Failed to update profile picture');
    } finally {
      if (mounted) setState(() => _isUploadingPhoto = false);
    }
  }

  Future<void> _navigateToEditProfile() async {
    final shouldRefresh = await context.pushNamed<bool>('edit-profile');
    if (shouldRefresh == true && mounted) {
      await _loadUserData();
    }
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Widget _buildActionButtons() {
    if (_isCurrentUser || _isLoading) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      child:
          _isPerformingAction
              ? const Center(child: CircularProgressIndicator())
              : Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                runSpacing: 10,
                children: [
                  ElevatedButton.icon(
                    onPressed: _toggleLike,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _isLiked ? Colors.pink[50] : null,
                      foregroundColor: _isLiked ? Colors.pink : null,
                    ),
                    icon: Icon(
                      _isLiked ? Icons.favorite : Icons.favorite_border,
                    ),
                    label: Text('Like ($_likesCount)'),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _sendMessage(context),
                    icon: const Icon(Icons.message),
                    label: const Text('Message'),
                  ),
                  ElevatedButton.icon(
                    onPressed: _shareProfile,
                    icon: const Icon(Icons.share),
                    label: const Text('Share'),
                  ),
                  if (!_isFriend)
                    ElevatedButton.icon(
                      onPressed:
                          _friendRequestPending ? null : _sendFriendRequest,
                      style: ElevatedButton.styleFrom(
                        backgroundColor:
                            _friendRequestPending ? Colors.grey[300] : null,
                      ),
                      icon: Icon(
                        _friendRequestPending ? Icons.check : Icons.person_add,
                      ),
                      label: Text(
                        _friendRequestPending ? 'Request Sent' : 'Add Friend',
                      ),
                    ),
                  if (_isFriend)
                    ElevatedButton.icon(
                      onPressed: null,
                      style: ElevatedButton.styleFrom(
                        disabledBackgroundColor: Colors.green[50],
                        disabledForegroundColor: Colors.green.shade700,
                      ),
                      icon: const Icon(Icons.person),
                      label: const Text('Friends'),
                    ),
                ],
              ),
    );
  }

  Future<void> _sendMessage(BuildContext context) async {
    if (_auth.currentUser == null || _userProfile == null) {
      _showSnackBar('Please sign in to send messages');
      return;
    }

    if (_isCurrentUser) {
      _showSnackBar('You cannot message yourself');
      return;
    }

    final messageController = TextEditingController();

    final bool? shouldSend = await showDialog<bool>(
      context: context,
      builder: (dlgContext) {
        return Dialog(
          insetPadding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 480,
              maxHeight: MediaQuery.of(dlgContext).size.height * 0.6,
            ),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Message ${_userProfile?.firstName ?? _userProfile?.fullName ?? ''}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 16),
                  Flexible(
                    child: TextField(
                      controller: messageController,
                      decoration: const InputDecoration(
                        hintText: 'Type your message here...',
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.all(14),
                      ),
                      maxLines: 5,
                      minLines: 3,
                      maxLength: 500,
                      autofocus: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.favorite, color: Colors.red),
                        onPressed: () {
                          final currentText = messageController.text;
                          final selection = messageController.selection;
                          if (!selection.isValid) {
                            messageController.text = '$currentText❤️';
                            messageController
                                .selection = TextSelection.collapsed(
                              offset: messageController.text.length,
                            );
                          } else {
                            final newText = currentText.replaceRange(
                              selection.start,
                              selection.end,
                              '❤️',
                            );
                            messageController.text = newText;
                            messageController
                                .selection = TextSelection.collapsed(
                              offset: selection.start + 2,
                            );
                          }
                        },
                      ),
                      Row(
                        children: [
                          TextButton(
                            onPressed: () => Navigator.pop(dlgContext, false),
                            child: const Text('Cancel'),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: () {
                              if (messageController.text.trim().isEmpty) {
                                _showSnackBar('Message cannot be empty');
                                return;
                              }
                              Navigator.pop(dlgContext, true);
                            },
                            child: const Text('Send'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    final textToSend = messageController.text.trim();
    messageController.dispose();

    if (shouldSend == true && textToSend.isNotEmpty && mounted) {
      await _sendMessageToUser(textToSend);
    }
  }

  Future<void> _sendMessageToUser(String message) async {
    try {
      final currentUser = _auth.currentUser;
      if (currentUser == null || _userProfile == null) return;

      final currentUserId = currentUser.uid;
      final targetUserId = _userProfile!.uid;

      final participants = [currentUserId, targetUserId]..sort();
      final chatRoomId = participants.join('_');

      final currentUserDoc =
          await _firestore.collection('users').doc(currentUserId).get();
      final currentUserData = currentUserDoc.data() ?? {};

      final senderName =
          (currentUserData['fullName'] as String?) ??
          (currentUserData['firstName'] as String?) ??
          currentUser.displayName ??
          'User';
      final senderAvatar =
          (currentUserData['profilePictureUrl'] as String?) ?? '';

      final chatRoomRef = _firestore.collection('chat_rooms').doc(chatRoomId);
      final existingRoom = await chatRoomRef.get();

      await chatRoomRef.set({
        'participants': participants,
        'participantNames': {
          currentUserId: senderName,
          targetUserId:
              _userProfile!.fullName.isNotEmpty
                  ? _userProfile!.fullName
                  : 'User',
        },
        'participantAvatars': {
          currentUserId: senderAvatar,
          targetUserId: _userProfile!.profilePictureUrl ?? '',
        },
        'lastMessage': message,
        'lastMessageTime': FieldValue.serverTimestamp(),
        'lastMessageSender': currentUserId,
        'unreadCount': {targetUserId: FieldValue.increment(1)},
        if (!existingRoom.exists) 'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      await chatRoomRef.collection('messages').add({
        'content': message,
        'senderId': currentUserId,
        'senderName': senderName,
        'senderAvatar': senderAvatar,
        'timestamp': FieldValue.serverTimestamp(),
        'type': 'text',
        'isRead': false,
        'chatRoomId': chatRoomId,
      });

      _showSnackBar('Message sent successfully');

      if (mounted) {
        context.push('/chat/$chatRoomId');
      }
    } catch (e) {
      debugPrint('Error sending message: $e');
      _showSnackBar('Failed to send message');
    }
  }

  double get _profileCompletion {
    if (_userProfile == null) return 0.0;

    final fields = [
      _userProfile!.firstName,
      _userProfile!.lastName,
      _userProfile!.profilePictureUrl,
      _userProfile!.gender,
      _userProfile!.relationshipStatus,
      _userProfile!.occupation,
      _userProfile!.educationLevel,
      _userProfile!.countryOfOrigin,
      _userProfile!.city,
      _userProfile!.countryOfResidence,
      _userProfile!.interestedIn,
      _userProfile!.hobbies?.isNotEmpty == true,
    ];

    final completedFields =
        fields.where((field) {
          if (field is String) return field.trim().isNotEmpty;
          if (field is bool) return field == true;
          return field != null;
        }).length;

    return completedFields / fields.length;
  }

  void _openAvatarPreview(String imageUrl) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.92),
      builder:
          (ctx) => Dialog.fullscreen(
            backgroundColor: Colors.transparent,
            child: Stack(
              children: [
                Center(
                  child: InteractiveViewer(
                    child: CachedNetworkImage(
                      imageUrl: imageUrl,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
                Positioned(
                  top: 16,
                  right: 16,
                  child: SafeArea(
                    child: IconButton(
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black54,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ),
                ),
              ],
            ),
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isCurrentUser ? 'My Profile' : 'Profile'),
        leading:
            widget.userId != null
                ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => context.pop(),
                )
                : null,
        actions: [
          if (_isCurrentUser)
            IconButton(
              icon: const Icon(Icons.edit),
              onPressed: _navigateToEditProfile,
              tooltip: 'Edit Profile',
            ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadUserData,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: RefreshIndicator(
              onRefresh: _loadUserData,
              child:
                  _isLoading && _userProfile == null
                      ? _buildShimmerLoader()
                      : CustomScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        slivers: [
                          if (_hasError || _userProfile == null)
                            SliverFillRemaining(child: _buildErrorState())
                          else
                            SliverList(
                              delegate: SliverChildListDelegate([
                                const SizedBox(height: 16),
                                _buildProfileHeader(),
                                const SizedBox(height: 12),
                                _buildActionButtons(),
                                const SizedBox(height: 12),
                                _buildProfileContent(),
                              ]),
                            ),
                        ],
                      ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildShimmerLoader() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Shimmer.fromColors(
        baseColor: Colors.grey[300]!,
        highlightColor: Colors.grey[100]!,
        child: ListView(
          children: [
            const SizedBox(height: 16),
            const CircleAvatar(radius: 60, backgroundColor: Colors.white),
            const SizedBox(height: 16),
            Container(width: 200, height: 24, color: Colors.white),
            const SizedBox(height: 8),
            Container(width: 150, height: 16, color: Colors.white),
            const SizedBox(height: 32),
            ...List.generate(
              5,
              (index) => Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  height: 100,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.error_outline,
              size: 48,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 16),
            Text(
              _isCurrentUser ? 'Create your profile' : 'Profile not found',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 12),
            if (_isCurrentUser)
              FilledButton(
                onPressed: _navigateToEditProfile,
                child: const Text('Get Started'),
              )
            else
              OutlinedButton(
                onPressed: _loadUserData,
                child: const Text('Retry'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildProfileHeader() {
    final avatarUrl = _userProfile?.profilePictureUrl ?? '';
    final hasAvatar = avatarUrl.isNotEmpty;
    final displayName =
        _userProfile?.fullName.isNotEmpty == true
            ? _userProfile!.fullName
            : 'User';

    return Column(
      children: [
        GestureDetector(
          onTap:
              _isCurrentUser
                  ? _pickImage
                  : (hasAvatar ? () => _openAvatarPreview(avatarUrl) : null),
          child: Stack(
            alignment: Alignment.bottomRight,
            children: [
              CircleAvatar(
                radius: 60,
                backgroundColor: Colors.grey[200],
                backgroundImage:
                    hasAvatar ? CachedNetworkImageProvider(avatarUrl) : null,
                child:
                    !hasAvatar
                        ? const Icon(Icons.person, size: 50, color: Colors.grey)
                        : null,
              ),
              if (_isUploadingPhoto)
                Positioned.fill(
                  child: ClipOval(
                    child: Container(
                      color: Colors.black45,
                      child: const Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      ),
                    ),
                  ),
                ),
              if (_isCurrentUser && !_isUploadingPhoto)
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.blue,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: const Icon(Icons.edit, size: 16, color: Colors.white),
                ),
              if (!_isCurrentUser && _userProfile?.isOnline == true)
                Positioned(
                  bottom: 4,
                  right: 4,
                  child: Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: Colors.green,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          displayName,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          textAlign: TextAlign.center,
        ),
        if (_userProfile != null && _userProfile!.location.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _userProfile!.location,
              style: TextStyle(color: Colors.grey[600], fontSize: 16),
            ),
          ),
        if (_userProfile?.age != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${_userProfile!.age} years',
              style: TextStyle(color: Colors.grey[600], fontSize: 16),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.favorite, color: Colors.pink, size: 16),
              const SizedBox(width: 4),
              Text(
                '$_likesCount ${_likesCount == 1 ? 'like' : 'likes'}',
                style: TextStyle(
                  color: Colors.grey[600],
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        if (_isCurrentUser && _profileCompletion < 1.0) ...[
          const SizedBox(height: 16),
          GestureDetector(
            onTap: _navigateToEditProfile,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                children: [
                  LinearProgressIndicator(
                    value: _profileCompletion,
                    backgroundColor: Colors.grey[200],
                    valueColor: AlwaysStoppedAnimation<Color>(
                      _profileCompletion > 0.7
                          ? Colors.green
                          : _profileCompletion > 0.4
                          ? Colors.orange
                          : Colors.red,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Profile ${(_profileCompletion * 100).toStringAsFixed(0)}% complete - Tap to improve!',
                    style: TextStyle(
                      fontSize: 12,
                      color:
                          _profileCompletion > 0.7
                              ? Colors.green
                              : _profileCompletion > 0.4
                              ? Colors.orange
                              : Colors.red,
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildProfileContent() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          _buildSectionCard(
            title: 'About Me',
            children: [
              _buildInfoRow('Gender', _userProfile?.gender),
              _buildInfoRow('Relationship', _userProfile?.relationshipStatus),
              _buildInfoRow('Occupation', _userProfile?.occupation),
              _buildInfoRow('Education', _userProfile?.educationLevel),
              _buildInfoRow('From', _userProfile?.countryOfOrigin),
              _buildInfoRow('Lives in', _userProfile?.location),
            ],
          ),
          const SizedBox(height: 16),
          _buildSectionCard(
            title: 'Looking For',
            children: [
              Text(
                _userProfile?.interestedIn?.isNotEmpty == true
                    ? _userProfile!.interestedIn!
                    : 'Not specified',
                style: const TextStyle(fontSize: 16),
              ),
            ],
          ),
          if (_userProfile?.hobbies?.isNotEmpty ?? false) ...[
            const SizedBox(height: 16),
            _buildHobbiesSection(),
          ],
          if (_isCurrentUser) ...[
            const SizedBox(height: 16),
            _buildSectionCard(
              title: 'Private Information',
              children: [
                _buildInfoRow('Email', _userProfile?.email),
                _buildInfoRow('Phone', _userProfile?.phoneNumber),
              ],
            ),
          ],
          if (_userProfile?.updatedAt != null)
            Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 32),
              child: Text(
                'Last updated: ${_userProfile!.updatedAt!.toString().split(' ')[0]}',
                style: TextStyle(color: Colors.grey[500], fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSectionCard({
    required String title,
    required List<Widget> children,
  }) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _buildHobbiesSection() {
    return _buildSectionCard(
      title: 'Hobbies & Interests',
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children:
              _userProfile!.hobbies!
                  .map(
                    (hobby) => Chip(
                      label: Text(hobby),
                      backgroundColor: Colors.blue[50],
                    ),
                  )
                  .toList(),
        ),
      ],
    );
  }

  Widget _buildInfoRow(String label, String? value) {
    if (value == null || value.trim().isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.w500,
                color: Colors.grey,
              ),
            ),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 16))),
        ],
      ),
    );
  }
}
