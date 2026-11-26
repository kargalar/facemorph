import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart' as auth;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:phototimelapse/config/app_constants.dart';
import 'package:phototimelapse/core/l10n/app_strings.dart';
import 'package:phototimelapse/data/repositories/app_repository.dart';
import 'package:phototimelapse/data/services/face_alignment_service.dart';
import 'package:phototimelapse/data/services/notification_service.dart';
import 'package:phototimelapse/data/services/photo_cache_service.dart';
import 'package:phototimelapse/data/services/theme_service.dart';
import 'package:phototimelapse/domain/models/app_user.dart';
import 'package:phototimelapse/domain/models/daily_photo.dart';
import 'package:phototimelapse/domain/models/public_user.dart';
import 'package:phototimelapse/ui/app/app_view_model.dart';
import 'package:phototimelapse/ui/features/settings/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tempDir;
  late Uint8List originalJpeg;
  late Uint8List realignedJpeg1;
  late Uint8List realignedJpeg2;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('facemorph_realign_test_');
    originalJpeg = _makeJpeg(10, 20, 30);
    realignedJpeg1 = _makeJpeg(200, 10, 10);
    realignedJpeg2 = _makeJpeg(10, 220, 10);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {
        // Ignore transient Windows file locks during test teardown.
      }
    }
  });

  test(
    'online realignAllPhotos aligns oldest-to-newest, uploads, replaces cache, and updates reference',
    () async {
      final preferences = await SharedPreferences.getInstance();
      final cache = PhotoCacheService(
        rootDirectory: () async => tempDir,
        clientFactory: () =>
            MockClient((_) async => http.Response.bytes(originalJpeg, 200)),
      );
      final day1 = DateTime(2026, 11, 1, 9);
      final day2 = DateTime(2026, 11, 2, 9);
      final repository = _FakeAppRepository(
        authUser: _FakeAuthUser(uid: 'user-1'),
        appUser: AppUser(
          id: 'user-1',
          displayName: 'User',
          email: 'user@example.com',
          photoUrl: null,
          isPublic: true,
          trialStartedAt: DateTime(2026, 10, 1),
        ),
        cloudPhotos: [
          DailyPhoto(
            id: 'user-1_2026-11-02',
            ownerId: 'user-1',
            ownerName: 'User',
            ownerAvatarUrl: null,
            imageUrl: 'https://example.com/2.jpg',
            storagePath: 'users/user-1/photos/2026-11-02.jpg',
            capturedAt: day2,
            isPublic: true,
            likeCount: 7,
            isLiked: true,
            isOwned: true,
          ),
          DailyPhoto(
            id: 'user-1_2026-11-01',
            ownerId: 'user-1',
            ownerName: 'User',
            ownerAvatarUrl: null,
            imageUrl: 'https://example.com/1.jpg',
            storagePath: 'users/user-1/photos/2026-11-01.jpg',
            capturedAt: day1,
            isPublic: true,
            likeCount: 4,
            isLiked: false,
            isOwned: true,
          ),
        ],
      );

      final viewModel = AppViewModel(repository, null, cache, preferences);
      await viewModel.initialize();
      await viewModel.ensureOwnPhotosLocal();
      expect(viewModel.photos, hasLength(2));

      final alignment = _FakeFaceAlignmentService(
        tempDir: tempDir,
        outputsBySourceName: {
          'user-1_2026-11-01.jpg': (realignedJpeg1, _canonicalPose(mouthY: 0.51)),
          'user-1_2026-11-02.jpg': (realignedJpeg2, _canonicalPose(mouthY: 0.54)),
        },
      );

      final progressEvents = <(int, int)>[];
      final result = await viewModel.realignAllPhotos(
        alignment,
        onProgress: (completed, total) =>
            progressEvents.add((completed, total)),
      );

      expect(result.total, 2);
      expect(result.realigned, 2);
      expect(result.skippedNoFace, 0);
      expect(result.failed, 0);
      expect(result.cancelled, isFalse);
      expect(progressEvents, [(1, 2), (2, 2)]);

      expect(alignment.savedAlgorithm, FaceAlignmentAlgorithm.eyeAnchor);
      expect(alignment.alignCalls, hasLength(2));
      for (final call in alignment.alignCalls) {
        expect(call.mirrorImage, isFalse);
        expect(call.algorithm, FaceAlignmentAlgorithm.eyeAnchor);
        expect(call.referenceOverride?.leftEyeX, AppConstants.alignmentTargetLeftEyeX);
        expect(call.referenceOverride?.rightEyeX, AppConstants.alignmentTargetRightEyeX);
        expect(call.referenceOverride?.isCanonical, isTrue);
      }

      // Oldest-to-newest upload order, preserving capturedAt.
      expect(repository.savedCalls.map((c) => c.capturedAt).toList(), [
        day1,
        day2,
      ]);
      expect(repository.savedCalls[0].bytes, realignedJpeg1);
      expect(repository.savedCalls[1].bytes, realignedJpeg2);

      // Local cache files updated and metadata preserved.
      final updatedDay2 = viewModel.photos.firstWhere(
        (p) => p.id == 'user-1_2026-11-02',
      );
      final updatedDay1 = viewModel.photos.firstWhere(
        (p) => p.id == 'user-1_2026-11-01',
      );
      expect(await File(updatedDay1.localPath!).readAsBytes(), realignedJpeg1);
      expect(await File(updatedDay2.localPath!).readAsBytes(), realignedJpeg2);
      expect(updatedDay2.likeCount, 7);
      expect(updatedDay2.isLiked, isTrue);
      expect(updatedDay2.storagePath, 'users/user-1/photos/2026-11-02.jpg');

      // Reference updated from the newest realigned photo.
      expect(alignment.savedReferences, hasLength(1));
      expect(alignment.savedReferences.single.mouthY, 0.54);

      // Temp files created by alignment service were cleaned up.
      for (final tempFile in alignment.createdTempFiles) {
        expect(await tempFile.exists(), isFalse);
      }

      viewModel.dispose();
    },
  );

  test('offline mode realigns local files without uploading to repository', () async {
    SharedPreferences.setMockInitialValues({AppConstants.offlineModeKey: true});
    final preferences = await SharedPreferences.getInstance();
    final cache = PhotoCacheService(rootDirectory: () async => tempDir);
    final seedFile = File('${tempDir.path}${Platform.pathSeparator}seed.jpg')
      ..writeAsBytesSync(originalJpeg);
    await cache.cacheOwnPhoto(
      source: seedFile,
      ownerId: 'user-1',
      capturedAt: DateTime(2026, 11, 5, 10),
    );

    final repository = _FakeAppRepository(
      authUser: _FakeAuthUser(uid: 'user-1'),
      appUser: AppUser(
        id: 'user-1',
        displayName: 'User',
        email: 'user@example.com',
        photoUrl: null,
        isPublic: false,
        trialStartedAt: DateTime(2026, 10, 1),
      ),
    );
    final viewModel = AppViewModel(repository, null, cache, preferences);
    await viewModel.initialize();
    expect(viewModel.offlineMode, isTrue);
    expect(viewModel.photos, hasLength(1));

    final alignment = _FakeFaceAlignmentService(
      tempDir: tempDir,
      outputsBySourceName: {
        'user-1_2026-11-05.jpg': (realignedJpeg1, _canonicalPose()),
      },
    );

    final result = await viewModel.realignAllPhotos(alignment);
    expect(result.realigned, 1);
    expect(repository.savedCalls, isEmpty);
    expect(
      await File(viewModel.photos.single.localPath!).readAsBytes(),
      realignedJpeg1,
    );

    viewModel.dispose();
  });

  test(
    'skips FaceNotFoundException and continues after upload errors without corrupting originals',
    () async {
      final preferences = await SharedPreferences.getInstance();
      final cache = PhotoCacheService(
        rootDirectory: () async => tempDir,
        clientFactory: () =>
            MockClient((_) async => http.Response.bytes(originalJpeg, 200)),
      );
      final d1 = DateTime(2026, 11, 1, 9);
      final d2 = DateTime(2026, 11, 2, 9);
      final d3 = DateTime(2026, 11, 3, 9);
      final repository = _FakeAppRepository(
        authUser: _FakeAuthUser(uid: 'user-1'),
        appUser: AppUser(
          id: 'user-1',
          displayName: 'User',
          email: 'user@example.com',
          photoUrl: null,
          isPublic: false,
          trialStartedAt: DateTime(2026, 10, 1),
        ),
        failOnDate: d2,
        cloudPhotos: [
          DailyPhoto(
            id: 'user-1_2026-11-01',
            ownerId: 'user-1',
            ownerName: 'User',
            ownerAvatarUrl: null,
            imageUrl: 'https://example.com/1.jpg',
            capturedAt: d1,
            isPublic: false,
            likeCount: 0,
            isOwned: true,
          ),
          DailyPhoto(
            id: 'user-1_2026-11-02',
            ownerId: 'user-1',
            ownerName: 'User',
            ownerAvatarUrl: null,
            imageUrl: 'https://example.com/2.jpg',
            capturedAt: d2,
            isPublic: false,
            likeCount: 0,
            isOwned: true,
          ),
          DailyPhoto(
            id: 'user-1_2026-11-03',
            ownerId: 'user-1',
            ownerName: 'User',
            ownerAvatarUrl: null,
            imageUrl: 'https://example.com/3.jpg',
            capturedAt: d3,
            isPublic: false,
            likeCount: 0,
            isOwned: true,
          ),
        ],
      );

      final viewModel = AppViewModel(repository, null, cache, preferences);
      await viewModel.initialize();
      await viewModel.ensureOwnPhotosLocal();

      final alignment = _FakeFaceAlignmentService(
        tempDir: tempDir,
        noFaceNames: {'user-1_2026-11-01.jpg'},
        outputsBySourceName: {
          'user-1_2026-11-02.jpg': (realignedJpeg1, _canonicalPose()),
          'user-1_2026-11-03.jpg': (realignedJpeg2, _canonicalPose(mouthY: 0.55)),
        },
      );

      final result = await viewModel.realignAllPhotos(alignment);
      expect(result.total, 3);
      expect(result.realigned, 1);
      expect(result.skippedNoFace, 1);
      expect(result.failed, 1);
      expect(result.cancelled, isFalse);

      final p1 = viewModel.photos.firstWhere((p) => p.id == 'user-1_2026-11-01');
      final p2 = viewModel.photos.firstWhere((p) => p.id == 'user-1_2026-11-02');
      final p3 = viewModel.photos.firstWhere((p) => p.id == 'user-1_2026-11-03');
      expect(await File(p1.localPath!).readAsBytes(), originalJpeg);
      expect(await File(p2.localPath!).readAsBytes(), originalJpeg);
      expect(await File(p3.localPath!).readAsBytes(), realignedJpeg2);
      expect(alignment.savedReferences.single.mouthY, 0.55);

      viewModel.dispose();
    },
  );

  test('supports cancellation between photos', () async {
    final preferences = await SharedPreferences.getInstance();
    final cache = PhotoCacheService(
      rootDirectory: () async => tempDir,
      clientFactory: () =>
          MockClient((_) async => http.Response.bytes(originalJpeg, 200)),
    );
    final repository = _FakeAppRepository(
      authUser: _FakeAuthUser(uid: 'user-1'),
      appUser: AppUser(
        id: 'user-1',
        displayName: 'User',
        email: 'user@example.com',
        photoUrl: null,
        isPublic: false,
        trialStartedAt: DateTime(2026, 10, 1),
      ),
      cloudPhotos: [
        DailyPhoto(
          id: 'user-1_2026-11-01',
          ownerId: 'user-1',
          ownerName: 'User',
          ownerAvatarUrl: null,
          imageUrl: 'https://example.com/1.jpg',
          capturedAt: DateTime(2026, 11, 1, 9),
          isPublic: false,
          likeCount: 0,
          isOwned: true,
        ),
        DailyPhoto(
          id: 'user-1_2026-11-02',
          ownerId: 'user-1',
          ownerName: 'User',
          ownerAvatarUrl: null,
          imageUrl: 'https://example.com/2.jpg',
          capturedAt: DateTime(2026, 11, 2, 9),
          isPublic: false,
          likeCount: 0,
          isOwned: true,
        ),
      ],
    );

    final viewModel = AppViewModel(repository, null, cache, preferences);
    await viewModel.initialize();
    await viewModel.ensureOwnPhotosLocal();

    final alignment = _FakeFaceAlignmentService(
      tempDir: tempDir,
      outputsBySourceName: {
        'user-1_2026-11-01.jpg': (realignedJpeg1, _canonicalPose(mouthY: 0.51)),
        'user-1_2026-11-02.jpg': (realignedJpeg2, _canonicalPose(mouthY: 0.54)),
      },
    );

    var completedCount = 0;
    final result = await viewModel.realignAllPhotos(
      alignment,
      onProgress: (completed, _) => completedCount = completed,
      isCancelled: () => completedCount >= 1,
    );

    expect(result.cancelled, isTrue);
    expect(result.realigned, 1);
    expect(alignment.savedReferences.single.mouthY, 0.51);

    viewModel.dispose();
  });

  testWidgets(
    'SettingsScreen confirms, executes realignAllPhotos, and shows summary SnackBar',
    (tester) async {
      final preferences = await SharedPreferences.getInstance();
      final cache = PhotoCacheService(
        rootDirectory: () async => tempDir,
        clientFactory: () =>
            MockClient((_) async => http.Response.bytes(originalJpeg, 200)),
      );
      final repository = _FakeAppRepository(
        authUser: _FakeAuthUser(uid: 'user-1'),
        appUser: AppUser(
          id: 'user-1',
          displayName: 'User',
          email: 'user@example.com',
          photoUrl: null,
          isPublic: false,
          trialStartedAt: DateTime(2026, 10, 1),
        ),
        cloudPhotos: [
          DailyPhoto(
            id: 'user-1_2026-11-01',
            ownerId: 'user-1',
            ownerName: 'User',
            ownerAvatarUrl: null,
            imageUrl: 'https://example.com/1.jpg',
            capturedAt: DateTime(2026, 11, 1, 9),
            isPublic: false,
            likeCount: 0,
            isOwned: true,
          ),
        ],
      );
      final viewModel = AppViewModel(repository, null, cache, preferences);
      await tester.runAsync(() async {
        await viewModel.initialize();
        await viewModel.ensureOwnPhotosLocal();
      });

      final alignment = _FakeFaceAlignmentService(
        tempDir: tempDir,
        outputsBySourceName: {
          'user-1_2026-11-01.jpg': (realignedJpeg1, _canonicalPose()),
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppStringsDelegate(),
            GlobalMaterialLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en')],
          home: SettingsScreen(
            viewModel: viewModel,
            themeService: ThemeService(preferences),
            notificationService: NotificationService(preferences),
            alignmentService: alignment,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final tileFinder = find.text('Realign all past photos');
      await tester.scrollUntilVisible(
        tileFinder,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tileFinder, findsOneWidget);
      await tester.tap(tileFinder);
      await tester.pumpAndSettle();

      expect(find.text('Realign all'), findsOneWidget);
      await tester.tap(find.text('Realign all'));
      await tester.pump();
      for (
        var attempt = 0;
        attempt < 100 && find.byType(SnackBar).evaluate().isEmpty;
        attempt++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();

      expect(find.text('1 photos were realigned.'), findsOneWidget);

      viewModel.dispose();
    },
  );
}

Uint8List _makeJpeg(int r, int g, int b) {
  final image = img.Image(width: 16, height: 20);
  img.fill(image, color: img.ColorRgb8(r, g, b));
  return Uint8List.fromList(img.encodeJpg(image));
}

FacePose _canonicalPose({double mouthY = 0.52}) => FacePose(
  faceCenterX: 0.5,
  faceCenterY: 0.44,
  faceWidth: 0.44,
  faceHeight: 0.40,
  leftEyeX: 0.42,
  leftEyeY: 0.38,
  rightEyeX: 0.58,
  rightEyeY: 0.38,
  mouthLeftX: 0.44,
  mouthLeftY: mouthY - 0.005,
  mouthRightX: 0.56,
  mouthRightY: mouthY - 0.005,
  mouthX: 0.5,
  mouthY: mouthY,
  eyeDistance: 0.16,
  roll: 0,
  yaw: 0,
);

class _AlignCall {
  const _AlignCall({
    required this.sourcePath,
    required this.mirrorImage,
    required this.algorithm,
    required this.referenceOverride,
  });

  final String sourcePath;
  final bool mirrorImage;
  final FaceAlignmentAlgorithm? algorithm;
  final FaceReference? referenceOverride;
}

class _FakeFaceAlignmentService extends Fake implements FaceAlignmentService {
  _FakeFaceAlignmentService({
    required this.tempDir,
    required this.outputsBySourceName,
    this.noFaceNames = const {},
  });

  final Directory tempDir;
  final Map<String, (Uint8List bytes, FacePose pose)> outputsBySourceName;
  final Set<String> noFaceNames;

  final List<_AlignCall> alignCalls = [];
  final List<File> createdTempFiles = [];
  final List<FacePose> savedReferences = [];
  FaceAlignmentAlgorithm? savedAlgorithm;
  int _counter = 0;

  @override
  Future<void> saveAlignmentAlgorithm(FaceAlignmentAlgorithm algorithm) async {
    savedAlgorithm = algorithm;
  }

  @override
  Future<void> saveReference(FacePose pose) async {
    savedReferences.add(pose);
  }

  @override
  Future<FaceAlignmentResult> alignWithMetadata(
    String sourcePath, {
    bool mirrorImage = false,
    FaceAlignmentAlgorithm? algorithm,
    FaceReference? referenceOverride,
  }) async {
    alignCalls.add(
      _AlignCall(
        sourcePath: sourcePath,
        mirrorImage: mirrorImage,
        algorithm: algorithm,
        referenceOverride: referenceOverride,
      ),
    );
    final fileName = File(sourcePath).uri.pathSegments.last;
    if (noFaceNames.contains(fileName)) {
      throw FaceNotFoundException();
    }
    final payload = outputsBySourceName[fileName]!;
    final file = File(
      '${tempDir.path}${Platform.pathSeparator}tmp_aligned_${_counter++}.jpg',
    );
    await file.writeAsBytes(payload.$1, flush: true);
    createdTempFiles.add(file);
    return FaceAlignmentResult(file: file, pose: payload.$2);
  }
}

class _FakeUserMetadata extends Fake implements auth.UserMetadata {
  @override
  DateTime? get creationTime => DateTime(2026, 10, 1);
}

class _FakeAuthUser extends Fake implements auth.User {
  _FakeAuthUser({required this.uid});

  @override
  final String uid;

  @override
  String? get displayName => 'User';

  @override
  String? get email => 'user@example.com';

  @override
  String? get photoURL => null;

  @override
  auth.UserMetadata get metadata => _FakeUserMetadata();
}

class _FakeAppRepository implements AppRepository {
  _FakeAppRepository({
    this.authUser,
    this.appUser,
    this.cloudPhotos = const [],
    this.failOnDate,
  });

  final auth.User? authUser;
  final AppUser? appUser;
  final List<DailyPhoto> cloudPhotos;
  final DateTime? failOnDate;
  final _authController = StreamController<auth.User?>.broadcast();

  final List<({Uint8List bytes, DateTime capturedAt})> savedCalls = [];

  @override
  Stream<auth.User?> get authStateChanges => _authController.stream;

  @override
  auth.User? get currentAuthUser => authUser;

  @override
  bool get currentUserUsesPassword => false;

  @override
  Future<void> ensureCurrentUser() async {}

  @override
  Stream<AppUser?> watchCurrentUser() => Stream.value(appUser);

  @override
  Stream<List<DailyPhoto>> watchMyPhotos() => Stream.value(cloudPhotos);

  @override
  Stream<List<DailyPhoto>> watchFeed() => Stream.value(const []);

  @override
  Stream<List<PublicUser>> watchPublicUsers() => Stream.value(const []);

  @override
  Future<Set<String>> getFollowingIds() async => const {};

  @override
  Future<List<DailyPhoto>> loadFriendsFeed() async => const [];

  @override
  Future<void> savePhoto(File alignedPhoto, DateTime capturedAt) async {
    if (failOnDate != null && capturedAt == failOnDate) {
      throw StateError('Simulated upload failure');
    }
    savedCalls.add((
      bytes: await alignedPhoto.readAsBytes(),
      capturedAt: capturedAt,
    ));
  }

  @override
  Future<void> deletePhoto(DailyPhoto photo) async {}

  @override
  Future<void> deleteAllPhotos() async {}

  @override
  Future<void> deleteAccount({String? password}) async {}

  @override
  Future<void> registerWithEmail({
    required String email,
    required String password,
  }) async {}

  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Future<void> signInWithEmail({
    required String email,
    required String password,
  }) async {}

  @override
  Future<void> signInWithGoogle() async {}

  @override
  Future<void> signOut() async {}

  @override
  Future<void> toggleFollow(String userId) async {}

  @override
  Future<void> toggleLike(String photoId) async {}

  @override
  Future<void> updateVisibility(bool isPublic) async {}
}
