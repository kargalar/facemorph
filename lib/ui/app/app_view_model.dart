import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart' as auth;
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/app_constants.dart';
import '../../data/repositories/app_repository.dart';
import '../../data/services/face_alignment_service.dart';
import '../../data/services/photo_cache_service.dart';
import '../../data/services/photo_transfer_service.dart';
import '../../data/services/notification_service.dart';
import '../../data/services/purchase_service.dart';
import '../../domain/models/app_user.dart';
import '../../domain/models/capture_entitlement.dart';
import '../../domain/models/daily_photo.dart';
import '../../domain/models/public_user.dart';

class RealignPhotosResult {
  const RealignPhotosResult({
    required this.total,
    required this.realigned,
    required this.skippedNoFace,
    required this.failed,
    this.cancelled = false,
  });

  final int total;
  final int realigned;
  final int skippedNoFace;
  final int failed;
  final bool cancelled;
}

class AppViewModel extends ChangeNotifier {
  AppViewModel(
    this._repository, [
    this._purchaseService,
    PhotoCacheService? photoCache,
    this._preferences,
    this._notificationService,
  ]) : _photoCache = photoCache ?? PhotoCacheService();

  final AppRepository _repository;
  final PurchaseService? _purchaseService;
  final PhotoCacheService _photoCache;
  final SharedPreferences? _preferences;
  final NotificationService? _notificationService;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  StreamSubscription<List<PurchaseDetails>>? _purchaseSubscription;
  AppUser? _user;
  List<DailyPhoto> _photos = const [];
  List<DailyPhoto> _feed = const [];
  List<DailyPhoto> _friendsFeed = const [];
  List<PublicUser> _publicUsers = const [];
  Set<String> _followingIds = const {};
  bool _initializing = true;
  bool _busy = false;
  bool _purchaseBusy = false;
  bool _purchasesInitialized = false;
  ProductDetails? _premiumProduct;
  String? _error;
  var _photoCacheGeneration = 0;
  bool _offlineModeFallback = false;

  AppUser? get user => _user;
  List<DailyPhoto> get photos => List.unmodifiable(_photos);
  PhotoCacheService get photoCache => _photoCache;
  List<DailyPhoto> get feed => List.unmodifiable(_feed);
  List<DailyPhoto> get friendsFeed => List.unmodifiable(_friendsFeed);
  List<PublicUser> get publicUsers => List.unmodifiable(_publicUsers);
  bool isFollowing(String userId) => _followingIds.contains(userId);
  bool get initializing => _initializing;
  bool get busy => _busy;
  bool get purchaseBusy => _purchaseBusy;
  ProductDetails? get premiumProduct => _premiumProduct;
  String? get error => _error;
  bool get isAuthenticated => _repository.currentAuthUser != null;
  bool get offlineMode =>
      _preferences?.getBool(AppConstants.offlineModeKey) ??
      _offlineModeFallback;
  bool get isPremiumTestAccount =>
      _user?.email.trim().toLowerCase() == AppConstants.premiumTestAccountEmail;
  bool get premiumTestEnabled =>
      _preferences?.getBool(AppConstants.premiumTestOverrideKey) ?? false;
  CaptureEntitlement? get entitlement {
    final user = _user;
    if (user == null) return null;
    return CaptureEntitlement.evaluate(
      user: user,
      photos: _photos,
      premiumOverride: isPremiumTestAccount ? premiumTestEnabled : null,
    );
  }

