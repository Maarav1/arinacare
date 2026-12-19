import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

class PickedImageResult {
  final XFile xFile;
  final Uint8List bytes;
  final String name;
  final int sizeInBytes;

  const PickedImageResult({
    required this.xFile,
    required this.bytes,
    required this.name,
    required this.sizeInBytes,
  });

  /// Returns a [File] on mobile/desktop platforms, or null on Web.
  File? get file => kIsWeb ? null : File(xFile.path);
}

class ImagePickerService {
  ImagePickerService._();
  static final ImagePickerService instance = ImagePickerService._();

  static const int defaultMaxBytes = 5 * 1024 * 1024; // 5 MB

  final ImagePicker _picker = ImagePicker();
  bool _isPicking = false;

  /// Pick a single image from gallery.
  Future<PickedImageResult?> pickFromGallery({
    double maxWidth = 1920,
    double maxHeight = 1920,
    int imageQuality = 85,
    int maxFileSizeBytes = defaultMaxBytes,
  }) {
    return pickImage(
      source: ImageSource.gallery,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      imageQuality: imageQuality,
      maxFileSizeBytes: maxFileSizeBytes,
    );
  }

  /// Pick a single image from camera (falls back to gallery on Web).
  Future<PickedImageResult?> pickFromCamera({
    double maxWidth = 1920,
    double maxHeight = 1920,
    int imageQuality = 85,
    int maxFileSizeBytes = defaultMaxBytes,
  }) {
    return pickImage(
      source: kIsWeb ? ImageSource.gallery : ImageSource.camera,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      imageQuality: imageQuality,
      maxFileSizeBytes: maxFileSizeBytes,
    );
  }

  /// Pick a single image from the specified [source].
  Future<PickedImageResult?> pickImage({
    required ImageSource source,
    double maxWidth = 1920,
    double maxHeight = 1920,
    int imageQuality = 85,
    int maxFileSizeBytes = defaultMaxBytes,
  }) async {
    if (_isPicking) return null;
    _isPicking = true;

    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
        imageQuality: imageQuality.clamp(1, 100),
      );

      if (picked == null) return null;

      return await _buildValidatedResult(
        picked,
        maxFileSizeBytes: maxFileSizeBytes,
      );
    } on PlatformException catch (e) {
      throw _mapPlatformError(e);
    } catch (e) {
      if (e is String) rethrow;
      throw 'Failed to pick image. Please try again.';
    } finally {
      _isPicking = false;
    }
  }

  /// Pick multiple images from gallery.
  Future<List<PickedImageResult>> pickMultipleImages({
    int maxCount = 10,
    double maxWidth = 1920,
    double maxHeight = 1920,
    int imageQuality = 85,
    int maxFileSizeBytes = defaultMaxBytes,
  }) async {
    if (_isPicking) return const [];
    _isPicking = true;

    try {
      final files = await _picker.pickMultiImage(
        maxWidth: maxWidth,
        maxHeight: maxHeight,
        imageQuality: imageQuality.clamp(1, 100),
      );

      if (files.isEmpty) return const [];

      final results = <PickedImageResult>[];
      for (final file in files.take(maxCount)) {
        final item = await _buildValidatedResult(
          file,
          maxFileSizeBytes: maxFileSizeBytes,
        );
        results.add(item);
      }
      return results;
    } on PlatformException catch (e) {
      throw _mapPlatformError(e);
    } catch (e) {
      if (e is String) rethrow;
      throw 'Failed to pick images. Please try again.';
    } finally {
      _isPicking = false;
    }
  }

  /// Recover an image on Android if the OS restarted the Activity while picking.
  Future<PickedImageResult?> retrieveLostImage({
    int maxFileSizeBytes = defaultMaxBytes,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return null;
    }

    try {
      final response = await _picker.retrieveLostData();
      if (response.isEmpty || response.file == null) return null;

      return await _buildValidatedResult(
        response.file!,
        maxFileSizeBytes: maxFileSizeBytes,
      );
    } catch (_) {
      return null;
    }
  }

  /// Shows a bottom sheet to choose Camera or Gallery (opens Gallery directly on Web).
  Future<PickedImageResult?> showImageSourceSheet(
    BuildContext context, {
    double maxWidth = 1920,
    double maxHeight = 1920,
    int imageQuality = 85,
    int maxFileSizeBytes = defaultMaxBytes,
  }) async {
    if (kIsWeb) {
      return pickFromGallery(
        maxWidth: maxWidth,
        maxHeight: maxHeight,
        imageQuality: imageQuality,
        maxFileSizeBytes: maxFileSizeBytes,
      );
    }

    final ImageSource? selectedSource = await showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('Choose from Gallery'),
                  onTap: () => Navigator.pop(sheetCtx, ImageSource.gallery),
                ),
                ListTile(
                  leading: const Icon(Icons.camera_alt_outlined),
                  title: const Text('Take a Photo'),
                  onTap: () => Navigator.pop(sheetCtx, ImageSource.camera),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (selectedSource == null) return null;

    return pickImage(
      source: selectedSource,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      imageQuality: imageQuality,
      maxFileSizeBytes: maxFileSizeBytes,
    );
  }

  Future<PickedImageResult> _buildValidatedResult(
    XFile file, {
    required int maxFileSizeBytes,
  }) async {
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw 'Selected image is empty.';
    }
    if (bytes.lengthInBytes > maxFileSizeBytes) {
      final maxMb = (maxFileSizeBytes / (1024 * 1024)).toStringAsFixed(0);
      throw 'Image must be less than $maxMb MB.';
    }

    final cleanName =
        file.name.trim().isNotEmpty ? file.name.trim() : 'image.jpg';

    return PickedImageResult(
      xFile: file,
      bytes: bytes,
      name: cleanName,
      sizeInBytes: bytes.lengthInBytes,
    );
  }

  String _mapPlatformError(PlatformException e) {
    switch (e.code) {
      case 'camera_access_denied':
        return 'Camera permission denied. Please enable it in Settings.';
      case 'photo_access_denied':
        return 'Photo library permission denied. Please enable it in Settings.';
      case 'already_active':
        return 'Image picker is already open.';
      default:
        return e.message?.isNotEmpty == true
            ? e.message!
            : 'Unable to access image. Please try again.';
    }
  }
}
