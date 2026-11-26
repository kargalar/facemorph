import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:phototimelapse/config/app_constants.dart';
import 'package:phototimelapse/data/services/face_alignment_service.dart';

void main() {
  const target = FaceReference.generic();

  test('single pass fixes tilted eyes for normal and mirrored photos', () {
    for (final mirrored in [false, true]) {
      final source = img.Image(width: 100, height: 125);
      source.setPixelRgb(20, 30, 255, 0, 0);
      source.setPixelRgb(60, 50, 0, 255, 0);
      final aligned = alignEyeAnchors(
        source,
        leftX: 20,
        leftY: 30,
        rightX: 60,
        rightY: 50,
        width: 100,
        height: 100,
        mirrorImage: mirrored,
      );
      expect(aligned.getPixel(mirrored ? 58 : 42, 38).r, 255);
      expect(aligned.getPixel(mirrored ? 42 : 58, 38).g, 255);
      final repeated = alignEyeAnchors(
        aligned,
        leftX: 42,
        leftY: 38,
        rightX: 58,
        rightY: 38,
        width: 100,
        height: 100,
      );
      expect(repeated.getPixel(mirrored ? 58 : 42, 38).r, 255);
      expect(repeated.getPixel(mirrored ? 42 : 58, 38).g, 255);
    }
  });

  test('eye transform preserves anchors, scale and padding near an edge', () {
    for (final offset in [0, 20]) {
      final source = img.Image(width: 100, height: 100);
      img.fill(source, color: img.ColorRgb8(255, 255, 255));
      source.setPixelRgb(2 + offset, 5 + offset, 255, 0, 0);
      source.setPixelRgb(22 + offset, 15 + offset, 0, 255, 0);
      final aligned = alignEyeAnchors(
        source,
        leftX: (2 + offset).toDouble(),
        leftY: (5 + offset).toDouble(),
        rightX: (22 + offset).toDouble(),
        rightY: (15 + offset).toDouble(),
        reference: target,
        width: 100,
        height: 100,
      );
      expect(aligned.getPixel(42, 38).r, 255);
      expect(aligned.getPixel(42, 38).g, 0);
      expect(aligned.getPixel(58, 38).g, 255);
      expect(aligned.getPixel(58, 38).r, 0);
      expect(aligned.getPixel(0, 0).r, 0);
    }
  });

  test('different positions and eye distances share exact output anchors', () {
    for (final (leftX, rightX, eyeY) in [
      (20, 40, 25),
      (34, 66, 40),
      (15, 95, 70),
    ]) {
      final source = img.Image(width: 120, height: 120);
      source.setPixelRgb(leftX, eyeY, 255, 0, 0);
      source.setPixelRgb(rightX, eyeY, 0, 255, 0);
      final aligned = alignEyeAnchors(
        source,
        leftX: leftX.toDouble(),
        leftY: eyeY.toDouble(),
        rightX: rightX.toDouble(),
        rightY: eyeY.toDouble(),
        width: 100,
        height: 100,
      );

      expect(aligned.getPixel(42, 38).r, 255);
      expect(aligned.getPixel(58, 38).g, 255);
    }
  });

  test('alignment trial exposes six strategies', () {
    expect(FaceAlignmentAlgorithm.values, hasLength(6));
  });

  test('a pose matching the target is ready at one hundred percent', () {
    final feedback = FaceAlignmentService.calculateFeedback(
      _poseFrom(target),
      target,
    );

    expect(feedback.score, 100);
    expect(feedback.issue, FaceAlignmentIssue.ready);
  });

  test('horizontal feedback tells the user which way to move', () {
    final feedback = FaceAlignmentService.calculateFeedback(
      _poseFrom(target, faceCenterX: 0.60),
      target,
    );

    expect(feedback.issue, FaceAlignmentIssue.moveLeft);
  });

  test(
    'the first reference score ignores personal eye and mouth positions',
    () {
      final pose = _poseFrom(
        target,
        leftEyeX: 0.18,
        rightEyeX: 0.28,
        mouthX: 0.82,
        mouthY: 0.85,
        eyeDistance: 0.1,
      );

      final feedback = FaceAlignmentService.calculateFeedback(
        pose,
        target,
        compareFacialFeatures: false,
      );

      expect(feedback.score, 100);
      expect(feedback.issue, FaceAlignmentIssue.ready);
    },
  );

  test('a missing face produces a zero score', () {
    final feedback = FaceAlignmentService.calculateFeedback(null, target);

    expect(feedback.score, 0);
    expect(feedback.issue, FaceAlignmentIssue.noFace);
  });

  test('a face without landmarks gives a useful non-ready instruction', () {
    final pose = FacePose(
      faceCenterX: target.faceCenterX,
      faceCenterY: target.faceCenterY,
      faceWidth: target.faceWidth,
      faceHeight: target.faceHeight,
      leftEyeX: null,
      leftEyeY: null,
      rightEyeX: null,
      rightEyeY: null,
      mouthLeftX: null,
      mouthLeftY: null,
      mouthRightX: null,
      mouthRightY: null,
      mouthX: null,
      mouthY: null,
      eyeDistance: 0,
      roll: target.roll,
      yaw: target.yaw,
    );

    final feedback = FaceAlignmentService.calculateFeedback(pose, target);

    expect(feedback.score, lessThan(AppConstants.alignmentReadyScore));
    expect(feedback.issue, FaceAlignmentIssue.faceCamera);
  });

  test('a complete face with normal camera jitter keeps a high score', () {
    final feedback = FaceAlignmentService.calculateFeedback(
      _poseFrom(
        target,
        faceCenterX: target.faceCenterX + 0.04,
        faceCenterY: target.faceCenterY + 0.04,
        faceWidth: target.faceWidth,
        faceHeight: target.faceHeight - 0.04,
        roll: 4,
        yaw: 7,
      ),
      target,
      compareFacialFeatures: false,
    );

    expect(feedback.score, greaterThan(85));
    expect(feedback.issue, FaceAlignmentIssue.ready);
  });

  test(
    'eyeAnchor locks eye pixels across 9:16, 3:4, and expression changes',
    () {
      // 9:16 portrait source with different face box height/center (e.g. smile)
      for (final (srcW, srcH, faceH, faceCenterY) in [
        (180, 320, 72.0, 148.0),
        (180, 320, 88.0, 158.0),
        (240, 320, 96.0, 140.0),
      ]) {
        final source = img.Image(width: srcW, height: srcH);
        final lx = (srcW * 0.42).round();
        final rx = (srcW * 0.58).round();
        final ey = (srcH * 0.42).round();
        source.setPixelRgb(lx, ey, 255, 0, 0);
        source.setPixelRgb(rx, ey, 0, 255, 0);
        final aligned = alignEyeAnchors(
          source,
          leftX: lx.toDouble(),
          leftY: ey.toDouble(),
          rightX: rx.toDouble(),
          rightY: ey.toDouble(),
          faceCenterX: srcW / 2,
          faceCenterY: faceCenterY,
          faceWidth: srcW * 0.45,
          faceHeight: faceH,
          reference: target,
          algorithm: FaceAlignmentAlgorithm.eyeAnchor,
          width: 100,
          height: 100,
        );
        expect(aligned.getPixel(42, 38).r, 255);
        expect(aligned.getPixel(58, 38).g, 255);
      }
    },
  );

  test('all six alignment algorithms run and respect strategy semantics', () {
    for (final algorithm in FaceAlignmentAlgorithm.values) {
      final source = img.Image(width: 120, height: 150);
      source.setPixelRgb(40, 50, 255, 0, 0);
      source.setPixelRgb(80, 50, 0, 255, 0);
      source.setPixelRgb(60, 84, 0, 0, 255);
      final aligned = alignEyeAnchors(
        source,
        leftX: 40,
        leftY: 50,
        rightX: 80,
        rightY: 50,
        mouthX: 60,
        mouthY: 84,
        faceCenterX: 60,
        faceCenterY: 66,
        faceWidth: 88,
        faceHeight: 100,
        reference: target,
        algorithm: algorithm,
        width: 100,
        height: 125,
      );
      expect(aligned.width, 100);
      expect(aligned.height, 125);
    }

    // eyeMouth 3-point Procrustes matches exact canonical triangle on 200x250.
    // Canonical target on 200x250: leftEye=(84, 95), rightEye=(116, 95), mouth=(100, 130).
    final mouthSource = img.Image(width: 240, height: 300);
    mouthSource.setPixelRgb(40, 50, 255, 0, 0);
    mouthSource.setPixelRgb(104, 50, 0, 255, 0);
    mouthSource.setPixelRgb(72, 120, 0, 0, 255);
    final eyeMouthAligned = alignEyeAnchors(
      mouthSource,
      leftX: 40,
      leftY: 50,
      rightX: 104,
      rightY: 50,
      mouthX: 72,
      mouthY: 120,
      reference: target,
      algorithm: FaceAlignmentAlgorithm.eyeMouth,
      width: 200,
      height: 250,
    );
    expect(eyeMouthAligned.getPixel(84, 95).r, greaterThan(250));
    expect(eyeMouthAligned.getPixel(116, 95).g, greaterThan(250));
    expect(eyeMouthAligned.getPixel(100, 130).b, greaterThan(250));

    // faceBox centers the face box on reference.faceCenterX/Y.
    final boxSource = img.Image(width: 200, height: 250);
    boxSource.setPixelRgb(90, 120, 12, 34, 56);
    final boxAligned = alignEyeAnchors(
      boxSource,
      leftX: 74,
      leftY: 100,
      rightX: 106,
      rightY: 100,
      faceCenterX: 90,
      faceCenterY: 120,
      faceWidth: 88,
      faceHeight: 100,
      reference: target,
      algorithm: FaceAlignmentAlgorithm.faceBox,
      width: 100,
      height: 125,
    );
    final centerPx = boxAligned.getPixel(50, (125 * target.faceCenterY).round());
    expect(centerPx.r, 12);
    expect(centerPx.g, 34);
    expect(centerPx.b, 56);
  });

  test('identity transform preserves right and bottom boundary pixels', () {
    final source = img.Image(width: 100, height: 100);
    source.setPixelRgb(99, 99, 123, 210, 45);
    final aligned = alignEyeAnchors(
      source,
      leftX: 42,
      leftY: 38,
      rightX: 58,
      rightY: 38,
      algorithm: FaceAlignmentAlgorithm.eyeAnchor,
      width: 100,
      height: 100,
    );
    final corner = aligned.getPixel(99, 99);
    expect(corner.r, 123);
    expect(corner.g, 210);
    expect(corner.b, 45);
  });

  test('antiAliasDownscale handles high-resolution downsampling cleanly', () {
    final source = img.Image(width: 800, height: 1000);
    img.fill(source, color: img.ColorRgb8(20, 30, 40));
    img.fillCircle(
      source,
      x: 320,
      y: 380,
      radius: 16,
      color: img.ColorRgb8(255, 0, 0),
    );
    img.fillCircle(
      source,
      x: 480,
      y: 380,
      radius: 16,
      color: img.ColorRgb8(0, 255, 0),
    );
    final aligned = alignEyeAnchors(
      source,
      leftX: 320,
      leftY: 380,
      rightX: 480,
      rightY: 380,
      reference: target,
      algorithm: FaceAlignmentAlgorithm.eyeAnchor,
      width: 100,
      height: 125,
      antiAliasDownscale: true,
    );
    expect(aligned.getPixel(42, 48).r, greaterThan(200));
    expect(aligned.getPixel(58, 48).g, greaterThan(200));
  });

  test('projectToAspectRatio fits canonical target across aspect ratios', () {
    for (final aspect in [9 / 16, 3 / 4, 4 / 3]) {
      final projected = target.projectToAspectRatio(aspect);
      expect(projected.aspectRatio, closeTo(aspect, 1e-4));
      final pose = _poseFrom(projected);
      final feedback = FaceAlignmentService.calculateFeedback(pose, target);
      expect(feedback.score, 100);
      expect(feedback.issue, FaceAlignmentIssue.ready);
      // Isotropic check: pixel eye-to-mouth vertical gap / pixel eye distance
      // must match the canonical 4:5 ratio regardless of container aspect.
      final canonicalRatio =
          ((target.mouthY - target.leftEyeY) / AppConstants.faceOutputAspectRatio) /
          target.eyeDistance;
      final projectedRatio =
          ((projected.mouthY - projected.leftEyeY) / aspect) /
          projected.eyeDistance;
      expect(projectedRatio, closeTo(canonicalRatio, 1e-6));
    }
  });

  test('yaw and roll feedback directions match mirrored preview', () {
    expect(
      FaceAlignmentService.calculateFeedback(
        _poseFrom(target, yaw: 15),
        target,
      ).issue,
      FaceAlignmentIssue.turnLeft,
    );
    expect(
      FaceAlignmentService.calculateFeedback(
        _poseFrom(target, yaw: -15),
        target,
      ).issue,
      FaceAlignmentIssue.turnRight,
    );
    expect(
      FaceAlignmentService.calculateFeedback(
        _poseFrom(target, roll: 10),
        target,
      ).issue,
      FaceAlignmentIssue.rotateRight,
    );
    expect(
      FaceAlignmentService.calculateFeedback(
        _poseFrom(target, roll: -10),
        target,
      ).issue,
      FaceAlignmentIssue.rotateLeft,
    );
  });

  test('FaceReference JSON preserves canonical flags and defaults legacy v1', () {
    final json = target.toJson();
    final roundTripped = FaceReference.fromJson(json);
    expect(roundTripped.aspectRatio, AppConstants.faceOutputAspectRatio);
    expect(roundTripped.isCanonical, isTrue);

    final legacyJson = Map<String, dynamic>.from(json)
      ..remove('aspectRatio')
      ..remove('isCanonical');
    final legacy = FaceReference.fromJson(legacyJson);
    expect(legacy.aspectRatio, AppConstants.faceOutputAspectRatio);
    expect(legacy.isCanonical, isFalse);
  });

  test('transformPose maps tilted off-center 9:16 face to canonical 4:5', () {
    final pose = FaceAlignmentService.transformPose(
      faceCenterX: 600,
      faceCenterY: 960,
      faceWidth: 500,
      faceHeight: 540,
      leftEyeX: 700,
      leftEyeY: 820,
      rightEyeX: 460,
      rightEyeY: 780,
      mouthX: 570,
      mouthY: 1020,
      roll: 9.46,
      yaw: 4.0,
      reference: target,
      algorithm: FaceAlignmentAlgorithm.eyeAnchor,
      mirrorImage: true,
    );
    expect(pose.imageAspectRatio, closeTo(AppConstants.faceOutputAspectRatio, 1e-6));
    expect(pose.roll, 0.0);
    expect(pose.yaw, -4.0);
    expect(pose.leftEyeX, closeTo(0.42, 1e-4));
    expect(pose.leftEyeY, closeTo(0.38, 1e-4));
    expect(pose.rightEyeX, closeTo(0.58, 1e-4));
    expect(pose.rightEyeY, closeTo(0.38, 1e-4));
    expect(pose.eyeDistance, closeTo(0.16, 1e-4));
  });

  test('packYuv420ToNv21 packs padded YUV420 planes into contiguous NV21', () {
    // 4x2 YUV420 image with row padding and pixel stride 2 on UV.
    final yBytes = Uint8List.fromList([
      1, 2, 3, 4, 99, 99, // row 0 (stride 6)
      5, 6, 7, 8, 99, 99, // row 1 (stride 6)
    ]);
    final uBytes = Uint8List.fromList([10, 88, 20, 88]); // uvWidth=2, stride=2
    final vBytes = Uint8List.fromList([30, 77, 40, 77]); // uvWidth=2, stride=2
    final nv21 = FaceAlignmentService.packYuv420ToNv21(
      width: 4,
      height: 2,
      yBytes: yBytes,
      yRowStride: 6,
      uBytes: uBytes,
      uRowStride: 4,
      uPixelStride: 2,
      vBytes: vBytes,
      vRowStride: 4,
      vPixelStride: 2,
    );
    expect(nv21, [1, 2, 3, 4, 5, 6, 7, 8, 30, 10, 40, 20]);
  });
}

