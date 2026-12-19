import 'package:cloud_firestore/cloud_firestore.dart';

class UserModel {
  final String uid;
  final String firstName;
  final String lastName;
  final String fullName;
  final String gender;
  final String interestedIn;
  final String relationshipStatus;
  final String occupation;
  final String educationLevel;
  final String countryOfOrigin;
  final String countryOfResidence;
  final String city;
  final String phoneNumber;
  final String userEmail;
  final List<String> hobbies;
  final String? profilePictureUrl;
  final DateTime? dateOfBirth;
  final bool isOnline;
  final bool emailVisibility;
  final bool phoneVisibility;
  final DateTime createdAt;
  final DateTime updatedAt;

  UserModel({
    required this.uid,
    required this.firstName,
    required this.lastName,
    String? fullName,
    required this.gender,
    required this.interestedIn,
    required this.relationshipStatus,
    required this.occupation,
    required this.educationLevel,
    required this.countryOfOrigin,
    required this.countryOfResidence,
    required this.city,
    required this.phoneNumber,
    required this.userEmail,
    required this.hobbies,
    this.profilePictureUrl,
    this.dateOfBirth,
    this.isOnline = false,
    this.emailVisibility = false,
    this.phoneVisibility = false,
    required this.createdAt,
    required this.updatedAt,
  }) : fullName = (fullName != null && fullName.trim().isNotEmpty)
            ? fullName.trim()
            : '$firstName $lastName'.trim();

  static DateTime? _parseNullableDate(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String && raw.isNotEmpty) return DateTime.tryParse(raw);
    return null;
  }

  static DateTime _parseDate(dynamic raw) {
    return _parseNullableDate(raw) ?? DateTime.now();
  }

  static List<String> _parseStringList(dynamic raw) {
    if (raw is List) {
      return raw
          .map((e) => e?.toString() ?? '')
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return <String>[];
  }

  // Convert to Map for Firestore
  Map<String, dynamic> toMap({bool isNew = false}) {
    return {
      'firstName': firstName.trim(),
      'lastName': lastName.trim(),
      'fullName': fullName,
      'gender': gender,
      'interestedIn': interestedIn,
      'relationshipStatus': relationshipStatus,
      'occupation': occupation,
      'educationLevel': educationLevel,
      'countryOfOrigin': countryOfOrigin.trim(),
      'countryOfResidence': countryOfResidence.trim(),
      'city': city.trim(),
      'phoneNumber': phoneNumber.trim(),
      'userEmail': userEmail.trim(),
      'email': userEmail.trim(),
      'hobbies': hobbies,
      'profilePictureUrl': profilePictureUrl ?? '',
      'isOnline': isOnline,
      'emailVisibility': emailVisibility,
      'phoneVisibility': phoneVisibility,
      'createdAt': isNew
          ? FieldValue.serverTimestamp()
          : Timestamp.fromDate(createdAt),
      'updatedAt': FieldValue.serverTimestamp(),
      if (dateOfBirth != null) 'dateOfBirth': Timestamp.fromDate(dateOfBirth!),
    };
  }

  // Create from Firestore document
  factory UserModel.fromFirestore(DocumentSnapshot doc) {
    final data = (doc.data() as Map<String, dynamic>?) ?? <String, dynamic>{};
    final first = data['firstName']?.toString() ?? '';
    final last = data['lastName']?.toString() ?? '';
    final rawFull = data['fullName']?.toString();
    final rawAvatar = data['profilePictureUrl']?.toString();

    return UserModel(
      uid: doc.id,
      firstName: first,
      lastName: last,
      fullName: rawFull,
      gender: data['gender']?.toString() ?? '',
      interestedIn: data['interestedIn']?.toString() ?? '',
      relationshipStatus: data['relationshipStatus']?.toString() ?? '',
      occupation: data['occupation']?.toString() ?? '',
      educationLevel: data['educationLevel']?.toString() ?? '',
      countryOfOrigin: data['countryOfOrigin']?.toString() ?? '',
      countryOfResidence: data['countryOfResidence']?.toString() ?? '',
      city: data['city']?.toString() ?? '',
      phoneNumber: data['phoneNumber']?.toString() ?? '',
      userEmail:
          data['userEmail']?.toString() ?? data['email']?.toString() ?? '',
      hobbies: _parseStringList(data['hobbies']),
      profilePictureUrl:
          (rawAvatar != null && rawAvatar.isNotEmpty) ? rawAvatar : null,
      dateOfBirth: _parseNullableDate(data['dateOfBirth']),
      isOnline: data['isOnline'] == true,
      emailVisibility: data['emailVisibility'] == true,
      phoneVisibility: data['phoneVisibility'] == true,
      createdAt: _parseDate(data['createdAt']),
      updatedAt: _parseDate(data['updatedAt']),
    );
  }

  UserModel copyWith({
    String? firstName,
    String? lastName,
    String? fullName,
    String? gender,
    String? interestedIn,
    String? relationshipStatus,
    String? occupation,
    String? educationLevel,
    String? countryOfOrigin,
    String? countryOfResidence,
    String? city,
    String? phoneNumber,
    String? userEmail,
    List<String>? hobbies,
    String? profilePictureUrl,
    DateTime? dateOfBirth,
    bool? isOnline,
    bool? emailVisibility,
    bool? phoneVisibility,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return UserModel(
      uid: uid,
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      fullName: fullName,
      gender: gender ?? this.gender,
      interestedIn: interestedIn ?? this.interestedIn,
      relationshipStatus: relationshipStatus ?? this.relationshipStatus,
      occupation: occupation ?? this.occupation,
      educationLevel: educationLevel ?? this.educationLevel,
      countryOfOrigin: countryOfOrigin ?? this.countryOfOrigin,
      countryOfResidence: countryOfResidence ?? this.countryOfResidence,
      city: city ?? this.city,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      userEmail: userEmail ?? this.userEmail,
      hobbies: hobbies ?? this.hobbies,
      profilePictureUrl: profilePictureUrl ?? this.profilePictureUrl,
      dateOfBirth: dateOfBirth ?? this.dateOfBirth,
      isOnline: isOnline ?? this.isOnline,
      emailVisibility: emailVisibility ?? this.emailVisibility,
      phoneVisibility: phoneVisibility ?? this.phoneVisibility,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}