import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:camera/camera.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/app_constants.dart';

typedef _ProcessedImage = ({
  Uint8List bytes,
  FacePose alignedPose,
  FacePose capturePose,
});

class FaceNotFoundException implements Exception {}

enum FaceAlignmentAlgorithm {
  eyeAnchor,
  faceBox,
  eyeDistance,
  eyeMouth,
  balanced,
  eyeHeadSize,
}

enum FaceAlignmentIssue {
  noFace,
  faceCamera,
  moveLeft,
  moveRight,
  moveUp,
  moveDown,
  moveCloser,
  moveAway,
  turnLeft,
  turnRight,
  rotateLeft,
  rotateRight,
  fineTune,
  ready,
}

class FaceAlignmentFeedback {
  const FaceAlignmentFeedback({required this.score, required this.issue});

  final int score;
  final FaceAlignmentIssue issue;

  bool get isReady => issue == FaceAlignmentIssue.ready;
}

class FaceContourPoint {
  const FaceContourPoint(this.x, this.y);

  final double x;
  final double y;
}

/// Facial landmarks normalized to the upright image (0..1).
class FacePose {
  const FacePose({
    required this.faceCenterX,
    required this.faceCenterY,
    required this.faceWidth,
    required this.faceHeight,
    required this.leftEyeX,
    required this.leftEyeY,
    required this.rightEyeX,
    required this.rightEyeY,
    required this.mouthLeftX,
    required this.mouthLeftY,
    required this.mouthRightX,
    required this.mouthRightY,
    required this.mouthX,
    required this.mouthY,
    required this.eyeDistance,
    required this.roll,
    required this.yaw,
    this.imageAspectRatio = AppConstants.faceOutputAspectRatio,
    this.leftEyeContour = const [],
    this.rightEyeContour = const [],
    this.upperLipContour = const [],
    this.lowerLipContour = const [],
  });

  final double faceCenterX;
  final double faceCenterY;
  final double faceWidth;
  final double faceHeight;
  final double? leftEyeX;
  final double? leftEyeY;
  final double? rightEyeX;
  final double? rightEyeY;
  final double? mouthLeftX;
  final double? mouthLeftY;
  final double? mouthRightX;
  final double? mouthRightY;
  final double? mouthX;
  final double? mouthY;
  final double eyeDistance;
  final double roll;
  final double yaw;
  final double imageAspectRatio;
  final List<FaceContourPoint> leftEyeContour;
  final List<FaceContourPoint> rightEyeContour;
  final List<FaceContourPoint> upperLipContour;
  final List<FaceContourPoint> lowerLipContour;

  bool get hasEyeLandmarks =>
      leftEyeX != null &&
      leftEyeY != null &&
      rightEyeX != null &&
      rightEyeY != null;

  bool get hasMouthLandmarks => mouthX != null && mouthY != null;

  bool get hasLandmarks => hasEyeLandmarks && hasMouthLandmarks;
}

class FaceReference {
  const FaceReference({
    required this.faceCenterX,
    required this.faceCenterY,
    required this.faceWidth,
    required this.faceHeight,
    required this.leftEyeX,
    required this.leftEyeY,
    required this.rightEyeX,
    required this.rightEyeY,
    required this.mouthLeftX,
    required this.mouthLeftY,
    required this.mouthRightX,
    required this.mouthRightY,
    required this.mouthX,
    required this.mouthY,
    required this.eyeDistance,
    required this.roll,
    required this.yaw,
    this.aspectRatio = AppConstants.faceOutputAspectRatio,
    this.isCanonical = true,
    this.leftEyeContour = const [],
    this.rightEyeContour = const [],
    this.upperLipContour = const [],
    this.lowerLipContour = const [],
  });

  const FaceReference.generic()
    : faceCenterX = AppConstants.alignmentTargetFaceCenterX,
      faceCenterY = AppConstants.alignmentTargetFaceCenterY,
      faceWidth = AppConstants.alignmentTargetFaceWidth,
      faceHeight = AppConstants.alignmentTargetFaceHeight,
      leftEyeX = AppConstants.alignmentTargetLeftEyeX,
      leftEyeY = AppConstants.alignmentTargetEyeY,
      rightEyeX = AppConstants.alignmentTargetRightEyeX,
      rightEyeY = AppConstants.alignmentTargetEyeY,
      mouthLeftX = AppConstants.alignmentTargetMouthLeftX,
      mouthLeftY = AppConstants.alignmentTargetMouthY,
      mouthRightX = AppConstants.alignmentTargetMouthRightX,
      mouthRightY = AppConstants.alignmentTargetMouthY,
      mouthX = AppConstants.alignmentTargetMouthX,
      mouthY = AppConstants.alignmentTargetMouthCenterY,
      eyeDistance = AppConstants.alignmentTargetEyeDistance,
      roll = 0,
      yaw = 0,
      aspectRatio = AppConstants.faceOutputAspectRatio,
      isCanonical = true,
      leftEyeContour = const [],
      rightEyeContour = const [],
      upperLipContour = const [],
      lowerLipContour = const [];

  final double faceCenterX;
  final double faceCenterY;
  final double faceWidth;
  final double faceHeight;
  final double leftEyeX;
  final double leftEyeY;
  final double rightEyeX;
  final double rightEyeY;
  final double mouthLeftX;
  final double mouthLeftY;
  final double mouthRightX;
  final double mouthRightY;
  final double mouthX;
  final double mouthY;
  final double eyeDistance;
  final double roll;
  final double yaw;
  final double aspectRatio;
  final bool isCanonical;
  final List<FaceContourPoint> leftEyeContour;
  final List<FaceContourPoint> rightEyeContour;
  final List<FaceContourPoint> upperLipContour;
  final List<FaceContourPoint> lowerLipContour;

  factory FaceReference.fromPose(FacePose pose, {bool isCanonical = true}) {
    if (!pose.hasLandmarks) {
      throw ArgumentError('A complete face pose is required as a reference.');
    }
    return FaceReference(
      faceCenterX: pose.faceCenterX,
      faceCenterY: pose.faceCenterY,
      faceWidth: pose.faceWidth,
      faceHeight: pose.faceHeight,
      leftEyeX: pose.leftEyeX!,
      leftEyeY: pose.leftEyeY!,
      rightEyeX: pose.rightEyeX!,
      rightEyeY: pose.rightEyeY!,
      mouthLeftX: pose.mouthLeftX ?? pose.mouthX!,
      mouthLeftY: pose.mouthLeftY ?? pose.mouthY!,
      mouthRightX: pose.mouthRightX ?? pose.mouthX!,
      mouthRightY: pose.mouthRightY ?? pose.mouthY!,
      mouthX: pose.mouthX!,
      mouthY: pose.mouthY!,
      eyeDistance: pose.eyeDistance,
      roll: pose.roll,
      yaw: pose.yaw,
      aspectRatio: pose.imageAspectRatio,
      isCanonical: isCanonical,
      leftEyeContour: pose.leftEyeContour,
      rightEyeContour: pose.rightEyeContour,
      upperLipContour: pose.upperLipContour,
      lowerLipContour: pose.lowerLipContour,
    );
  }

  /// Isotropically projects this reference into a canvas with [targetAspect]
  /// (width / height) centered inside the frame without stretching.
  FaceReference projectToAspectRatio(double targetAspect) {
    if (!targetAspect.isFinite ||
        targetAspect <= 0 ||
        (targetAspect - aspectRatio).abs() < 1e-4) {
      return this;
    }
    final double scaleX;
    final double scaleY;
    final double offsetX;
    final double offsetY;
    if (targetAspect < aspectRatio) {
      scaleX = 1.0;
      offsetX = 0.0;
      scaleY = targetAspect / aspectRatio;
      offsetY = (1.0 - scaleY) / 2.0;
    } else {
      scaleX = aspectRatio / targetAspect;
      offsetX = (1.0 - scaleX) / 2.0;
      scaleY = 1.0;
      offsetY = 0.0;
    }

    double mapX(double x) => offsetX + x * scaleX;
    double mapY(double y) => offsetY + y * scaleY;
    List<FaceContourPoint> mapContour(List<FaceContourPoint> contour) => [
      for (final point in contour)
        FaceContourPoint(mapX(point.x), mapY(point.y)),
    ];

    return FaceReference(
      faceCenterX: mapX(faceCenterX),
      faceCenterY: mapY(faceCenterY),
      faceWidth: faceWidth * scaleX,
      faceHeight: faceHeight * scaleY,
      leftEyeX: mapX(leftEyeX),
      leftEyeY: mapY(leftEyeY),
      rightEyeX: mapX(rightEyeX),
      rightEyeY: mapY(rightEyeY),
      mouthLeftX: mapX(mouthLeftX),
      mouthLeftY: mapY(mouthLeftY),
      mouthRightX: mapX(mouthRightX),
      mouthRightY: mapY(mouthRightY),
      mouthX: mapX(mouthX),
      mouthY: mapY(mouthY),
      eyeDistance: eyeDistance * scaleX,
      roll: roll,
      yaw: yaw,
      aspectRatio: targetAspect,
      isCanonical: isCanonical,
      leftEyeContour: mapContour(leftEyeContour),
      rightEyeContour: mapContour(rightEyeContour),
      upperLipContour: mapContour(upperLipContour),
      lowerLipContour: mapContour(lowerLipContour),
    );
  }