FacePose _poseFrom(
  FaceReference target, {
  double? faceCenterX,
  double? faceCenterY,
  double? faceWidth,
  double? faceHeight,
  double? leftEyeX,
  double? rightEyeX,
  double? mouthX,
  double? mouthY,
  double? eyeDistance,
  double? roll,
  double? yaw,
}) => FacePose(
  faceCenterX: faceCenterX ?? target.faceCenterX,
  faceCenterY: faceCenterY ?? target.faceCenterY,
  faceWidth: faceWidth ?? target.faceWidth,
  faceHeight: faceHeight ?? target.faceHeight,
  leftEyeX: leftEyeX ?? target.leftEyeX,
  leftEyeY: target.leftEyeY,
  rightEyeX: rightEyeX ?? target.rightEyeX,
  rightEyeY: target.rightEyeY,
  mouthLeftX: target.mouthLeftX,
  mouthLeftY: target.mouthLeftY,
  mouthRightX: target.mouthRightX,
  mouthRightY: target.mouthRightY,
  mouthX: mouthX ?? target.mouthX,
  mouthY: mouthY ?? target.mouthY,
  eyeDistance: eyeDistance ?? target.eyeDistance,
  roll: roll ?? target.roll,
  yaw: yaw ?? target.yaw,
  imageAspectRatio: target.aspectRatio,
);