  int get streak {
    if (_photos.isEmpty) return 0;
    final days = _photos
        .map(
          (photo) => DateTime(
            photo.capturedAt.year,
            photo.capturedAt.month,
            photo.capturedAt.day,
          ),
        )
        .toSet();
    var cursor = DateTime.now();
    cursor = DateTime(cursor.year, cursor.month, cursor.day);
    if (!days.contains(cursor)) {
      cursor = cursor.subtract(const Duration(days: 1));
    }
    var count = 0;
    while (days.contains(cursor)) {
      count++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return count;
  }

  Future<void> initialize() async {
    _subscriptions.add(_repository.authStateChanges.listen(_onAuthChanged));
    await _onAuthChanged(_repository.currentAuthUser);
  }

  Future<void> _onAuthChanged(auth.User? user) async {
    final generation = ++_photoCacheGeneration;
    await _cancelDataSubscriptions();
    _user = null;
    _photos = const [];
    _feed = const [];
    _friendsFeed = const [];
    _publicUsers = const [];
    _followingIds = const {};
    if (user != null) {
      _user = _loadCachedUser(user);
      final localPhotos = await _photoCache.loadLocalPhotos(user.uid);
      if (generation != _photoCacheGeneration ||
          _repository.currentAuthUser?.uid != user.uid) {
        return;
      }
      _photos = localPhotos;
      if (offlineMode) {
        _initializing = false;
        notifyListeners();
        final needsDownload = localPhotos.any(
          (photo) =>
              photo.localPath == null && photo.imageUrl.startsWith('http'),
        );
        if (needsDownload) {
          unawaited(_prepareOwnPhotos(localPhotos, user.uid, generation));
        }
        return;
      }

      notifyListeners();
      try {
        await _repository.ensureCurrentUser();
      } catch (error) {
        _error = error.toString();
      }
      if (generation != _photoCacheGeneration ||
          _repository.currentAuthUser?.uid != user.uid ||
          offlineMode) {
        _initializing = false;
        notifyListeners();
        return;
      }
      _subscriptions.add(
        _repository.watchCurrentUser().listen((value) {
          _user = value;
          if (value != null) {
            unawaited(_cacheUser(value));
          }
          notifyListeners();
        }),
      );
      _subscriptions.add(
        _repository.watchMyPhotos().listen((value) {
          _setOwnPhotos(value, user.uid);
        }),
      );
      _subscriptions.add(
        _repository.watchFeed().listen((value) {
          _feed = value;
          notifyListeners();
        }),
      );
      _subscriptions.add(
        _repository.watchPublicUsers().listen((value) {
          _publicUsers = value
              .where((publicUser) => publicUser.id != user.uid)
              .map(
                (publicUser) => publicUser.copyWith(
                  isFollowing: _followingIds.contains(publicUser.id),
                ),
              )
              .toList();
          notifyListeners();
        }),
      );
      try {
        _followingIds = await _repository.getFollowingIds();
        _publicUsers = _publicUsers
            .map(
              (publicUser) => publicUser.copyWith(
                isFollowing: _followingIds.contains(publicUser.id),
              ),
            )
            .toList();
        _friendsFeed = await _repository.loadFriendsFeed();
      } catch (error) {
        _error = error.toString();
      }
      unawaited(_initializePurchases());
    }
    _initializing = false;
    notifyListeners();
  }

  Future<void> signInWithGoogle() => _run(_repository.signInWithGoogle);
  Future<void> signInWithEmail({
    required String email,
    required String password,
  }) =>
      _run(() => _repository.signInWithEmail(email: email, password: password));
  Future<void> registerWithEmail({
    required String email,
    required String password,
  }) => _run(
    () => _repository.registerWithEmail(email: email, password: password),
  );
  Future<void> sendPasswordResetEmail(String email) =>
      _run(() => _repository.sendPasswordResetEmail(email));
  bool get currentUserUsesPassword => _repository.currentUserUsesPassword;
  Future<void> signOut() => _run(_repository.signOut);
  Future<void> savePhoto(File file) =>
      _run(() => _savePhoto(file, DateTime.now()));
  Future<void> savePhotoAt(File file, DateTime capturedAt) =>
      _run(() => _savePhoto(file, capturedAt));

  Future<void> ensureOwnPhotosLocal() async {
    final ownerId = _repository.currentAuthUser?.uid;
    if (ownerId == null) return;
    final generation = ++_photoCacheGeneration;
    final prepared = await _photoCache.prepareOwnPhotos(_photos);
    if (generation != _photoCacheGeneration ||
        _repository.currentAuthUser?.uid != ownerId) {
      return;
    }
    _photos = prepared;
    notifyListeners();
  }

  Future<void> saveImportedPhotos(
    Iterable<PhotoImportItem> items, {
    void Function(int completed, int total)? onProgress,
  }) => _run(() async {
    final imported = items.toList(growable: false);
    var completed = 0;
    for (
      var start = 0;
      start < imported.length;
      start += AppConstants.transferBatchSize
    ) {
      final end = (start + AppConstants.transferBatchSize).clamp(
        0,
        imported.length,
      );
      await Future.wait([
        for (final item in imported.sublist(start, end))
          _savePhoto(item.file, item.capturedAt),
      ]);
      completed = end;
      onProgress?.call(completed, imported.length);
    }
  });

  Future<void> deletePhoto(DailyPhoto photo) => _run(() async {
    final hasRemoteCopy =
        (photo.storagePath != null && photo.storagePath!.isNotEmpty) ||
        photo.imageUrl.startsWith('http');
    if (!offlineMode && hasRemoteCopy) {
      await _repository.deletePhoto(photo);
    }
    await _photoCache.deleteLocal(photo);
    _photos = _photos.where((item) => item.id != photo.id).toList();
    notifyListeners();
  });

  Future<void> deleteAllPhotos() => _run(() async {
    final photos = _photos;
    if (!offlineMode) {
      await _repository.deleteAllPhotos();
    }
    await Future.wait(photos.map(_photoCache.deleteLocal));
    _photos = const [];
    notifyListeners();
  });

  Future<RealignPhotosResult> realignAllPhotos(
    FaceAlignmentService alignmentService, {
    void Function(int completed, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (_busy || _photos.isEmpty || _repository.currentAuthUser == null) {
      return const RealignPhotosResult(
        total: 0,
        realigned: 0,
        skippedNoFace: 0,
        failed: 0,
      );
    }
    _busy = true;
    _error = null;
    notifyListeners();
    try {
      final ordered = [..._photos]
        ..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
      await alignmentService.saveAlignmentAlgorithm(
        FaceAlignmentAlgorithm.eyeAnchor,
      );
      var completed = 0;
      var realigned = 0;
      var skippedNoFace = 0;
      var failed = 0;
      var cancelled = false;
      FacePose? latestCanonicalPose;

      for (final photo in ordered) {
        if (isCancelled?.call() == true) {
          cancelled = true;
          break;
        }
        File? tempAlignedFile;
        try {
          final localSource = await _photoCache.ensureLocal(photo);
          final result = await alignmentService.alignWithMetadata(
            localSource.path,
            mirrorImage: false,
            algorithm: FaceAlignmentAlgorithm.eyeAnchor,
            referenceOverride: const FaceReference.generic(),
          );
          tempAlignedFile = result.file;
          if (!offlineMode) {
            await _repository.savePhoto(result.file, photo.capturedAt);
          }
          final updated = await _photoCache.replaceOwnPhoto(
            existing: photo,
            source: result.file,
          );
          final localPath = updated.localPath;
          if (localPath != null) {
            await _evictFileImage(localPath);
          }
          _upsertLocalPhoto(updated);
          realigned++;
          if (result.pose.hasLandmarks) {
            latestCanonicalPose = result.pose;
          }
        } on FaceNotFoundException {
          skippedNoFace++;
        } catch (_) {
          failed++;
        } finally {
          try {
            if (tempAlignedFile != null && await tempAlignedFile.exists()) {
              await tempAlignedFile.delete();
            }
          } catch (_) {}
          completed++;
          onProgress?.call(completed, ordered.length);
        }
      }

      if (latestCanonicalPose != null) {
        await alignmentService.saveReference(latestCanonicalPose);
      }

      return RealignPhotosResult(
        total: ordered.length,
        realigned: realigned,
        skippedNoFace: skippedNoFace,
        failed: failed,
        cancelled: cancelled,
      );
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> _evictFileImage(String path) async {
    try {
      await FileImage(File(path)).evict();
    } catch (_) {
      // Headless unit tests without a Flutter binding have no image cache.
    }
  }

  Future<void> setOfflineMode(bool enabled) async {
    if (offlineMode == enabled) return;
    _offlineModeFallback = enabled;
    await _preferences?.setBool(AppConstants.offlineModeKey, enabled);

    if (enabled) {
      _feed = const [];
      _friendsFeed = const [];
      _publicUsers = const [];
      notifyListeners();

      final authUser = _repository.currentAuthUser;
      if (authUser == null) return;

      await _run(() async {
        final generation = ++_photoCacheGeneration;
        var currentPhotos = _photos;
        if (currentPhotos.isEmpty) {
          try {
            currentPhotos = await _repository
                .watchMyPhotos()
                .first
                .timeout(AppConstants.transferRequestTimeout);
          } catch (_) {
            currentPhotos = await _photoCache.loadLocalPhotos(authUser.uid);
          }
        }
        await _cancelDataSubscriptions();
        final merged = await _photoCache.mergeWithLocalPhotos(
          currentPhotos,
          authUser.uid,
        );
        final prepared = await _photoCache.prepareOwnPhotos(merged);
        if (generation != _photoCacheGeneration ||
            _repository.currentAuthUser?.uid != authUser.uid) {
          return;
        }
        _photos = prepared;
        notifyListeners();
      });
      return;
    }

    notifyListeners();
    await _onAuthChanged(_repository.currentAuthUser);
  }

  Future<void> setPublic(bool value) async {
    final previous = _user;
    if (previous == null) return;
    _user = previous.copyWith(isPublic: value);
    notifyListeners();
    try {
      await _repository.updateVisibility(value);
    } catch (_) {
      _user = previous;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> toggleFollow(String userId) async {
    final currentUser = _user;
    if (currentUser == null || currentUser.id == userId) return;
    final wasFollowing = _followingIds.contains(userId);
    final updatedFollowing = {..._followingIds};
    if (wasFollowing) {
      updatedFollowing.remove(userId);
    } else {
      updatedFollowing.add(userId);
    }
    _followingIds = updatedFollowing;
    _publicUsers = _publicUsers
        .map(
          (publicUser) => publicUser.id == userId
              ? publicUser.copyWith(isFollowing: !wasFollowing)
              : publicUser,
        )
        .toList();
    notifyListeners();
    try {
      await _repository.toggleFollow(userId);
      _friendsFeed = await _repository.loadFriendsFeed();
      notifyListeners();
    } catch (error) {
      _followingIds = wasFollowing
          ? {..._followingIds, userId}
          : ({..._followingIds}..remove(userId));
      _publicUsers = _publicUsers
          .map(
            (publicUser) => publicUser.id == userId
                ? publicUser.copyWith(isFollowing: wasFollowing)
                : publicUser,
          )
          .toList();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> deleteAccount({String? password}) => _run(() async {
    final photos = _photos;
    await _repository.deleteAccount(password: password);
    await Future.wait(photos.map(_photoCache.deleteLocal));
  });

  void _setOwnPhotos(List<DailyPhoto> photos, String ownerId) {
    final generation = ++_photoCacheGeneration;
    final previousById = {for (final photo in _photos) photo.id: photo};
    final cloudIds = <String>{};
    final updated = <DailyPhoto>[];

    for (final photo in photos) {
      cloudIds.add(photo.id);
      final previous = previousById[photo.id];
      final reusableLocalPath = previous != null &&
              (previous.imageUrl == photo.imageUrl ||
                  !previous.imageUrl.startsWith('http'))
          ? previous.localPath
          : null;
      final localPath = photo.localPath ?? reusableLocalPath;
      updated.add(
        localPath != null ? photo.copyWith(localPath: localPath) : photo,
      );
    }

    for (final existing in _photos) {
      if (cloudIds.contains(existing.id)) continue;
      if (!existing.imageUrl.startsWith('http') &&
          (existing.storagePath == null || existing.storagePath!.isEmpty)) {
        updated.add(existing);
      }
    }

    updated.sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
    _photos = updated;
    notifyListeners();
    unawaited(_prepareOwnPhotos(photos, ownerId, generation));
  }

  Future<void> _prepareOwnPhotos(
    List<DailyPhoto> photos,
    String ownerId,
    int generation,
  ) async {
    final merged = await _photoCache.mergeWithLocalPhotos(photos, ownerId);
    final prepared = await _photoCache.prepareOwnPhotos(merged);
    if (generation != _photoCacheGeneration ||
        _repository.currentAuthUser?.uid != ownerId) {
      return;
    }
    _photos = prepared;
    notifyListeners();
  }

  Future<void> _savePhoto(File file, DateTime capturedAt) async {
    final authUser = _repository.currentAuthUser;
    if (authUser == null) throw StateError('Authentication required');
    final ownerId = authUser.uid;
    final currentUser = _user;
    final localPhoto = await _photoCache.cacheOwnPhoto(
      source: file,
      ownerId: ownerId,
      capturedAt: capturedAt,
      ownerName: currentUser?.displayName ?? authUser.displayName ?? '',
      ownerAvatarUrl: currentUser?.photoUrl ?? authUser.photoURL,
      isPublic: !offlineMode &&
          (currentUser?.isPublic ?? AppConstants.defaultPublicPhotos),
    );
    _upsertLocalPhoto(localPhoto);
    if (!offlineMode) {
      await _repository.savePhoto(file, capturedAt);
    }
    try {
      await _notificationService?.skipTodayForPhoto(capturedAt);
    } catch (_) {
      // A reminder scheduling failure must not make a saved photo look failed.
    }
  }

  void _upsertLocalPhoto(DailyPhoto photo) {
    final updated = [
      photo,
      for (final existing in _photos)
        if (existing.id != photo.id) existing,
    ]..sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
    _photos = updated;
    notifyListeners();
  }

  Future<void> _cacheUser(AppUser user) async {
    await _preferences?.setString(
      '${AppConstants.cachedUserKeyPrefix}${user.id}',
      jsonEncode({
        'id': user.id,
        'displayName': user.displayName,
        'email': user.email,
        'photoUrl': user.photoUrl,
        'isPublic': user.isPublic,
        'trialStartedAt': user.trialStartedAt.toUtc().toIso8601String(),
        'premiumUntil': user.premiumUntil?.toUtc().toIso8601String(),
      }),
    );
  }

  AppUser _loadCachedUser(auth.User authUser) {
    final raw = _preferences?.getString(
      '${AppConstants.cachedUserKeyPrefix}${authUser.uid}',
    );
    if (raw != null && raw.isNotEmpty) {
      try {
        final data = jsonDecode(raw);
        if (data is Map<String, dynamic>) {
          final trialStartedAt = DateTime.tryParse(
            data['trialStartedAt'] as String? ?? '',
          )?.toLocal();
          final premiumUntilRaw = data['premiumUntil'] as String?;
          return AppUser(
            id: data['id'] as String? ?? authUser.uid,
            displayName: data['displayName'] as String? ?? '',
            email: data['email'] as String? ?? (authUser.email ?? ''),
            photoUrl: data['photoUrl'] as String?,
            isPublic:
                data['isPublic'] as bool? ?? AppConstants.defaultPublicPhotos,
            trialStartedAt: trialStartedAt ?? DateTime.now(),
            premiumUntil: premiumUntilRaw != null
                ? DateTime.tryParse(premiumUntilRaw)?.toLocal()
                : null,
          );
        }
      } catch (_) {
        // Fall back to basic auth user info when cached JSON is corrupted.
      }
    }

    DateTime? creationTime;
    try {
      creationTime = authUser.metadata.creationTime;
    } catch (_) {
      // Some test mocks may not implement UserMetadata.
    }
    final fallbackName =
        authUser.displayName ??
        authUser.email?.split('@').first ??
        AppConstants.appName;
    return AppUser(
      id: authUser.uid,
      displayName: fallbackName,
      email: authUser.email ?? '',
      photoUrl: authUser.photoURL,
      isPublic: AppConstants.defaultPublicPhotos,
      trialStartedAt: creationTime ?? DateTime.now(),
    );
  }

  Future<bool> buyPremium() async {
    final service = _purchaseService;
    final product = _premiumProduct;
    if (service == null || product == null || _purchaseBusy) return false;
    _purchaseBusy = true;
    notifyListeners();
    try {
      return await service.buy(product);
    } finally {
      _purchaseBusy = false;
      notifyListeners();
    }
  }

  Future<void> restorePurchases() async {
    final service = _purchaseService;
    if (service == null || _purchaseBusy) return;
    _purchaseBusy = true;
    notifyListeners();
    try {
      await service.restore();
    } finally {
      _purchaseBusy = false;
      notifyListeners();
    }
  }

  Future<void> setPremiumTestEnabled(bool enabled) async {
    if (!isPremiumTestAccount) return;
    await _preferences?.setBool(AppConstants.premiumTestOverrideKey, enabled);
    notifyListeners();
  }

  Future<void> toggleLike(String photoId) =>
      _run(() => _repository.toggleLike(photoId), showBusy: false);

  Future<void> _run(
    Future<void> Function() action, {
    bool showBusy = true,
  }) async {
    if (showBusy) {
      _busy = true;
      _error = null;
      notifyListeners();
    }
    try {
      await action();
    } catch (error) {
      _error = error.toString();
      rethrow;
    } finally {
      if (showBusy) {
        _busy = false;
        notifyListeners();
      }
    }
  }

  Future<void> _cancelDataSubscriptions() async {
    if (_subscriptions.length <= 1) return;
    final dataSubscriptions = _subscriptions.skip(1).toList();
    _subscriptions.removeRange(1, _subscriptions.length);
    for (final subscription in dataSubscriptions) {
      await subscription.cancel();
    }
  }

  Future<void> _initializePurchases() async {
    final service = _purchaseService;
    if (service == null) return;
    if (!_purchasesInitialized) {
      _purchasesInitialized = true;
      _purchaseSubscription = service.purchases.listen(_handlePurchases);
    }
    try {
      _premiumProduct = await service.loadPremiumProduct();
      notifyListeners();
    } catch (_) {
      // The store can be unavailable during startup or before Play setup.
    }
  }

  Future<void> _handlePurchases(List<PurchaseDetails> purchases) async {
    final service = _purchaseService;
    if (service == null) return;
    for (final purchase in purchases) {
      if (purchase.productID != AppConstants.premiumProductId) continue;
      try {
        if (purchase.status == PurchaseStatus.purchased ||
            purchase.status == PurchaseStatus.restored) {
          await service.verify(purchase);
        }
      } catch (error) {
        _error = error.toString();
        notifyListeners();
      } finally {
        if (purchase.pendingCompletePurchase) {
          await service.complete(purchase);
        }
      }
    }
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_purchaseSubscription?.cancel() ?? Future<void>.value());
    super.dispose();
  }
}