  Map<String, dynamic> toJson() => {
    'faceCenterX': faceCenterX,
    'faceCenterY': faceCenterY,
    'faceWidth': faceWidth,
    'faceHeight': faceHeight,
    'leftEyeX': leftEyeX,
    'leftEyeY': leftEyeY,
    'rightEyeX': rightEyeX,
    'rightEyeY': rightEyeY,
    'mouthLeftX': mouthLeftX,
    'mouthLeftY': mouthLeftY,
    'mouthRightX': mouthRightX,
    'mouthRightY': mouthRightY,
    'mouthX': mouthX,
    'mouthY': mouthY,
    'eyeDistance': eyeDistance,
    'roll': roll,
    'yaw': yaw,
    'aspectRatio': aspectRatio,
    'isCanonical': isCanonical,
    'leftEyeContour': _contourToJson(leftEyeContour),
    'rightEyeContour': _contourToJson(rightEyeContour),
    'upperLipContour': _contourToJson(upperLipContour),
    'lowerLipContour': _contourToJson(lowerLipContour),
  };

  factory FaceReference.fromJson(Map<String, dynamic> json) {
    double value(String key) => (json[key] as num).toDouble();
    List<FaceContourPoint> contour(String key) => _contourFromJson(json[key]);
    return FaceReference(
      faceCenterX: value('faceCenterX'),
      faceCenterY: value('faceCenterY'),
      faceWidth: value('faceWidth'),
      faceHeight: value('faceHeight'),
      leftEyeX: value('leftEyeX'),
      leftEyeY: value('leftEyeY'),
      rightEyeX: value('rightEyeX'),
      rightEyeY: value('rightEyeY'),
      mouthLeftX: value('mouthLeftX'),
      mouthLeftY: value('mouthLeftY'),
      mouthRightX: value('mouthRightX'),
      mouthRightY: value('mouthRightY'),
      mouthX: value('mouthX'),
      mouthY: value('mouthY'),
      eyeDistance: value('eyeDistance'),
      roll: value('roll'),
      yaw: value('yaw'),
      aspectRatio:
          (json['aspectRatio'] as num?)?.toDouble() ??
          AppConstants.faceOutputAspectRatio,
      isCanonical: json['isCanonical'] == true,
      leftEyeContour: contour('leftEyeContour'),
      rightEyeContour: contour('rightEyeContour'),
      upperLipContour: contour('upperLipContour'),
      lowerLipContour: contour('lowerLipContour'),
    );
  }

  static List<Map<String, double>> _contourToJson(
    List<FaceContourPoint> contour,
  ) => [
    for (final point in contour) {'x': point.x, 'y': point.y},
  ];

  static List<FaceContourPoint> _contourFromJson(Object? value) {
    if (value is! List) return const [];
    return [
      for (final point in value)
        if (point is Map<String, dynamic> &&
            point['x'] is num &&
            point['y'] is num)
          FaceContourPoint(
            (point['x'] as num).toDouble(),
            (point['y'] as num).toDouble(),
          ),
    ];
  }
}

class FaceAlignmentResult {
  const FaceAlignmentResult({
    required this.file,
    required this.pose,
    this.capturePose,
  });

  final File file;
  final FacePose pose;
  final FacePose? capturePose;

  FacePose get effectiveCapturePose => capturePose ?? pose;
}

class FaceAlignmentService {
  FaceAlignmentService({this._preferences})
    : _liveDetector = _createDetector(
        minFaceSize: AppConstants.faceLiveMinSize,
        enableContours: true,
      ),
      _photoDetector = _createDetector(
        minFaceSize: AppConstants.faceImageMinSize,
        enableContours: true,
      );

  static const _referenceKey = 'oneframe.face_reference.v1';
  static const _captureReferenceKey = 'oneframe.capture_reference.v2';

  bool get hasCaptureReference =>
      _preferences?.getBool(_captureReferenceKey) == true && reference != null;

  static const _algorithmKey = 'oneframe.face_alignment_algorithm.v1';

  final SharedPreferences? _preferences;
  final FaceDetector _liveDetector;
  final FaceDetector _photoDetector;
  bool _liveDetectionBusy = false;

  static FaceDetector _createDetector({
    required double minFaceSize,
    required bool enableContours,
  }) => FaceDetector(
    options: FaceDetectorOptions(
      performanceMode: FaceDetectorMode.accurate,
      enableLandmarks: true,
      enableContours: enableContours,
      enableClassification: false,
      minFaceSize: minFaceSize,
    ),
  );

  FaceReference get targetReference {
    final stored = reference;
    return stored ?? const FaceReference.generic();
  }

  FaceAlignmentAlgorithm get alignmentAlgorithm {
    final index = _preferences?.getInt(_algorithmKey);
    if (index == null ||
        index < 0 ||
        index >= FaceAlignmentAlgorithm.values.length) {
      return FaceAlignmentAlgorithm.eyeAnchor;
    }
    return FaceAlignmentAlgorithm.values[index];
  }

  Future<void> saveAlignmentAlgorithm(FaceAlignmentAlgorithm algorithm) async {
    await _preferences?.setInt(_algorithmKey, algorithm.index);
  }

