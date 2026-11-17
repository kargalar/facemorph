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
import 'package:intl/date_symbol_data_local.dart';
import 'package:phototimelapse/config/app_constants.dart';
import 'package:phototimelapse/core/l10n/app_strings.dart';
import 'package:phototimelapse/data/repositories/app_repository.dart';
import 'package:phototimelapse/data/services/face_alignment_service.dart';
import 'package:phototimelapse/data/services/notification_service.dart';
import 'package:phototimelapse/data/services/photo_cache_service.dart';
import 'package:phototimelapse/data/services/photo_transfer_service.dart';
import 'package:phototimelapse/data/services/theme_service.dart';
import 'package:phototimelapse/data/services/video_export_service.dart';
import 'package:phototimelapse/domain/models/app_user.dart';
import 'package:phototimelapse/domain/models/daily_photo.dart';
import 'package:phototimelapse/domain/models/public_user.dart';
import 'package:phototimelapse/ui/app/app_router.dart';
import 'package:phototimelapse/ui/app/app_view_model.dart';
import 'package:phototimelapse/ui/features/settings/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting();
  });

  late Directory tempDir;
  late Uint8List jpegBytes;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('facemorph_offline_test_');
    final image = img.Image(width: 16, height: 20);
    img.fill(image, color: img.ColorRgb8(120, 160, 200));
    jpegBytes = Uint8List.fromList(img.encodeJpg(image));
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'enabling offline mode downloads cloud photos locally, preserves cloud copies, and loads locally on restart',
    () async {
      final preferences = await SharedPreferences.getInstance();
      final downloadCounts = <String, int>{};
      final cache = PhotoCacheService(
        rootDirectory: () async => tempDir,
        clientFactory: () => MockClient((request) async {
          final url = request.url.toString();
          downloadCounts[url] = (downloadCounts[url] ?? 0) + 1;
          return http.Response.bytes(jpegBytes, 200);
        }),
      );

      final repository = _FakeAppRepository(
        authUser: _FakeAuthUser(
          uid: 'user-1',
          displayName: 'Test User',
          email: 'test@example.com',
        ),
        appUser: AppUser(
          id: 'user-1',
          displayName: 'Test User',
          email: 'test@example.com',
          photoUrl: null,
          isPublic: true,
          trialStartedAt: DateTime(2026, 11, 1),
        ),
        cloudPhotos: [
          DailyPhoto(
            id: 'user-1_2026-11-10',
            ownerId: 'user-1',
            ownerName: 'Test User',
            ownerAvatarUrl: null,
            imageUrl: 'https://example.com/photo1.jpg',
            storagePath: 'photos/user-1/2026-11-10.jpg',
            capturedAt: DateTime(2026, 11, 10, 12),
            isPublic: true,
            likeCount: 3,
            isOwned: true,
          ),
          DailyPhoto(
            id: 'user-1_2026-11-11',
            ownerId: 'user-1',
            ownerName: 'Test User',
            ownerAvatarUrl: null,
            imageUrl: 'https://example.com/photo2.jpg',
            storagePath: 'photos/user-1/2026-11-11.jpg',
            capturedAt: DateTime(2026, 11, 11, 12),
            isPublic: true,
            likeCount: 1,
            isOwned: true,
          ),
        ],
        feedPhotos: [
          DailyPhoto(
            id: 'other_2026-11-11',
            ownerId: 'other',
            ownerName: 'Other',
            ownerAvatarUrl: null,
            imageUrl: 'https://example.com/other.jpg',
            capturedAt: DateTime(2026, 11, 11, 10),
            isPublic: true,
            likeCount: 5,
          ),
        ],
      );

      final viewModel = AppViewModel(repository, null, cache, preferences);
      await viewModel.initialize();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(viewModel.offlineMode, isFalse);
      expect(viewModel.feed, hasLength(1));
      expect(viewModel.photos, hasLength(2));

      await viewModel.setOfflineMode(true);

      expect(viewModel.offlineMode, isTrue);
      expect(preferences.getBool(AppConstants.offlineModeKey), isTrue);
      expect(viewModel.feed, isEmpty);
      expect(viewModel.friendsFeed, isEmpty);
      expect(viewModel.publicUsers, isEmpty);
      expect(repository.deletePhotoCalls, isEmpty);
      expect(repository.deleteAllPhotosCallCount, 0);

      expect(viewModel.photos, hasLength(2));
      for (final photo in viewModel.photos) {
        expect(photo.localPath, isNotNull);
        expect(photo.source, equals(photo.localPath));
        expect(photo.source.startsWith('http'), isFalse);
        expect(File(photo.localPath!).existsSync(), isTrue);
      }
      expect(downloadCounts['https://example.com/photo1.jpg'], 1);
      expect(downloadCounts['https://example.com/photo2.jpg'], 1);

      viewModel.dispose();

      // Simulate restarting the app in offline mode with a network client that fails
      // if any cloud image download is attempted.
      final restartedCache = PhotoCacheService(
        rootDirectory: () async => tempDir,
        clientFactory: () => MockClient(
          (_) => throw StateError('Network should not be accessed offline'),
        ),
      );
      final restartedRepo = _FakeAppRepository(
        authUser: _FakeAuthUser(uid: 'user-1', displayName: 'Test User'),
      );
      final restartedViewModel = AppViewModel(
        restartedRepo,
        null,
        restartedCache,
        preferences,
      );
      await restartedViewModel.initialize();

      expect(restartedViewModel.offlineMode, isTrue);
      expect(restartedRepo.ensureCurrentUserCallCount, 0);
      expect(restartedRepo.watchMyPhotosCallCount, 0);
      expect(restartedRepo.watchFeedCallCount, 0);
      expect(restartedRepo.watchPublicUsersCallCount, 0);
      expect(restartedRepo.loadFriendsFeedCallCount, 0);

      expect(restartedViewModel.photos, hasLength(2));
      expect(restartedViewModel.photos[0].id, 'user-1_2026-11-11');
      expect(restartedViewModel.photos[1].id, 'user-1_2026-11-10');
      for (final photo in restartedViewModel.photos) {
        expect(photo.localPath, isNotNull);
        expect(photo.source, equals(photo.localPath));
        expect(File(photo.source).existsSync(), isTrue);
      }

      restartedViewModel.dispose();
    },
  );

  test(
    'new photos captured offline are saved locally without cloud upload and persist across restarts',
    () async {
      await SharedPreferences.getInstance().then(
        (prefs) => prefs.setBool(AppConstants.offlineModeKey, true),
      );
      final preferences = await SharedPreferences.getInstance();
      final cache = PhotoCacheService(
        rootDirectory: () async => tempDir,
        clientFactory: () =>
            MockClient((_) => throw StateError('No network in offline mode')),
      );
      final repository = _FakeAppRepository(
        authUser: _FakeAuthUser(uid: 'user-2', displayName: 'Offline User'),
      );

      final viewModel = AppViewModel(repository, null, cache, preferences);
      await viewModel.initialize();

      final captureFile = File('${tempDir.path}/captured.jpg')
        ..writeAsBytesSync(jpegBytes);
      final capturedAt = DateTime(2026, 11, 17, 9, 30);

      await viewModel.savePhotoAt(captureFile, capturedAt);

      expect(repository.savePhotoCalls, isEmpty);
      expect(viewModel.photos, hasLength(1));
      final saved = viewModel.photos.first;
      expect(saved.localPath, isNotNull);
      expect(saved.source, equals(saved.localPath));
      expect(saved.source.startsWith('http'), isFalse);
      expect(File(saved.source).existsSync(), isTrue);

      viewModel.dispose();

      // Verify persistence on restart.
      final restartedViewModel = AppViewModel(
        _FakeAppRepository(
          authUser: _FakeAuthUser(uid: 'user-2', displayName: 'Offline User'),
        ),
        null,
        PhotoCacheService(rootDirectory: () async => tempDir),
        preferences,
      );
      await restartedViewModel.initialize();

      expect(restartedViewModel.photos, hasLength(1));
      expect(restartedViewModel.photos.first.id, saved.id);
      expect(restartedViewModel.photos.first.localPath, saved.localPath);
      expect(File(restartedViewModel.photos.first.source).existsSync(), isTrue);

      // Deleting in offline mode deletes locally without touching cloud.
      await restartedViewModel.deletePhoto(restartedViewModel.photos.first);
      expect(restartedViewModel.photos, isEmpty);
      expect(File(saved.localPath!).existsSync(), isFalse);

      restartedViewModel.dispose();
    },
  );

  testWidgets(
    'offline mode removes Explore from navbar, redirects /explore to /today, and toggles in Settings',
    (tester) async {
      final preferences = await SharedPreferences.getInstance();
      final cache = PhotoCacheService(rootDirectory: () async => tempDir);
      final repository = _FakeAppRepository(
        authUser: _FakeAuthUser(uid: 'user-3', displayName: 'UI User'),
        appUser: AppUser(
          id: 'user-3',
          displayName: 'UI User',
          email: 'ui@example.com',
          photoUrl: null,
          isPublic: true,
          trialStartedAt: DateTime(2026, 11, 1),
        ),
      );
      final viewModel = AppViewModel(repository, null, cache, preferences);
      await viewModel.initialize();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final themeService = ThemeService(preferences);
      final notificationService = NotificationService(preferences);
      final router = createAppRouter(
        viewModel: viewModel,
        themeService: themeService,
        notificationService: notificationService,
        alignmentService: _FakeFaceAlignmentService(),
        videoExportService: VideoExportService(cache),
        photoTransferService: PhotoTransferService(cache),
      );

      await tester.pumpWidget(
        MaterialApp.router(
          localizationsDelegates: const [
            AppStringsDelegate(),
            GlobalMaterialLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en')],
          routerConfig: router,
        ),
      );
      await tester.pumpAndSettle();

      // Online mode shows Explore, Today, Profile.
      expect(find.text('Explore'), findsOneWidget);
      expect(find.text('Today'), findsWidgets);
      expect(find.text('Profile'), findsOneWidget);

      // Navigate to /explore while online.
      router.go('/explore');
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/explore');

      // Enable offline mode and verify /explore redirects to /today and Explore disappears.
      await viewModel.setOfflineMode(true);
      await tester.pumpAndSettle();

      expect(router.routeInformationProvider.value.uri.path, '/today');
      final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(navBar.destinations, hasLength(2));
      expect(find.text('Explore'), findsNothing);
      expect(find.text('Profile'), findsOneWidget);

      // Verify wide-screen NavigationRail also hides Explore in offline mode.
      await tester.binding.setSurfaceSize(const Size(900, 700));
      await tester.pumpAndSettle();
      final navRail = tester.widget<NavigationRail>(
        find.byType(NavigationRail),
      );
      expect(navRail.destinations, hasLength(2));
      expect(find.text('Explore'), findsNothing);
      await tester.binding.setSurfaceSize(null);
      await tester.pumpAndSettle();

      // Also verify SettingsScreen renders Offline mode switch and disables Public photos switch.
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
            themeService: themeService,
            notificationService: notificationService,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Offline mode'), findsOneWidget);
      final offlineTile = find.ancestor(
        of: find.text('Offline mode'),
        matching: find.byType(Row),
      );
      final offlineSwitch = tester.widget<Switch>(
        find.descendant(of: offlineTile.first, matching: find.byType(Switch)),
      );
      expect(offlineSwitch.value, isTrue);

      final publicTile = find.ancestor(
        of: find.text('Show my photos publicly'),
        matching: find.byType(Row),
      );
      final publicSwitch = tester.widget<Switch>(
        find.descendant(of: publicTile.first, matching: find.byType(Switch)),
      );
      expect(publicSwitch.value, isFalse);
      expect(publicSwitch.onChanged, isNull);

      // Toggle offline mode off via Settings switch.
      await tester.tap(
        find.descendant(of: offlineTile.first, matching: find.byType(Switch)),
      );
      await tester.pumpAndSettle();
      expect(viewModel.offlineMode, isFalse);

      router.dispose();
      viewModel.dispose();
    },
  );
}

