import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

class ImageUploadService {
  static const int maxFileSizeBytes = 5 * 1024 * 1024; // 5MB
  static const Duration _timeout = Duration(seconds: 30);

  /// Upload from a [File] (Mobile/Desktop).
  static Future<String?> uploadProfileImage(
    File imageFile,
    String userId,
  ) async {
    if (!await imageFile.exists()) {
      throw 'Selected image file could not be found.';
    }
    final bytes = await imageFile.readAsBytes();
    final name = imageFile.path.split(Platform.pathSeparator).last;
    return uploadImageBytes(
      bytes,
      userId,
      fileName: name.isNotEmpty ? name : 'profile.jpg',
    );
  }

  /// Upload directly from an [XFile] (Works on Android, iOS, and Web).
  static Future<String?> uploadXFile(XFile file, String userId) async {
    final bytes = await file.readAsBytes();
    final name = file.name.isNotEmpty ? file.name : 'image.jpg';
    return uploadImageBytes(bytes, userId, fileName: name);
  }

  /// Upload raw image bytes (Works on Android, iOS, and Web).
  static Future<String?> uploadImageBytes(
    Uint8List bytes,
    String userId, {
    String fileName = 'profile.jpg',
  }) async {
    if (bytes.isEmpty) {
      throw 'Selected image is empty.';
    }
    if (bytes.lengthInBytes > maxFileSizeBytes) {
      throw 'Image must be less than 5MB.';
    }

    try {
      final HttpsCallable callable = FirebaseFunctions.instance.httpsCallable(
        'generateCloudinarySignature',
      );

      final results = await callable().timeout(_timeout);
      final data = Map<String, dynamic>.from(results.data as Map? ?? {});

      final signature = data['signature']?.toString() ?? '';
      final timestamp = data['timestamp']?.toString() ?? '';
      final apiKey = data['api_key']?.toString() ?? '';
      final cloudName = data['cloud_name']?.toString() ?? '';
      final folder = data['folder']?.toString() ?? '';

      if (signature.isEmpty ||
          timestamp.isEmpty ||
          apiKey.isEmpty ||
          cloudName.isEmpty) {
        throw 'Invalid upload configuration from server.';
      }

      final uploadUrl =
          'https://api.cloudinary.com/v1_1/$cloudName/image/upload';

      final safeName =
          '${userId}_${DateTime.now().millisecondsSinceEpoch}_$fileName';

      final request =
          http.MultipartRequest('POST', Uri.parse(uploadUrl))
            ..fields['api_key'] = apiKey
            ..fields['timestamp'] = timestamp
            ..fields['signature'] = signature
            ..fields['folder'] = folder
            ..files.add(
              http.MultipartFile.fromBytes('file', bytes, filename: safeName),
            );

      final response = await request.send().timeout(_timeout);
      final responseData = await response.stream.bytesToString();

      Map<String, dynamic> jsonResponse = {};
      try {
        final decoded = json.decode(responseData);
        if (decoded is Map<String, dynamic>) {
          jsonResponse = decoded;
        }
      } catch (_) {}

      if (response.statusCode == 200 && jsonResponse['secure_url'] != null) {
        return jsonResponse['secure_url'].toString();
      }

      final serverError = jsonResponse['error']?['message']?.toString();
      throw serverError ??
          'Upload failed (${response.statusCode}): ${response.reasonPhrase ?? 'Unknown error'}';
    } catch (e) {
      if (e is String) rethrow;
      throw 'Image upload failed: ${e.toString()}';
    }
  }
}