  FaceReference? get reference {
    final raw = _preferences?.getString(_referenceKey);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return FaceReference.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveReference(FacePose pose) async {
    if (_preferences == null || !pose.hasLandmarks) return;
    await _preferences.setString(
      _referenceKey,
      jsonEncode(FaceReference.fromPose(pose, isCanonical: true).toJson()),
    );
    await _preferences.setBool(_captureReferenceKey, true);
  }

  Future<File> align(
    String sourcePath, {
    FaceAlignmentAlgorithm? algorithm,
  }) async => (await alignWithMetadata(sourcePath, algorithm: algorithm)).file;

  Future<FacePose> analyzePhoto(String sourcePath) async {
    final face = await _detectPhotoFace(sourcePath);
    final bytes = await File(sourcePath).readAsBytes();
    final size = await Isolate.run(() => _orientedImageSize(bytes));
    final pose = _canonicalizeImageOrder(
      _poseFromFace(face, size.$1, size.$2),
    );
    if (!pose.hasEyeLandmarks) throw FaceNotFoundException();
    return pose;
  }

  Future<FaceAlignmentResult> alignWithMetadata(
    String sourcePath, {
    bool mirrorImage = false,
    FaceAlignmentAlgorithm? algorithm,
    FaceReference? referenceOverride,
  }) async {
    final face = await _detectPhotoFace(sourcePath);
    final rawFace = _RawFaceData.fromFace(face);
    if (!rawFace.hasEyeLandmarks) throw FaceNotFoundException();
    final bytes = await File(sourcePath).readAsBytes();
    final alignmentReference =
        referenceOverride ?? reference ?? const FaceReference.generic();
    final effectiveAlgorithm = algorithm ?? alignmentAlgorithm;
    // Decode, orient, warp, and compute both pre-alignment and post-alignment
    // poses in a single background isolate pass to avoid double-decoding.
    final processed = await Isolate.run(
      () => _processImage(
        bytes: bytes,
        rawFace: rawFace,
        reference: alignmentReference,
        algorithm: effectiveAlgorithm,
        mirrorImage: mirrorImage,
      ),
    );
    final file = await _writeAlignedFile(processed.bytes);
    return FaceAlignmentResult(
      file: file,
      pose: processed.alignedPose,
      capturePose: processed.capturePose,
    );
  }

  Future<File> _writeAlignedFile(Uint8List bytes) async {
    final directory = await getTemporaryDirectory();
    final file = File(
      '${directory.path}${Platform.pathSeparator}aligned_${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  Future<Face> _detectPhotoFace(String sourcePath) async {
    final faces = await _photoDetector.processImage(
      InputImage.fromFilePath(sourcePath),
    );
    if (faces.isEmpty) throw FaceNotFoundException();
    faces.sort((a, b) {
      final aArea = a.boundingBox.width * a.boundingBox.height;
      final bArea = b.boundingBox.width * b.boundingBox.height;
      return bArea.compareTo(aArea);
    });
    return faces.first;
  }

  Future<File> centerCrop(String sourcePath) async {
    final bytes = await File(sourcePath).readAsBytes();
    final processed = await Isolate.run(() => _centerCropImage(bytes));
    final directory = await getTemporaryDirectory();
    final file = File(
      '${directory.path}${Platform.pathSeparator}aligned_${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    await file.writeAsBytes(processed, flush: true);
    return file;
  }

  Future<FacePose?> analyzeCameraImage({
    required CameraImage image,
    required CameraDescription camera,
    required DeviceOrientation deviceOrientation,
  }) async {
    if (_liveDetectionBusy) return null;
    final cameraImage = _cameraInputImage(
      image: image,
      camera: camera,
      deviceOrientation: deviceOrientation,
    );
    if (cameraImage == null) return null;

    _liveDetectionBusy = true;
    try {
      final faces = await _liveDetector.processImage(cameraImage.inputImage);
      if (faces.isEmpty) return null;
      faces.sort((a, b) {
        final aArea = a.boundingBox.width * a.boundingBox.height;
        final bArea = b.boundingBox.width * b.boundingBox.height;
        return bArea.compareTo(aArea);
      });
      final pose = _poseFromFace(
        faces.first,
        cameraImage.width,
        cameraImage.height,
      );
      return camera.lensDirection == CameraLensDirection.front
          ? _canonicalizeImageOrder(_mirrorPose(pose))
          : _canonicalizeImageOrder(pose);
    } catch (_) {
      // A dropped frame should never stop the preview or capture flow.
      return null;
    } finally {
      _liveDetectionBusy = false;
    }
  }

  FaceAlignmentFeedback feedbackFor(
    FacePose? pose, {
    bool? compareFacialFeatures,
  }) => calculateFeedback(
    pose,
    targetReference,
    compareFacialFeatures: compareFacialFeatures ?? reference != null,
  );

  static FaceAlignmentFeedback calculateFeedback(
    FacePose? pose,
    FaceReference target, {
    bool compareFacialFeatures = true,
  }) {
    if (pose == null) {
      return const FaceAlignmentFeedback(
        score: 0,
        issue: FaceAlignmentIssue.noFace,
      );
    }
    final effectiveTarget = target.projectToAspectRatio(pose.imageAspectRatio);
    var total = 0.0;
    var weight = 0.0;
    void add(double actual, double expected, double tolerance, double factor) {
      total += _difference(actual, expected, tolerance) * factor;
      weight += factor;
    }

    add(pose.faceCenterX, effectiveTarget.faceCenterX, 0.18, 1.7);
    add(pose.faceCenterY, effectiveTarget.faceCenterY, 0.16, 1.4);
    add(pose.faceWidth, effectiveTarget.faceWidth, 0.20, 1.3);
    add(pose.faceHeight, effectiveTarget.faceHeight, 0.22, 0.7);
    add(pose.roll, effectiveTarget.roll, 14, 1.1);
    add(pose.yaw, effectiveTarget.yaw, 18, 1.0);
    if (compareFacialFeatures) {
      if (pose.hasEyeLandmarks) {
        add(pose.leftEyeX!, effectiveTarget.leftEyeX, 0.12, 0.8);
        add(pose.leftEyeY!, effectiveTarget.leftEyeY, 0.12, 0.9);
        add(pose.rightEyeX!, effectiveTarget.rightEyeX, 0.12, 0.8);
        add(pose.rightEyeY!, effectiveTarget.rightEyeY, 0.12, 0.9);
        add(pose.eyeDistance, effectiveTarget.eyeDistance, 0.16, 0.8);
      } else {
        total += 1.2;
        weight += 1.2;
      }
      if (pose.hasMouthLandmarks) {
        add(pose.mouthX!, effectiveTarget.mouthX, 0.14, 0.9);
        add(pose.mouthY!, effectiveTarget.mouthY, 0.14, 1.2);
      } else {
        total += 1.2;
        weight += 1.2;
      }
    }

    final rawScore = (1 - (total / weight).clamp(0.0, 1.0)) * 100;
    final score = rawScore.round().clamp(0, 100);

    if (!pose.hasLandmarks) {
      return FaceAlignmentFeedback(
        score: math.min(score, AppConstants.alignmentReadyScore - 1),
        issue: FaceAlignmentIssue.faceCamera,
      );
    }

    final horizontalDelta = pose.faceCenterX - effectiveTarget.faceCenterX;
    if (horizontalDelta > AppConstants.alignmentHorizontalHintThreshold) {
      return FaceAlignmentFeedback(
        score: score,
        issue: FaceAlignmentIssue.moveLeft,
      );
    }
    if (horizontalDelta < -AppConstants.alignmentHorizontalHintThreshold) {
      return FaceAlignmentFeedback(
        score: score,
        issue: FaceAlignmentIssue.moveRight,
      );
    }

    final verticalDelta = pose.faceCenterY - effectiveTarget.faceCenterY;
    if (verticalDelta > AppConstants.alignmentVerticalHintThreshold) {
      return FaceAlignmentFeedback(
        score: score,
        issue: FaceAlignmentIssue.moveUp,
      );
    }
    if (verticalDelta < -AppConstants.alignmentVerticalHintThreshold) {
      return FaceAlignmentFeedback(
        score: score,
        issue: FaceAlignmentIssue.moveDown,
      );
    }

    final widthDelta = pose.faceWidth - effectiveTarget.faceWidth;
    if (widthDelta < -AppConstants.alignmentDistanceHintThreshold) {
      return FaceAlignmentFeedback(
        score: score,
        issue: FaceAlignmentIssue.moveCloser,
      );
    }
    if (widthDelta > AppConstants.alignmentDistanceHintThreshold) {
      return FaceAlignmentFeedback(
        score: score,
        issue: FaceAlignmentIssue.moveAway,
      );
    }

    // In mirrored preview space, positive yaw means the user's head is turned
    // toward their right, so prompt them to turn left back toward center.
    final yawDelta = pose.yaw - effectiveTarget.yaw;
    if (yawDelta > AppConstants.alignmentYawHintThreshold) {
      return FaceAlignmentFeedback(
        score: score,
        issue: FaceAlignmentIssue.turnLeft,
      );
    }
    if (yawDelta < -AppConstants.alignmentYawHintThreshold) {
      return FaceAlignmentFeedback(
        score: score,
        issue: FaceAlignmentIssue.turnRight,
      );
    }

    // In mirrored preview space, positive roll means the user's head is tilted
    // toward their left shoulder, so prompt them to tilt right.
    final rollDelta = pose.roll - effectiveTarget.roll;
    if (rollDelta > AppConstants.alignmentRollHintThreshold) {
      return FaceAlignmentFeedback(
        score: score,
        issue: FaceAlignmentIssue.rotateRight,
      );
    }
    if (rollDelta < -AppConstants.alignmentRollHintThreshold) {
      return FaceAlignmentFeedback(
        score: score,
        issue: FaceAlignmentIssue.rotateLeft,
      );
    }

    return FaceAlignmentFeedback(
      score: score,
      issue: score >= AppConstants.alignmentReadyScore
          ? FaceAlignmentIssue.ready
          : FaceAlignmentIssue.fineTune,
    );
  }

  /// Packs a 3-plane YUV420 camera buffer into a contiguous NV21 byte buffer.
  static Uint8List packYuv420ToNv21({
    required int width,
    required int height,
    required Uint8List yBytes,
    required int yRowStride,
    int yPixelStride = 1,
    required Uint8List uBytes,
    required int uRowStride,
    required int uPixelStride,
    required Uint8List vBytes,
    required int vRowStride,
    required int vPixelStride,
  }) {
    final uvWidth = (width + 1) ~/ 2;
    final uvHeight = (height + 1) ~/ 2;
    final ySize = width * height;
    final out = Uint8List(ySize + uvWidth * uvHeight * 2);

    if (yRowStride == width && yPixelStride == 1 && yBytes.length >= ySize) {
      out.setRange(0, ySize, yBytes);
    } else {
      var dst = 0;
      for (var row = 0; row < height; row++) {
        final rowOffset = row * yRowStride;
        for (var col = 0; col < width; col++) {
          out[dst++] = yBytes[rowOffset + col * yPixelStride];
        }
      }
    }

    var uvDst = ySize;
    for (var row = 0; row < uvHeight; row++) {
      final vRowOffset = row * vRowStride;
      final uRowOffset = row * uRowStride;
      for (var col = 0; col < uvWidth; col++) {
        out[uvDst++] = vBytes[vRowOffset + col * vPixelStride];
        out[uvDst++] = uBytes[uRowOffset + col * uPixelStride];
      }
    }
    return out;
  }

  /// Computes the post-alignment canonical [FacePose] for an image with raw
  /// face geometry [raw] and dimensions [sourceWidth] x [sourceHeight].
  static FacePose transformPose({
    required double faceCenterX,
    required double faceCenterY,
    required double faceWidth,
    required double faceHeight,
    required double leftEyeX,
    required double leftEyeY,
    required double rightEyeX,
    required double rightEyeY,
    double? mouthLeftX,
    double? mouthLeftY,
    double? mouthRightX,
    double? mouthRightY,
    double? mouthX,
    double? mouthY,
    double roll = 0,
    double yaw = 0,
    List<FaceContourPoint> leftEyeContour = const [],
    List<FaceContourPoint> rightEyeContour = const [],
    List<FaceContourPoint> upperLipContour = const [],
    List<FaceContourPoint> lowerLipContour = const [],
    FaceReference? reference,
    FaceAlignmentAlgorithm algorithm = FaceAlignmentAlgorithm.eyeAnchor,
    int outputWidth = AppConstants.faceOutputWidth,
    int outputHeight = AppConstants.faceOutputHeight,
    bool mirrorImage = false,
  }) {
    final transform = _solveAlignmentTransform(
      leftX: leftEyeX,
      leftY: leftEyeY,
      rightX: rightEyeX,
      rightY: rightEyeY,
      faceCenterX: faceCenterX,
      faceCenterY: faceCenterY,
      faceWidth: faceWidth,
      faceHeight: faceHeight,
      mouthX: mouthX,
      mouthY: mouthY,
      reference: reference,
      algorithm: algorithm,
      width: outputWidth,
      height: outputHeight,
      mirrorImage: mirrorImage,
    );
    return _buildAlignedPose(
      transform: transform,
      faceCenterX: faceCenterX,
      faceCenterY: faceCenterY,
      faceWidth: faceWidth,
      faceHeight: faceHeight,
      leftEyeX: leftEyeX,
      leftEyeY: leftEyeY,
      rightEyeX: rightEyeX,
      rightEyeY: rightEyeY,
      mouthLeftX: mouthLeftX,
      mouthLeftY: mouthLeftY,
      mouthRightX: mouthRightX,
      mouthRightY: mouthRightY,
      mouthX: mouthX,
      mouthY: mouthY,
      yaw: yaw,
      leftEyeContour: leftEyeContour,
      rightEyeContour: rightEyeContour,
      upperLipContour: upperLipContour,
      lowerLipContour: lowerLipContour,
      outputWidth: outputWidth,
      outputHeight: outputHeight,
      mirrorImage: mirrorImage,
    );
  }

  Future<void> dispose() async {
    await _liveDetector.close();
    await _photoDetector.close();
  }

  static double _difference(double actual, double expected, double tolerance) {
    // Face detection jitters by a few pixels between camera frames. A linear
    // penalty makes that normal noise dominate the score and creates an
    // artificial ceiling around 85. Use a soft quadratic penalty: small
    // deviations stay forgiving, while a full tolerance still costs the
    // entire component.
    final normalized = ((actual - expected).abs() / tolerance)
        .clamp(0.0, 1.0)
        .toDouble();
    return normalized * normalized;
  }

  static FacePose _mirrorPose(FacePose pose) {
    double mirror(double value) => 1 - value;
    double? mirrorNullable(double? value) =>
        value == null ? null : mirror(value);
    return FacePose(
      faceCenterX: mirror(pose.faceCenterX),
      faceCenterY: pose.faceCenterY,
      faceWidth: pose.faceWidth,
      faceHeight: pose.faceHeight,
      leftEyeX: mirrorNullable(pose.leftEyeX),
      leftEyeY: pose.leftEyeY,
      rightEyeX: mirrorNullable(pose.rightEyeX),
      rightEyeY: pose.rightEyeY,
      mouthLeftX: mirrorNullable(pose.mouthLeftX),
      mouthLeftY: pose.mouthLeftY,
      mouthRightX: mirrorNullable(pose.mouthRightX),
      mouthRightY: pose.mouthRightY,
      mouthX: mirrorNullable(pose.mouthX),
      mouthY: pose.mouthY,
      eyeDistance: pose.eyeDistance,
      roll: -pose.roll,
      yaw: -pose.yaw,
      imageAspectRatio: pose.imageAspectRatio,
      leftEyeContour: [
        for (final point in pose.leftEyeContour)
          FaceContourPoint(mirror(point.x), point.y),
      ],
      rightEyeContour: [
        for (final point in pose.rightEyeContour)
          FaceContourPoint(mirror(point.x), point.y),
      ],
      upperLipContour: [
        for (final point in pose.upperLipContour.reversed)
          FaceContourPoint(mirror(point.x), point.y),
      ],
      lowerLipContour: [
        for (final point in pose.lowerLipContour.reversed)
          FaceContourPoint(mirror(point.x), point.y),
      ],
    );
  }

  /// Ensures `leftEye` is always screen-left (`leftEyeX <= rightEyeX`) and
  /// `mouthLeft` is screen-left (`mouthLeftX <= mouthRightX`) without flipping
  /// horizontal position or head Euler angles.
  static FacePose _canonicalizeImageOrder(FacePose pose) {
    final swapEyes = pose.hasEyeLandmarks && pose.leftEyeX! > pose.rightEyeX!;
    final swapMouth =
        pose.mouthLeftX != null &&
        pose.mouthRightX != null &&
        pose.mouthLeftX! > pose.mouthRightX!;
    if (!swapEyes && !swapMouth) return pose;
    return FacePose(
      faceCenterX: pose.faceCenterX,
      faceCenterY: pose.faceCenterY,
      faceWidth: pose.faceWidth,
      faceHeight: pose.faceHeight,
      leftEyeX: swapEyes ? pose.rightEyeX : pose.leftEyeX,
      leftEyeY: swapEyes ? pose.rightEyeY : pose.leftEyeY,
      rightEyeX: swapEyes ? pose.leftEyeX : pose.rightEyeX,
      rightEyeY: swapEyes ? pose.leftEyeY : pose.rightEyeY,
      mouthLeftX: swapMouth ? pose.mouthRightX : pose.mouthLeftX,
      mouthLeftY: swapMouth ? pose.mouthRightY : pose.mouthLeftY,
      mouthRightX: swapMouth ? pose.mouthLeftX : pose.mouthRightX,
      mouthRightY: swapMouth ? pose.mouthLeftY : pose.mouthRightY,
      mouthX: pose.mouthX,
      mouthY: pose.mouthY,
      eyeDistance: pose.eyeDistance,
      roll: pose.roll,
      yaw: pose.yaw,
      imageAspectRatio: pose.imageAspectRatio,
      leftEyeContour: swapEyes ? pose.rightEyeContour : pose.leftEyeContour,
      rightEyeContour: swapEyes ? pose.leftEyeContour : pose.rightEyeContour,
      upperLipContour: pose.upperLipContour,
      lowerLipContour: pose.lowerLipContour,
    );
  }

  static FacePose _poseFromFace(Face face, int imageWidth, int imageHeight) {
    final width = imageWidth.toDouble();
    final height = imageHeight.toDouble();
    final leftEyePx = face.landmarks[FaceLandmarkType.leftEye]?.position;
    final rightEyePx = face.landmarks[FaceLandmarkType.rightEye]?.position;
    final leftEye = _normalizedLandmark(
      face,
      FaceLandmarkType.leftEye,
      width,
      height,
    );
    final rightEye = _normalizedLandmark(
      face,
      FaceLandmarkType.rightEye,
      width,
      height,
    );
    final mouthLeft = _normalizedLandmark(
      face,
      FaceLandmarkType.leftMouth,
      width,
      height,
    );
    final mouthRight = _normalizedLandmark(
      face,
      FaceLandmarkType.rightMouth,
      width,
      height,
    );
    final mouthBottom = _normalizedLandmark(
      face,
      FaceLandmarkType.bottomMouth,
      width,
      height,
    );
    final mouthX = mouthLeft != null && mouthRight != null
        ? (mouthLeft.$1 + mouthRight.$1) / 2
        : mouthBottom?.$1;
    final mouthY = mouthLeft != null && mouthRight != null
        ? (mouthLeft.$2 + mouthRight.$2) / 2
        : mouthBottom?.$2;
    final leftEyeContour = _normalizedContour(
      face,
      FaceContourType.leftEye,
      width,
      height,
    );
    final rightEyeContour = _normalizedContour(
      face,
      FaceContourType.rightEye,
      width,
      height,
    );
    // ML Kit returns the four lip edges as separate polylines. Join the
    // matching outer and inner edges in opposite directions so each stored
    // contour is a real closed lip shape instead of two unrelated lines.
    final upperLipTop = _normalizedContour(
      face,
      FaceContourType.upperLipTop,
      width,
      height,
    );
    final upperLipBottom = _normalizedContour(
      face,
      FaceContourType.upperLipBottom,
      width,
      height,
    );
    final lowerLipTop = _normalizedContour(
      face,
      FaceContourType.lowerLipTop,
      width,
      height,
    );
    final lowerLipBottom = _normalizedContour(
      face,
      FaceContourType.lowerLipBottom,
      width,
      height,
    );
    final upperLipContour = [...upperLipTop, ...lowerLipBottom.reversed];
    final lowerLipContour = [...upperLipBottom, ...lowerLipTop.reversed];
    final eyeDistance = leftEyePx != null && rightEyePx != null
        ? math.sqrt(
                math.pow(rightEyePx.x - leftEyePx.x, 2) +
                    math.pow(rightEyePx.y - leftEyePx.y, 2),
              ) /
              width
        : 0.0;

    return FacePose(
      faceCenterX: face.boundingBox.center.dx / width,
      faceCenterY: face.boundingBox.center.dy / height,
      faceWidth: face.boundingBox.width / width,
      faceHeight: face.boundingBox.height / height,
      leftEyeX: leftEye?.$1,
      leftEyeY: leftEye?.$2,
      rightEyeX: rightEye?.$1,
      rightEyeY: rightEye?.$2,
      mouthLeftX: mouthLeft?.$1,
      mouthLeftY: mouthLeft?.$2,
      mouthRightX: mouthRight?.$1,
      mouthRightY: mouthRight?.$2,
      mouthX: mouthX,
      mouthY: mouthY,
      eyeDistance: eyeDistance,
      roll: face.headEulerAngleZ ?? 0,
      yaw: face.headEulerAngleY ?? 0,
      imageAspectRatio: width / height,
      leftEyeContour: leftEyeContour,
      rightEyeContour: rightEyeContour,
      upperLipContour: upperLipContour,
      lowerLipContour: lowerLipContour,
    );
  }

  static (double, double)? _normalizedLandmark(
    Face face,
    FaceLandmarkType type,
    double width,
    double height,
  ) {
    final point = face.landmarks[type]?.position;
    if (point == null) return null;
    return (
      (point.x / width).clamp(0.0, 1.0),
      (point.y / height).clamp(0.0, 1.0),
    );
  }

  static List<FaceContourPoint> _normalizedContour(
    Face face,
    FaceContourType type,
    double width,
    double height,
  ) {
    final points = face.contours[type]?.points;
    if (points == null) return [];
    return [
      for (final point in points)
        FaceContourPoint(
          (point.x / width).clamp(0.0, 1.0),
          (point.y / height).clamp(0.0, 1.0),
        ),
    ];
  }

  static _CameraInputImage? _cameraInputImage({
    required CameraImage image,
    required CameraDescription camera,
    required DeviceOrientation deviceOrientation,
  }) {
    final rotation = _inputImageRotation(camera, deviceOrientation);
    if (rotation == null || image.planes.isEmpty) return null;

    final isQuarterTurn = rotation.rawValue == 90 || rotation.rawValue == 270;
    final width = isQuarterTurn ? image.height : image.width;
    final height = isQuarterTurn ? image.width : image.height;

    if (Platform.isAndroid && image.format.group == ImageFormatGroup.nv21) {
      final plane = image.planes.first;
      return _CameraInputImage(
        inputImage: InputImage.fromBytes(
          bytes: plane.bytes,
          metadata: InputImageMetadata(
            size: Size(image.width.toDouble(), image.height.toDouble()),
            rotation: rotation,
            format: InputImageFormat.nv21,
            bytesPerRow: plane.bytesPerRow,
          ),
        ),
        width: width,
        height: height,
      );
    }

    if (Platform.isAndroid &&
        image.format.group == ImageFormatGroup.yuv420 &&
        image.planes.length >= 3) {
      final yPlane = image.planes[0];
      final uPlane = image.planes[1];
      final vPlane = image.planes[2];
      final nv21Bytes = packYuv420ToNv21(
        width: image.width,
        height: image.height,
        yBytes: yPlane.bytes,
        yRowStride: yPlane.bytesPerRow,
        yPixelStride: yPlane.bytesPerPixel ?? 1,
        uBytes: uPlane.bytes,
        uRowStride: uPlane.bytesPerRow,
        uPixelStride: uPlane.bytesPerPixel ?? 1,
        vBytes: vPlane.bytes,
        vRowStride: vPlane.bytesPerRow,
        vPixelStride: vPlane.bytesPerPixel ?? 1,
      );
      return _CameraInputImage(
        inputImage: InputImage.fromBytes(
          bytes: nv21Bytes,
          metadata: InputImageMetadata(
            size: Size(image.width.toDouble(), image.height.toDouble()),
            rotation: rotation,
            format: InputImageFormat.nv21,
            bytesPerRow: image.width,
          ),
        ),
        width: width,
        height: height,
      );
    }

    if (Platform.isIOS && image.format.group == ImageFormatGroup.bgra8888) {
      final plane = image.planes.first;
      return _CameraInputImage(
        inputImage: InputImage.fromBytes(
          bytes: plane.bytes,
          metadata: InputImageMetadata(
            size: Size(image.width.toDouble(), image.height.toDouble()),
            rotation: rotation,
            format: InputImageFormat.bgra8888,
            bytesPerRow: plane.bytesPerRow,
          ),
        ),
        width: width,
        height: height,
      );
    }
    return null;
  }

  static InputImageRotation? _inputImageRotation(
    CameraDescription camera,
    DeviceOrientation deviceOrientation,
  ) {
    const orientations = <DeviceOrientation, int>{
      DeviceOrientation.portraitUp: 0,
      DeviceOrientation.landscapeLeft: 90,
      DeviceOrientation.portraitDown: 180,
      DeviceOrientation.landscapeRight: 270,
    };
    final sensorOrientation = camera.sensorOrientation;
    if (Platform.isIOS) {
      return InputImageRotationValue.fromRawValue(sensorOrientation);
    }
    final compensation = orientations[deviceOrientation];
    if (compensation == null) return null;
    final rotation = camera.lensDirection == CameraLensDirection.front
        ? (sensorOrientation + compensation) % 360
        : (sensorOrientation - compensation + 360) % 360;
    return InputImageRotationValue.fromRawValue(rotation);
  }
}

class _CameraInputImage {
  const _CameraInputImage({
    required this.inputImage,
    required this.width,
    required this.height,
  });

  final InputImage inputImage;
  final int width;
  final int height;
}

class _RawFaceData {
  const _RawFaceData({
    required this.faceCenterX,
    required this.faceCenterY,
    required this.faceWidth,
    required this.faceHeight,
    required this.leftEyeX,
    required this.leftEyeY,
    required this.rightEyeX,
    required this.rightEyeY,
    required this.mouthLeftX,
    required this.mouthLeftY,
    required this.mouthRightX,
    required this.mouthRightY,
    required this.mouthBottomX,
    required this.mouthBottomY,
    required this.roll,
    required this.yaw,
    required this.leftEyeContour,
    required this.rightEyeContour,
    required this.upperLipTop,
    required this.upperLipBottom,
    required this.lowerLipTop,
    required this.lowerLipBottom,
  });

  factory _RawFaceData.fromFace(Face face) {
    List<FaceContourPoint> rawContour(FaceContourType type) {
      final points = face.contours[type]?.points;
      if (points == null) return const [];
      return [
        for (final point in points)
          FaceContourPoint(point.x.toDouble(), point.y.toDouble()),
      ];
    }

    final leftEye = face.landmarks[FaceLandmarkType.leftEye]?.position;
    final rightEye = face.landmarks[FaceLandmarkType.rightEye]?.position;
    final mouthLeft = face.landmarks[FaceLandmarkType.leftMouth]?.position;
    final mouthRight = face.landmarks[FaceLandmarkType.rightMouth]?.position;
    final mouthBottom = face.landmarks[FaceLandmarkType.bottomMouth]?.position;
    return _RawFaceData(
      faceCenterX: face.boundingBox.center.dx.toDouble(),
      faceCenterY: face.boundingBox.center.dy.toDouble(),
      faceWidth: face.boundingBox.width.toDouble(),
      faceHeight: face.boundingBox.height.toDouble(),
      leftEyeX: leftEye?.x.toDouble(),
      leftEyeY: leftEye?.y.toDouble(),
      rightEyeX: rightEye?.x.toDouble(),
      rightEyeY: rightEye?.y.toDouble(),
      mouthLeftX: mouthLeft?.x.toDouble(),
      mouthLeftY: mouthLeft?.y.toDouble(),
      mouthRightX: mouthRight?.x.toDouble(),
      mouthRightY: mouthRight?.y.toDouble(),
      mouthBottomX: mouthBottom?.x.toDouble(),
      mouthBottomY: mouthBottom?.y.toDouble(),
      roll: face.headEulerAngleZ ?? 0,
      yaw: face.headEulerAngleY ?? 0,
      leftEyeContour: rawContour(FaceContourType.leftEye),
      rightEyeContour: rawContour(FaceContourType.rightEye),
      upperLipTop: rawContour(FaceContourType.upperLipTop),
      upperLipBottom: rawContour(FaceContourType.upperLipBottom),
      lowerLipTop: rawContour(FaceContourType.lowerLipTop),
      lowerLipBottom: rawContour(FaceContourType.lowerLipBottom),
    );
  }

  final double faceCenterX;
  final double faceCenterY;
  final double faceWidth;
  final double faceHeight;
  final double? leftEyeX;
  final double? leftEyeY;
  final double? rightEyeX;
  final double? rightEyeY;
  final double? mouthLeftX;
  final double? mouthLeftY;
  final double? mouthRightX;
  final double? mouthRightY;
  final double? mouthBottomX;
  final double? mouthBottomY;
  final double roll;
  final double yaw;
  final List<FaceContourPoint> leftEyeContour;
  final List<FaceContourPoint> rightEyeContour;
  final List<FaceContourPoint> upperLipTop;
  final List<FaceContourPoint> upperLipBottom;
  final List<FaceContourPoint> lowerLipTop;
  final List<FaceContourPoint> lowerLipBottom;

  bool get hasEyeLandmarks =>
      leftEyeX != null &&
      leftEyeY != null &&
      rightEyeX != null &&
      rightEyeY != null;

  double? get mouthX => mouthLeftX != null && mouthRightX != null
      ? (mouthLeftX! + mouthRightX!) / 2
      : mouthBottomX;

  double? get mouthY => mouthLeftY != null && mouthRightY != null
      ? (mouthLeftY! + mouthRightY!) / 2
      : mouthBottomY;

  FacePose toNormalizedPose(int imageWidth, int imageHeight) {
    final width = imageWidth.toDouble();
    final height = imageHeight.toDouble();
    FaceContourPoint norm(FaceContourPoint point) => FaceContourPoint(
      (point.x / width).clamp(0.0, 1.0),
      (point.y / height).clamp(0.0, 1.0),
    );
    List<FaceContourPoint> normList(List<FaceContourPoint> points) => [
      for (final point in points) norm(point),
    ];

    final eyeDistance = hasEyeLandmarks
        ? math.sqrt(
                math.pow(rightEyeX! - leftEyeX!, 2) +
                    math.pow(rightEyeY! - leftEyeY!, 2),
              ) /
              width
        : 0.0;
    final upperLipContour = [
      ...normList(upperLipTop),
      ...normList(lowerLipBottom).reversed,
    ];
    final lowerLipContour = [
      ...normList(upperLipBottom),
      ...normList(lowerLipTop).reversed,
    ];

    return FacePose(
      faceCenterX: faceCenterX / width,
      faceCenterY: faceCenterY / height,
      faceWidth: faceWidth / width,
      faceHeight: faceHeight / height,
      leftEyeX: leftEyeX == null ? null : (leftEyeX! / width).clamp(0.0, 1.0),
      leftEyeY: leftEyeY == null ? null : (leftEyeY! / height).clamp(0.0, 1.0),
      rightEyeX:
          rightEyeX == null ? null : (rightEyeX! / width).clamp(0.0, 1.0),
      rightEyeY:
          rightEyeY == null ? null : (rightEyeY! / height).clamp(0.0, 1.0),
      mouthLeftX:
          mouthLeftX == null ? null : (mouthLeftX! / width).clamp(0.0, 1.0),
      mouthLeftY:
          mouthLeftY == null ? null : (mouthLeftY! / height).clamp(0.0, 1.0),
      mouthRightX:
          mouthRightX == null ? null : (mouthRightX! / width).clamp(0.0, 1.0),
      mouthRightY:
          mouthRightY == null ? null : (mouthRightY! / height).clamp(0.0, 1.0),
      mouthX: mouthX == null ? null : (mouthX! / width).clamp(0.0, 1.0),
      mouthY: mouthY == null ? null : (mouthY! / height).clamp(0.0, 1.0),
      eyeDistance: eyeDistance,
      roll: roll,
      yaw: yaw,
      imageAspectRatio: width / height,
      leftEyeContour: normList(leftEyeContour),
      rightEyeContour: normList(rightEyeContour),
      upperLipContour: upperLipContour,
      lowerLipContour: lowerLipContour,
    );
  }
}

class _AlignmentTransform {
  const _AlignmentTransform({
    required this.anchorSrcX,
    required this.anchorSrcY,
    required this.anchorOutX,
    required this.anchorOutY,
    required this.cosTheta,
    required this.sinTheta,
    required this.mirrorSign,
    required this.scale,
  });

  final double anchorSrcX;
  final double anchorSrcY;
  final double anchorOutX;
  final double anchorOutY;
  // Forward rotation from mirrored source to output:
  // [cosTheta, -sinTheta; sinTheta, cosTheta] * scale.
  final double cosTheta;
  final double sinTheta;
  final double mirrorSign;
  final double scale;

  (double, double) forward(double sx, double sy) {
    final px = mirrorSign * (sx - anchorSrcX);
    final py = sy - anchorSrcY;
    final ox = anchorOutX + scale * (cosTheta * px - sinTheta * py);
    final oy = anchorOutY + scale * (sinTheta * px + cosTheta * py);
    return (ox, oy);
  }

  (double, double) inverse(double ox, double oy) {
    final dx = ox - anchorOutX;
    final dy = oy - anchorOutY;
    final invScale = 1.0 / scale;
    final px = (cosTheta * dx + sinTheta * dy) * invScale;
    final py = (-sinTheta * dx + cosTheta * dy) * invScale;
    return (anchorSrcX + mirrorSign * px, anchorSrcY + py);
  }
}

_ProcessedImage _processImage({
  required Uint8List bytes,
  required _RawFaceData rawFace,
  required FaceReference reference,
  required FaceAlignmentAlgorithm algorithm,
  required bool mirrorImage,
}) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException('Unsupported image format');
  final source = img.bakeOrientation(decoded);
  if (!rawFace.hasEyeLandmarks) throw FaceNotFoundException();

  final rawPose = rawFace.toNormalizedPose(source.width, source.height);
  final capturePose = FaceAlignmentService._canonicalizeImageOrder(
    mirrorImage ? FaceAlignmentService._mirrorPose(rawPose) : rawPose,
  );

  final transform = _solveAlignmentTransform(
    leftX: rawFace.leftEyeX!,
    leftY: rawFace.leftEyeY!,
    rightX: rawFace.rightEyeX!,
    rightY: rawFace.rightEyeY!,
    faceCenterX: rawFace.faceCenterX,
    faceCenterY: rawFace.faceCenterY,
    faceWidth: rawFace.faceWidth,
    faceHeight: rawFace.faceHeight,
    mouthX: rawFace.mouthX,
    mouthY: rawFace.mouthY,
    reference: reference,
    algorithm: algorithm,
    width: AppConstants.faceOutputWidth,
    height: AppConstants.faceOutputHeight,
    mirrorImage: mirrorImage,
  );

  final output = _warpImage(
    source,
    transform: transform,
    width: AppConstants.faceOutputWidth,
    height: AppConstants.faceOutputHeight,
    antiAliasDownscale: true,
  );

  final upperLipContour = [
    ...rawFace.upperLipTop,
    ...rawFace.lowerLipBottom.reversed,
  ];
  final lowerLipContour = [
    ...rawFace.upperLipBottom,
    ...rawFace.lowerLipTop.reversed,
  ];
  final alignedPose = _buildAlignedPose(
    transform: transform,
    faceCenterX: rawFace.faceCenterX,
    faceCenterY: rawFace.faceCenterY,
    faceWidth: rawFace.faceWidth,
    faceHeight: rawFace.faceHeight,
    leftEyeX: rawFace.leftEyeX!,
    leftEyeY: rawFace.leftEyeY!,
    rightEyeX: rawFace.rightEyeX!,
    rightEyeY: rawFace.rightEyeY!,
    mouthLeftX: rawFace.mouthLeftX,
    mouthLeftY: rawFace.mouthLeftY,
    mouthRightX: rawFace.mouthRightX,
    mouthRightY: rawFace.mouthRightY,
    mouthX: rawFace.mouthX,
    mouthY: rawFace.mouthY,
    yaw: rawFace.yaw,
    leftEyeContour: rawFace.leftEyeContour,
    rightEyeContour: rawFace.rightEyeContour,
    upperLipContour: upperLipContour,
    lowerLipContour: lowerLipContour,
    outputWidth: AppConstants.faceOutputWidth,
    outputHeight: AppConstants.faceOutputHeight,
    mirrorImage: mirrorImage,
  );

  return (
    bytes: Uint8List.fromList(
      img.encodeJpg(output, quality: AppConstants.faceJpegQuality),
    ),
    alignedPose: alignedPose,
    capturePose: capturePose,
  );
}

(int, int) _orientedImageSize(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException('Unsupported image format');
  final source = img.bakeOrientation(decoded);
  return (source.width, source.height);
}

/// Maps the eye pair (or face/mouth anchors depending on [algorithm]) to a
/// fixed canvas with one similarity transform. Out-of-image pixels stay black.
img.Image alignEyeAnchors(
  img.Image source, {
  required double leftX,
  required double leftY,
  required double rightX,
  required double rightY,
  double? faceCenterX,
  double? faceCenterY,
  double? faceWidth,
  double? faceHeight,
  double? mouthX,
  double? mouthY,
  FaceReference? reference,
  FaceAlignmentAlgorithm algorithm = FaceAlignmentAlgorithm.eyeAnchor,
  double initialEyeDistance = AppConstants.alignmentTargetEyeDistance,
  double initialEyeY = AppConstants.alignmentTargetEyeY,
  int width = AppConstants.faceOutputWidth,
  int height = AppConstants.faceOutputHeight,
  bool mirrorImage = false,
  bool antiAliasDownscale = false,
}) {
  final transform = _solveAlignmentTransform(
    leftX: leftX,
    leftY: leftY,
    rightX: rightX,
    rightY: rightY,
    faceCenterX: faceCenterX,
    faceCenterY: faceCenterY,
    faceWidth: faceWidth,
    faceHeight: faceHeight,
    mouthX: mouthX,
    mouthY: mouthY,
    reference: reference,
    algorithm: algorithm,
    initialEyeDistance: initialEyeDistance,
    initialEyeY: initialEyeY,
    width: width,
    height: height,
    mirrorImage: mirrorImage,
  );
  return _warpImage(
    source,
    transform: transform,
    width: width,
    height: height,
    antiAliasDownscale: antiAliasDownscale,
  );
}

_AlignmentTransform _solveAlignmentTransform({
  required double leftX,
  required double leftY,
  required double rightX,
  required double rightY,
  double? faceCenterX,
  double? faceCenterY,
  double? faceWidth,
  double? faceHeight,
  double? mouthX,
  double? mouthY,
  FaceReference? reference,
  FaceAlignmentAlgorithm algorithm = FaceAlignmentAlgorithm.eyeAnchor,
  double initialEyeDistance = AppConstants.alignmentTargetEyeDistance,
  double initialEyeY = AppConstants.alignmentTargetEyeY,
  int width = AppConstants.faceOutputWidth,
  int height = AppConstants.faceOutputHeight,
  bool mirrorImage = false,
}) {
  final m = mirrorImage ? -1.0 : 1.0;
  // Order the two eyes so screenLeft is to the left of screenRight after
  // applying horizontal mirroring.
  var screenLeftX = leftX;
  var screenLeftY = leftY;
  var screenRightX = rightX;
  var screenRightY = rightY;
  if (m * screenLeftX > m * screenRightX) {
    (screenLeftX, screenRightX) = (screenRightX, screenLeftX);
    (screenLeftY, screenRightY) = (screenRightY, screenLeftY);
  }

  final dx = m * (screenRightX - screenLeftX);
  final dy = screenRightY - screenLeftY;
  final distance = math.sqrt(dx * dx + dy * dy);
  if (!distance.isFinite || distance <= 0) throw FaceNotFoundException();

  final cosTheta = dx / distance;
  final sinTheta = dy / distance;
  final eyeCenterX = (screenLeftX + screenRightX) / 2;
  final eyeCenterY = (screenLeftY + screenRightY) / 2;

  final double targetDistance;
  if (algorithm == FaceAlignmentAlgorithm.eyeDistance || reference == null) {
    targetDistance = width * initialEyeDistance;
  } else {
    final refDx = (reference.rightEyeX - reference.leftEyeX) * width;
    final refDy = (reference.rightEyeY - reference.leftEyeY) * height;
    targetDistance = math.sqrt(refDx * refDx + refDy * refDy);
  }
  if (!targetDistance.isFinite || targetDistance <= 0) {
    throw FaceNotFoundException();
  }

  final targetX =
      width *
      (reference == null
          ? AppConstants.alignmentTargetFaceCenterX
          : (reference.leftEyeX + reference.rightEyeX) / 2);
  final targetY =
      height *
      (reference == null
          ? initialEyeY
          : (reference.leftEyeY + reference.rightEyeY) / 2);

  final eyeScale = targetDistance / distance;
  final canUseCanonicalBox = reference == null || reference.isCanonical;
  final hasBoxSize =
      faceWidth != null &&
      faceHeight != null &&
      faceWidth.isFinite &&
      faceHeight.isFinite &&
      faceWidth > 0 &&
      faceHeight > 0;
  final hasBoxCenter =
      faceCenterX != null &&
      faceCenterY != null &&
      faceCenterX.isFinite &&
      faceCenterY.isFinite;

  if (algorithm == FaceAlignmentAlgorithm.eyeMouth &&
      mouthX != null &&
      mouthY != null &&
      mouthX.isFinite &&
      mouthY.isFinite) {
    final effRef = reference ?? const FaceReference.generic();
    var refLeftX = effRef.leftEyeX * width;
    var refLeftY = effRef.leftEyeY * height;
    var refRightX = effRef.rightEyeX * width;
    var refRightY = effRef.rightEyeY * height;
    if (refLeftX > refRightX) {
      (refLeftX, refRightX) = (refRightX, refLeftX);
      (refLeftY, refRightY) = (refRightY, refLeftY);
    }
    final refMouthX = effRef.mouthX * width;
    final refMouthY = effRef.mouthY * height;

    final p1x = m * screenLeftX;
    final p1y = screenLeftY;
    final p2x = m * screenRightX;
    final p2y = screenRightY;
    final p3x = m * mouthX;
    final p3y = mouthY;

    final pMeanX = (p1x + p2x + p3x) / 3;
    final pMeanY = (p1y + p2y + p3y) / 3;
    final qMeanX = (refLeftX + refRightX + refMouthX) / 3;
    final qMeanY = (refLeftY + refRightY + refMouthY) / 3;

    final dp = <(double, double)>[
      (p1x - pMeanX, p1y - pMeanY),
      (p2x - pMeanX, p2y - pMeanY),
      (p3x - pMeanX, p3y - pMeanY),
    ];
    final dq = <(double, double)>[
      (refLeftX - qMeanX, refLeftY - qMeanY),
      (refRightX - qMeanX, refRightY - qMeanY),
      (refMouthX - qMeanX, refMouthY - qMeanY),
    ];

    var denom = 0.0;
    var sumCos = 0.0;
    var sumSin = 0.0;
    for (var i = 0; i < 3; i++) {
      final (px, py) = dp[i];
      final (qx, qy) = dq[i];
      denom += px * px + py * py;
      sumCos += px * qx + py * qy;
      sumSin += px * qy - py * qx;
    }
    if (denom > 0) {
      final sCos = sumCos / denom;
      final sSin = sumSin / denom;
      final scale = math.sqrt(sCos * sCos + sSin * sSin);
      if (scale.isFinite && scale > 0) {
        return _AlignmentTransform(
          anchorSrcX: m * pMeanX,
          anchorSrcY: pMeanY,
          anchorOutX: qMeanX,
          anchorOutY: qMeanY,
          cosTheta: sCos / scale,
          sinTheta: sSin / scale,
          mirrorSign: m,
          scale: scale,
        );
      }
    }
  }

  final double scale;
  final double centerPull;
  switch (algorithm) {
    case FaceAlignmentAlgorithm.eyeAnchor:
    case FaceAlignmentAlgorithm.eyeDistance:
      scale = eyeScale;
      centerPull = 0.0;
    case FaceAlignmentAlgorithm.eyeMouth:
      // Fallback when mouth landmark is unavailable.
      scale = eyeScale;
      centerPull = 0.0;
    case FaceAlignmentAlgorithm.eyeHeadSize:
      scale = _blendedScale(
        eyeScale: eyeScale,
        eyeWeight: 3.0,
        faceWidth: hasBoxSize ? faceWidth : null,
        faceHeight: hasBoxSize ? faceHeight : null,
        faceWeight: canUseCanonicalBox ? 1.0 : 0.0,
        reference: reference,
        width: width,
        height: height,
      );
      centerPull = 0.0;
    case FaceAlignmentAlgorithm.balanced:
      scale = _blendedScale(
        eyeScale: eyeScale,
        eyeWeight: 4.0,
        faceWidth: hasBoxSize ? faceWidth : null,
        faceHeight: hasBoxSize ? faceHeight : null,
        faceWeight: canUseCanonicalBox ? 1.0 : 0.0,
        reference: reference,
        width: width,
        height: height,
      );
      centerPull = reference != null && reference.isCanonical ? 0.2 : 0.0;
    case FaceAlignmentAlgorithm.faceBox:
      if (hasBoxSize && hasBoxCenter && canUseCanonicalBox) {
        final effRef = reference ?? const FaceReference.generic();
        final sW = (width * effRef.faceWidth) / faceWidth;
        final sH = (height * effRef.faceHeight) / faceHeight;
        scale = math.sqrt(sW * sH);
        centerPull = 1.0;
      } else {
        scale = eyeScale;
        centerPull = 0.0;
      }
  }

  if (!scale.isFinite || scale <= 0) throw FaceNotFoundException();

  var alignedTargetX = targetX;
  var alignedTargetY = targetY;
  if (centerPull > 0 && hasBoxCenter) {
    final effRef = reference ?? const FaceReference.generic();
    final faceOffsetX = m * (faceCenterX - eyeCenterX);
    final faceOffsetY = faceCenterY - eyeCenterY;
    final outputOffsetX = (cosTheta * faceOffsetX + sinTheta * faceOffsetY) * scale;
    final outputOffsetY =
        (-sinTheta * faceOffsetX + cosTheta * faceOffsetY) * scale;
    final expectedFaceX = width * effRef.faceCenterX;
    final expectedFaceY = height * effRef.faceCenterY;
    alignedTargetX += (expectedFaceX - targetX - outputOffsetX) * centerPull;
    alignedTargetY += (expectedFaceY - targetY - outputOffsetY) * centerPull;
  }

  // Forward matrix rotates source eye vector (cosTheta, sinTheta) to horizontal
  // output axis (1, 0): R(-theta) = [cosTheta, sinTheta; -sinTheta, cosTheta].
  return _AlignmentTransform(
    anchorSrcX: eyeCenterX,
    anchorSrcY: eyeCenterY,
    anchorOutX: alignedTargetX,
    anchorOutY: alignedTargetY,
    cosTheta: cosTheta,
    sinTheta: -sinTheta,
    mirrorSign: m,
    scale: scale,
  );
}

double _blendedScale({
  required double eyeScale,
  required double eyeWeight,
  required double? faceWidth,
  required double? faceHeight,
  required double faceWeight,
  required FaceReference? reference,
  required int width,
  required int height,
}) {
  final estimates = <(double, double)>[(eyeScale, eyeWeight)];
  if (faceWeight > 0) {
    final effRef = reference ?? const FaceReference.generic();
    if (faceWidth != null && faceWidth > 0) {
      final targetW = width * effRef.faceWidth;
      if (targetW > 0 && targetW.isFinite) {
        estimates.add((targetW / faceWidth, faceWeight));
      }
    }
    if (faceHeight != null && faceHeight > 0) {
      final targetH = height * effRef.faceHeight;
      if (targetH > 0 && targetH.isFinite) {
        estimates.add((targetH / faceHeight, faceWeight));
      }
    }
  }
  var weightedLog = 0.0;
  var totalWeight = 0.0;
  for (final (estimate, weight) in estimates) {
    if (estimate.isFinite && estimate > 0) {
      weightedLog += math.log(estimate) * weight;
      totalWeight += weight;
    }
  }
  return math.exp(weightedLog / totalWeight);
}

img.Image _warpImage(
  img.Image source, {
  required _AlignmentTransform transform,
  required int width,
  required int height,
  bool antiAliasDownscale = false,
}) {
  var workingSource = source;
  var coordScaleX = 1.0;
  var coordScaleY = 1.0;
  if (antiAliasDownscale &&
      transform.scale < 0.6 &&
      source.width > 2 &&
      source.height > 2) {
    final preScale = (transform.scale * 2.0).clamp(0.1, 1.0);
    final resizedWidth = math.max(1, (source.width * preScale).round());
    final resizedHeight = math.max(1, (source.height * preScale).round());
    if (resizedWidth < source.width || resizedHeight < source.height) {
      workingSource = img.copyResize(
        source,
        width: resizedWidth,
        height: resizedHeight,
        interpolation: img.Interpolation.average,
      );
      coordScaleX = workingSource.width / source.width;
      coordScaleY = workingSource.height / source.height;
    }
  }

  final output = img.Image(width: width, height: height);
  final maxSrcX = workingSource.width - 1.0;
  final maxSrcY = workingSource.height - 1.0;
  const snapEpsilon = 1e-6;

  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final (sx, sy) = transform.inverse(x.toDouble(), y.toDouble());
      var wx = sx * coordScaleX;
      var wy = sy * coordScaleY;
      if (wx >= -snapEpsilon &&
          wy >= -snapEpsilon &&
          wx <= maxSrcX + snapEpsilon &&
          wy <= maxSrcY + snapEpsilon) {
        if (wx < 0) wx = 0;
        if (wy < 0) wy = 0;
        if (wx > maxSrcX) wx = maxSrcX;
        if (wy > maxSrcY) wy = maxSrcY;
        final roundedX = wx.roundToDouble();
        final roundedY = wy.roundToDouble();
        if ((wx - roundedX).abs() < snapEpsilon) wx = roundedX;
        if ((wy - roundedY).abs() < snapEpsilon) wy = roundedY;
        if (wx >= maxSrcX || wy >= maxSrcY) {
          final x0 = wx.floor().clamp(0, workingSource.width - 1);
          final y0 = wy.floor().clamp(0, workingSource.height - 1);
          if (wx >= maxSrcX && wy >= maxSrcY) {
            output.setPixel(x, y, workingSource.getPixel(x0, y0));
          } else {
            final x1 = math.min(x0 + 1, workingSource.width - 1);
            final y1 = math.min(y0 + 1, workingSource.height - 1);
            final fx = wx - x0;
            final fy = wy - y0;
            final p00 = workingSource.getPixel(x0, y0);
            final p10 = workingSource.getPixel(x1, y0);
            final p01 = workingSource.getPixel(x0, y1);
            final p11 = workingSource.getPixel(x1, y1);
            final r =
                ((p00.r * (1 - fx) + p10.r * fx) * (1 - fy) +
                        (p01.r * (1 - fx) + p11.r * fx) * fy)
                    .round();
            final g =
                ((p00.g * (1 - fx) + p10.g * fx) * (1 - fy) +
                        (p01.g * (1 - fx) + p11.g * fx) * fy)
                    .round();
            final b =
                ((p00.b * (1 - fx) + p10.b * fx) * (1 - fy) +
                        (p01.b * (1 - fx) + p11.b * fx) * fy)
                    .round();
            output.setPixelRgb(x, y, r, g, b);
          }
        } else {
          output.setPixel(
            x,
            y,
            workingSource.getPixelInterpolate(
              wx,
              wy,
              interpolation: img.Interpolation.linear,
            ),
          );
        }
      }
    }
  }
  return output;
}