class _FakeUserMetadata extends Fake implements auth.UserMetadata {
  @override
  DateTime? get creationTime => DateTime(2026, 11, 1);
}

class _FakeAuthUser extends Fake implements auth.User {
  _FakeAuthUser({required this.uid, this.displayName, this.email});

  @override
  final String uid;

  @override
  final String? displayName;

  @override
  final String? email;

  @override
  String? get photoURL => null;

  @override
  auth.UserMetadata get metadata => _FakeUserMetadata();
}

class _FakeFaceAlignmentService extends Fake implements FaceAlignmentService {}

class _FakeAppRepository implements AppRepository {
  _FakeAppRepository({
    this.authUser,
    this.appUser,
    this.cloudPhotos = const [],
    this.feedPhotos = const [],
  });

  final auth.User? authUser;
  final AppUser? appUser;
  final List<DailyPhoto> cloudPhotos;
  final List<DailyPhoto> feedPhotos;

  final _authController = StreamController<auth.User?>.broadcast();

  int ensureCurrentUserCallCount = 0;
  int watchMyPhotosCallCount = 0;
  int watchFeedCallCount = 0;
  int watchPublicUsersCallCount = 0;
  int loadFriendsFeedCallCount = 0;
  int deleteAllPhotosCallCount = 0;
  final List<(File, DateTime)> savePhotoCalls = [];
  final List<DailyPhoto> deletePhotoCalls = [];

