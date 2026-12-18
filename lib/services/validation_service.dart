import 'dart:io';
import 'dart:typed_data';

import '../constants/app_constants.dart';

class ValidationService {
  static String? validateEmail(String? email) {
    final trimmed = email?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Email is required';
    }

    final emailRegex = RegExp(
      r"^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+$",
    );

    if (!emailRegex.hasMatch(trimmed)) {
      return 'Please enter a valid email address';
    }

    return null;
  }

  static String? validatePassword(String? password) {
    if (password == null || password.isEmpty) {
      return 'Password is required';
    }

    if (password.length < AppConstants.minPasswordLength) {
      return 'Password must be at least ${AppConstants.minPasswordLength} characters';
    }

    if (!password.contains(RegExp(r'[A-Z]'))) {
      return 'Include at least one uppercase letter';
    }

    if (!password.contains(RegExp(r'[a-z]'))) {
      return 'Include at least one lowercase letter';
    }

    if (!password.contains(RegExp(r'[0-9]'))) {
      return 'Include at least one number';
    }

    if (!password.contains(RegExp(r'''[!@#$%^&*(),.?":{}|<>_\-+=\[\]\\\/~;'`]'''))) {
      return 'Include at least one special character';
    }

    return null;
  }

  static String? validateRequiredField(String? value, String fieldName) {
    if (value == null || value.trim().isEmpty) {
      return '$fieldName is required';
    }
    return null;
  }

  static String? validateName(String? value, String fieldName) {
    final requiredError = validateRequiredField(value, fieldName);
    if (requiredError != null) return requiredError;

    final trimmed = value!.trim();
    if (trimmed.length < 2) {
      return '$fieldName must be at least 2 characters';
    }

    if (!RegExp(r"^[a-zA-ZÀ-ÿ\s\-']+$").hasMatch(trimmed)) {
      return '$fieldName can only contain letters, spaces, hyphens, and apostrophes';
    }

    return null;
  }

  static String? validateDateOfBirth(DateTime? date) {
    if (date == null) {
      return 'Date of birth is required';
    }

    final now = DateTime.now();
    if (date.isAfter(now)) {
      return 'Date of birth cannot be in the future';
    }

    final age = now.year - date.year;
    final hasBirthdayOccurred =
        now.month > date.month ||
        (now.month == date.month && now.day >= date.day);

    final actualAge = hasBirthdayOccurred ? age : age - 1;

    if (actualAge < AppConstants.minAgeYears) {
      return 'You must be at least ${AppConstants.minAgeYears} years old';
    }

    if (actualAge > 120) {
      return 'Please enter a valid date of birth';
    }

    return null;
  }

  static String? validateHobbies(List<String> hobbies) {
    if (hobbies.isEmpty) {
      return 'Please select at least one hobby';
    }

    if (hobbies.length > 10) {
      return 'Please select no more than 10 hobbies';
    }

    return null;
  }

  static String? validatePhoneNumber(String? phone) {
    final trimmed = phone?.trim() ?? '';
    if (trimmed.isEmpty) {
      return null; // Phone is optional
    }

    final cleanedPhone = trimmed.replaceAll(RegExp(r'[^\d+]'), '');
    final phoneRegex = RegExp(r'^\+?[0-9]{8,15}$');

    if (!phoneRegex.hasMatch(cleanedPhone)) {
      return 'Please enter a valid phone number (8-15 digits)';
    }

    return null;
  }

  static String? validateCountry(String? country) {
    final trimmed = country?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Country is required';
    }

    if (trimmed.length < 2) {
      return 'Please enter a valid country name';
    }

    if (!RegExp(r"^[a-zA-ZÀ-ÿ\s\-\.']+$").hasMatch(trimmed)) {
      return 'Country name contains invalid characters';
    }

    return null;
  }

  static String? validateCity(String? city) {
    final trimmed = city?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'City is required';
    }

    if (trimmed.length < 2) {
      return 'Please enter a valid city name';
    }

    if (!RegExp(r"^[a-zA-ZÀ-ÿ\s\-\.']+$").hasMatch(trimmed)) {
      return 'City name contains invalid characters';
    }

    return null;
  }

  static String? validateProfileImage(
    File? image, {
    Uint8List? imageBytes,
  }) {
    if (image == null && imageBytes == null) {
      return 'Profile image is required';
    }
    return null;
  }

  static String? validateTermsAgreement(bool agreed) {
    if (!agreed) {
      return 'You must agree to the terms and conditions';
    }
    return null;
  }

  // Comprehensive form validation
  static Map<String, String?> validateSignupForm({
    required String firstName,
    required String lastName,
    required String email,
    required String password,
    required String countryOfOrigin,
    required String countryOfResidence,
    required String city,
    required DateTime? dateOfBirth,
    required List<String> hobbies,
    required File? profileImage,
    required bool agreedToTerms,
    String? phoneNumber,
    Uint8List? profileImageBytes,
  }) {
    return {
      'firstName': validateName(firstName, 'First Name'),
      'lastName': validateName(lastName, 'Last Name'),
      'email': validateEmail(email),
      'password': validatePassword(password),
      'countryOfOrigin': validateCountry(countryOfOrigin),
      'countryOfResidence': validateCountry(countryOfResidence),
      'city': validateCity(city),
      'dateOfBirth': validateDateOfBirth(dateOfBirth),
      'hobbies': validateHobbies(hobbies),
      'profileImage': validateProfileImage(
        profileImage,
        imageBytes: profileImageBytes,
      ),
      'terms': validateTermsAgreement(agreedToTerms),
      'phoneNumber': validatePhoneNumber(phoneNumber),
    };
  }

  static bool isFormValid(Map<String, String?> validationResults) {
    return validationResults.values.every((error) => error == null);
  }

  static String? getFirstValidationError(
    Map<String, String?> validationResults,
  ) {
    for (final error in validationResults.values) {
      if (error != null) {
        return error;
      }
    }
    return null;
  }

  static List<String> getAllValidationErrors(
    Map<String, String?> validationResults,
  ) {
    return validationResults.values
        .where((error) => error != null)
        .cast<String>()
        .toList();
  }
}