FacePose _buildAlignedPose({
  required _AlignmentTransform transform,
  required double faceCenterX,
  required double faceCenterY,
  required double faceWidth,
  required double faceHeight,
  required double leftEyeX,
  required double leftEyeY,
  required double rightEyeX,
  required double rightEyeY,
  double? mouthLeftX,
  double? mouthLeftY,
  double? mouthRightX,
  double? mouthRightY,
  double? mouthX,
  double? mouthY,
  required double yaw,
  required List<FaceContourPoint> leftEyeContour,
  required List<FaceContourPoint> rightEyeContour,
  required List<FaceContourPoint> upperLipContour,
  required List<FaceContourPoint> lowerLipContour,
  required int outputWidth,
  required int outputHeight,
  required bool mirrorImage,
}) {
  final outW = outputWidth.toDouble();
  final outH = outputHeight.toDouble();

  (double, double) mapNorm(double sx, double sy) {
    final (ox, oy) = transform.forward(sx, sy);
    return ((ox / outW).clamp(0.0, 1.0), (oy / outH).clamp(0.0, 1.0));
  }

  List<FaceContourPoint> mapContour(List<FaceContourPoint> points) => [
    for (final point in points)
      () {
        final (nx, ny) = mapNorm(point.x, point.y);
        return FaceContourPoint(nx, ny);
      }(),
  ];

  final (outCenterX, outCenterY) = mapNorm(faceCenterX, faceCenterY);
  final outLeftEyePx = transform.forward(leftEyeX, leftEyeY);
  final outRightEyePx = transform.forward(rightEyeX, rightEyeY);
  final outLeftEye = (
    (outLeftEyePx.$1 / outW).clamp(0.0, 1.0),
    (outLeftEyePx.$2 / outH).clamp(0.0, 1.0),
  );
  final outRightEye = (
    (outRightEyePx.$1 / outW).clamp(0.0, 1.0),
    (outRightEyePx.$2 / outH).clamp(0.0, 1.0),
  );

  final outMouthLeft = mouthLeftX != null && mouthLeftY != null
      ? mapNorm(mouthLeftX, mouthLeftY)
      : null;
  final outMouthRight = mouthRightX != null && mouthRightY != null
      ? mapNorm(mouthRightX, mouthRightY)
      : null;
  final outMouth = mouthX != null && mouthY != null
      ? mapNorm(mouthX, mouthY)
      : null;

  final eyeDistance =
      math.sqrt(
        math.pow(outRightEyePx.$1 - outLeftEyePx.$1, 2) +
            math.pow(outRightEyePx.$2 - outLeftEyePx.$2, 2),
      ) /
      outW;

  final screenLeftPx = outLeftEyePx.$1 <= outRightEyePx.$1
      ? outLeftEyePx
      : outRightEyePx;
  final screenRightPx = outLeftEyePx.$1 <= outRightEyePx.$1
      ? outRightEyePx
      : outLeftEyePx;
  final rawOutRoll =
      -math.atan2(
        screenRightPx.$2 - screenLeftPx.$2,
        screenRightPx.$1 - screenLeftPx.$1,
      ) *
      180 /
      math.pi;
  final outRoll = rawOutRoll.abs() < 1e-4 ? 0.0 : rawOutRoll;

  final pose = FacePose(
    faceCenterX: outCenterX,
    faceCenterY: outCenterY,
    faceWidth: (faceWidth * transform.scale / outW).clamp(0.0, 1.0),
    faceHeight: (faceHeight * transform.scale / outH).clamp(0.0, 1.0),
    leftEyeX: outLeftEye.$1,
    leftEyeY: outLeftEye.$2,
    rightEyeX: outRightEye.$1,
    rightEyeY: outRightEye.$2,
    mouthLeftX: outMouthLeft?.$1,
    mouthLeftY: outMouthLeft?.$2,
    mouthRightX: outMouthRight?.$1,
    mouthRightY: outMouthRight?.$2,
    mouthX: outMouth?.$1,
    mouthY: outMouth?.$2,
    eyeDistance: eyeDistance,
    roll: outRoll,
    yaw: mirrorImage ? -yaw : yaw,
    imageAspectRatio: outW / outH,
    leftEyeContour: mapContour(leftEyeContour),
    rightEyeContour: mapContour(rightEyeContour),
    upperLipContour: mapContour(
      mirrorImage ? upperLipContour.reversed.toList() : upperLipContour,
    ),
    lowerLipContour: mapContour(
      mirrorImage ? lowerLipContour.reversed.toList() : lowerLipContour,
    ),
  );
  return FaceAlignmentService._canonicalizeImageOrder(pose);
}

Uint8List _centerCropImage(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException('Unsupported image format');
  final image = img.bakeOrientation(decoded);
  const targetRatio =
      AppConstants.faceOutputWidth / AppConstants.faceOutputHeight;
  final cropWidth = math.min(
    image.width.toDouble(),
    image.height * targetRatio,
  );
  final cropHeight = cropWidth / targetRatio;
  final cropped = img.copyCrop(
    image,
    x: ((image.width - cropWidth) / 2).round(),
    y: ((image.height - cropHeight) / 2).round(),
    width: cropWidth.round(),
    height: cropHeight.round(),
  );
  return Uint8List.fromList(
    img.encodeJpg(cropped, quality: AppConstants.faceJpegQuality),
  );
}