  @override
  Stream<auth.User?> get authStateChanges => _authController.stream;

  @override
  auth.User? get currentAuthUser => authUser;

  @override
  bool get currentUserUsesPassword => false;

  @override
  Future<void> ensureCurrentUser() async {
    ensureCurrentUserCallCount++;
  }

  @override
  Stream<AppUser?> watchCurrentUser() => Stream.value(appUser);

  @override
  Stream<List<DailyPhoto>> watchMyPhotos() {
    watchMyPhotosCallCount++;
    return Stream.value(cloudPhotos);
  }

  @override
  Stream<List<DailyPhoto>> watchFeed() {
    watchFeedCallCount++;
    return Stream.value(feedPhotos);
  }

  @override
  Stream<List<PublicUser>> watchPublicUsers() {
    watchPublicUsersCallCount++;
    return Stream.value(const []);
  }

  @override
  Future<Set<String>> getFollowingIds() async => const {};

  @override
  Future<List<DailyPhoto>> loadFriendsFeed() async {
    loadFriendsFeedCallCount++;
    return const [];
  }

  @override
  Future<void> savePhoto(File alignedPhoto, DateTime capturedAt) async {
    savePhotoCalls.add((alignedPhoto, capturedAt));
  }

  @override
  Future<void> deletePhoto(DailyPhoto photo) async {
    deletePhotoCalls.add(photo);
  }

  @override
  Future<void> deleteAllPhotos() async {
    deleteAllPhotosCallCount++;
  }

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
