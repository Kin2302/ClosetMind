import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_subject_segmentation/google_mlkit_subject_segmentation.dart';

/// On-device foreground cutout service powered by Google ML Kit Subject Segmentation.
abstract class SubjectSegmentationService {
  /// Returns transparent PNG bytes of the foreground garment, or `null` to fall back to the original image.
  Future<Uint8List?> removeBackground(String imagePath);
}

class MlKitSubjectSegmentationService implements SubjectSegmentationService {
  const MlKitSubjectSegmentationService();

  @override
  Future<Uint8List?> removeBackground(String imagePath) async {
    if (kIsWeb || !Platform.isAndroid || imagePath.trim().isEmpty) {
      return null;
    }

    final segmenter = SubjectSegmenter(
      options: SubjectSegmenterOptions(
        enableForegroundBitmap: true,
        enableForegroundConfidenceMask: false,
        enableMultipleSubjects: SubjectResultOptions(
          enableConfidenceMask: false,
          enableSubjectBitmap: false,
        ),
      ),
    );

    try {
      final inputImage = InputImage.fromFilePath(imagePath);
      final result = await segmenter.processImage(inputImage);
      final bytes = result.foregroundBitmap;
      if (bytes == null || bytes.isEmpty) return null;
      return bytes;
    } catch (_) {
      return null;
    } finally {
      try {
        await segmenter.close();
      } catch (_) {}
    }
  }
}
