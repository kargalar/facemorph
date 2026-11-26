import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../config/app_constants.dart';
import '../../domain/models/daily_photo.dart';

class PhotoCacheException implements Exception {
  const PhotoCacheException(this.message);

  final String message;

  @override
  String toString() => message;
}

class PhotoCacheService {
  PhotoCacheService({
    Future<Directory> Function()? rootDirectory,
    http.Client Function()? clientFactory,
  }) : _rootDirectory = rootDirectory ?? getApplicationSupportDirectory,
       _clientFactory = clientFactory ?? http.Client.new;

  static const _directoryName = 'photos';
  static const _manifestFileName = 'manifest.json';
  static const _localUploadMarker = 'local-upload';
  static const _maxAttempts = 3;
  static const _retryDelay = Duration(milliseconds: 300);
  final Future<Directory> Function() _rootDirectory;
  final http.Client Function() _clientFactory;
  final _inFlight = <String, Future<File>>{};
  final _manifestLocks = <String, Future<void>>{};

  Future<List<DailyPhoto>> prepareOwnPhotos(List<DailyPhoto> photos) async {
    if (photos.isEmpty) return const [];
    final prepared = <DailyPhoto>[];
    for (
      var start = 0;
      start < photos.length;
      start += AppConstants.transferBatchSize
    ) {
      final end = (start + AppConstants.transferBatchSize).clamp(
        0,
        photos.length,
      );
      prepared.addAll(
        await Future.wait(photos.sublist(start, end).map(_prepareOwnPhoto)),
      );
    }
    final byOwner = <String, List<DailyPhoto>>{};
    for (final photo in prepared) {
      byOwner.putIfAbsent(photo.ownerId, () => []).add(photo);
    }
    for (final entry in byOwner.entries) {
      await _saveManifestPhotos(entry.key, entry.value);
    }
    return prepared;
  }

  Future<List<DailyPhoto>> loadLocalPhotos(String ownerId) async {
    return _withManifestLock(ownerId, () async {
      final directory = await _ownerDirectory(ownerId, create: false);
      final manifestEntries = await _readManifest(ownerId);
      final photos = <DailyPhoto>[];
      final knownTargetNames = <String>{};

      for (final entry in manifestEntries) {
        final target = await _targetFile(ownerId, entry.id, create: false);
        knownTargetNames.add(_safe(entry.id));
        if (await _isUsable(target)) {
          photos.add(entry.copyWith(localPath: target.path));
        } else if (!_isLocalOnly(entry)) {
          photos.add(entry);
        }
      }

      if (await directory.exists()) {
        await for (final entity in directory.list(followLinks: false)) {
          if (entity is! File || !entity.path.toLowerCase().endsWith('.jpg')) {
            continue;
          }
          final fileName = entity.uri.pathSegments.last;
          final baseName = fileName.substring(0, fileName.length - 4);
          if (knownTargetNames.contains(baseName)) continue;
          if (!await _isUsable(entity)) continue;

          final marker = File('${entity.path}.source');
          var imageUrl = entity.path;
          if (await marker.exists()) {
            final markerValue = (await marker.readAsString()).trim();
            if (markerValue.isNotEmpty && markerValue != _localUploadMarker) {
              imageUrl = markerValue;
            }
          }
          final capturedAt =
              _capturedAtFromFileName(baseName) ?? await entity.lastModified();
          photos.add(
            DailyPhoto(
              id: baseName,
              ownerId: ownerId,
              ownerName: '',
              ownerAvatarUrl: null,
              imageUrl: imageUrl,
              capturedAt: capturedAt,
              isPublic: false,
              likeCount: 0,
              localPath: entity.path,
              isOwned: true,
            ),
          );
        }
      }

      photos.sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
      return photos;
    });
  }

  Future<List<DailyPhoto>> mergeWithLocalPhotos(
    List<DailyPhoto> cloudPhotos,
    String ownerId,
  ) async {
    final localPhotos = await loadLocalPhotos(ownerId);
    final cloudIds = <String>{};
    final merged = <DailyPhoto>[];

    for (final cloudPhoto in cloudPhotos) {
      cloudIds.add(cloudPhoto.id);
      final existing = await _existingLocalFile(cloudPhoto);
      merged.add(
        existing != null
            ? cloudPhoto.copyWith(localPath: existing.path)
            : cloudPhoto,
      );
    }

    for (final local in localPhotos) {
      if (cloudIds.contains(local.id)) continue;
      if (_isLocalOnly(local)) {
        merged.add(local);
      }
    }

    merged.sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
    return merged;
  }

  Future<List<String>> sourcesForExport(List<DailyPhoto> photos) async {
    final sources = <String>[];
    for (
      var start = 0;
      start < photos.length;
      start += AppConstants.transferBatchSize
    ) {
      final end = (start + AppConstants.transferBatchSize).clamp(
        0,
        photos.length,
      );
      sources.addAll(
        await Future.wait(photos.sublist(start, end).map(_sourceForExport)),
      );
    }
    return sources;
  }

  Future<File> ensureLocal(DailyPhoto photo) async {
    final key = '${photo.ownerId}|${photo.id}|${photo.imageUrl}';
    final pending = _inFlight[key];
    if (pending != null) return pending;
    final future = _ensureLocal(photo);
    _inFlight[key] = future;
    unawaited(
      future.then<void>(
        (_) => _inFlight.remove(key),
        onError: (Object _, StackTrace _) => _inFlight.remove(key),
      ),
    );
    return future;
  }

  Future<File> _ensureLocal(DailyPhoto photo) async {
    final existingPath = photo.localPath;
    if (existingPath != null) {
      final existing = File(existingPath);
      if (await _isUsable(existing)) return existing;
    }

    final target = await _targetFile(photo.ownerId, photo.id);
    final marker = File('${target.path}.source');
    if (await _isUsable(target)) {
      if (!await marker.exists()) return target;
      final markerValue = await marker.readAsString();
      if (markerValue == _localUploadMarker) {
        if (photo.imageUrl.startsWith('http')) {
          await marker.writeAsString(photo.imageUrl, flush: true);
        }
        return target;
      }
      if (markerValue == photo.imageUrl) {
        return target;
      }
    }

    if (photo.imageUrl.isEmpty) {
      throw const PhotoCacheException('Photo has no source URL.');
    }
    if (!photo.imageUrl.startsWith('http')) {
      final source = File(photo.imageUrl);
      if (!await _isUsable(source)) {
        throw const PhotoCacheException('Local photo file is missing.');
      }
      if (source.absolute.path != target.absolute.path) {
        await source.copy(target.path);
      }
      await marker.writeAsString(_localUploadMarker, flush: true);
      return target;
    }

    await _download(photo.imageUrl, target, marker);
    return target;
  }

  Future<DailyPhoto> cacheOwnPhoto({
    required File source,
    required String ownerId,
    required DateTime capturedAt,
    String ownerName = '',
    String? ownerAvatarUrl,
    bool isPublic = false,
  }) async {
    final photoId = '${ownerId}_${_dayKey(capturedAt)}';
    final target = await _targetFile(ownerId, photoId);
    if (source.absolute.path != target.absolute.path) {
      await source.copy(target.path);
    }
    await File(
      '${target.path}.source',
    ).writeAsString(_localUploadMarker, flush: true);
    final photo = DailyPhoto(
      id: photoId,
      ownerId: ownerId,
      ownerName: ownerName,
      ownerAvatarUrl: ownerAvatarUrl,
      imageUrl: target.path,
      capturedAt: capturedAt,
      isPublic: isPublic,
      likeCount: 0,
      localPath: target.path,
      isOwned: true,
    );
    await _withManifestLock(ownerId, () async {
      final existing = await _readManifest(ownerId);
      final updated = [
        photo,
        for (final entry in existing)
          if (entry.id != photo.id) entry,
      ]..sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
      await _writeManifest(ownerId, updated);
    });
    return photo;
  }

  Future<DailyPhoto> replaceOwnPhoto({
    required DailyPhoto existing,
    required File source,
  }) async {
    final target = await _targetFile(existing.ownerId, existing.id);
    if (source.absolute.path != target.absolute.path) {
      final temp = File('${target.path}.realign');
      try {
        await source.copy(temp.path);
        if (await target.exists()) await target.delete();
        await temp.rename(target.path);
      } catch (_) {
        if (await temp.exists()) await temp.delete();
        rethrow;
      }
    }
    await File(
      '${target.path}.source',
    ).writeAsString(_localUploadMarker, flush: true);
    final updated = DailyPhoto(
      id: existing.id,
      ownerId: existing.ownerId,
      ownerName: existing.ownerName,
      ownerAvatarUrl: existing.ownerAvatarUrl,
      imageUrl: target.path,
      storagePath: existing.storagePath,
      capturedAt: existing.capturedAt,
      isPublic: existing.isPublic,
      likeCount: existing.likeCount,
      isLiked: existing.isLiked,
      localPath: target.path,
      isOwned: true,
    );
    await _withManifestLock(existing.ownerId, () async {
      final existingManifest = await _readManifest(existing.ownerId);
      final nextManifest = [
        updated,
        for (final entry in existingManifest)
          if (entry.id != updated.id) entry,
      ]..sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
      await _writeManifest(existing.ownerId, nextManifest);
    });
    return updated;
  }

  Future<void> deleteLocal(DailyPhoto photo) async {
    final target = await _targetFile(photo.ownerId, photo.id, create: false);
    for (final file in [
      target,
      File('${target.path}.source'),
      File('${target.path}.part'),
    ]) {
      if (await file.exists()) await file.delete();
    }
    await _withManifestLock(photo.ownerId, () async {
      final existing = await _readManifest(photo.ownerId);
      if (existing.isEmpty) return;
      final remaining = existing
          .where((entry) => entry.id != photo.id)
          .toList(growable: false);
      if (remaining.length != existing.length) {
        await _writeManifest(photo.ownerId, remaining);
      }
    });
  }

  Future<DailyPhoto> _prepareOwnPhoto(DailyPhoto photo) async {
    try {
      final file = await ensureLocal(photo);
      return photo.copyWith(localPath: file.path);
    } catch (_) {
      // The UI can still show the cloud fallback while the cache retries on a
      // later Firestore update or during export.
      return photo;
    }
  }

  Future<String> _sourceForExport(DailyPhoto photo) async {
    if (!photo.isOwned) return photo.source;
    return (await ensureLocal(photo)).path;
  }

  Future<File?> _existingLocalFile(DailyPhoto photo) async {
    final existingPath = photo.localPath;
    if (existingPath != null) {
      final existing = File(existingPath);
      if (await _isUsable(existing)) return existing;
    }

    final target = await _targetFile(photo.ownerId, photo.id, create: false);
    if (!await _isUsable(target)) return null;

    final marker = File('${target.path}.source');
    if (!await marker.exists()) return target;
    final markerValue = await marker.readAsString();
    if (markerValue == _localUploadMarker || markerValue == photo.imageUrl) {
      return target;
    }
    return null;
  }

  Future<Directory> _ownerDirectory(
    String ownerId, {
    bool create = true,
  }) async {
    final root = await _rootDirectory();
    final directory = Directory(
      '${root.path}${Platform.pathSeparator}$_directoryName${Platform.pathSeparator}${_safe(ownerId)}',
    );
    if (create) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  Future<File> _targetFile(
    String ownerId,
    String photoId, {
    bool create = true,
  }) async {
    final directory = await _ownerDirectory(ownerId, create: create);
    return File(
      '${directory.path}${Platform.pathSeparator}${_safe(photoId)}.jpg',
    );
  }

  Future<File> _manifestFile(String ownerId, {bool create = false}) async {
    final directory = await _ownerDirectory(ownerId, create: create);
    return File('${directory.path}${Platform.pathSeparator}$_manifestFileName');
  }

  Future<void> _saveManifestPhotos(
    String ownerId,
    List<DailyPhoto> photos,
  ) => _withManifestLock(ownerId, () async {
    final existing = await _readManifest(ownerId);
    final byId = <String, DailyPhoto>{
      for (final photo in photos) photo.id: photo,
    };
    for (final entry in existing) {
      if (!byId.containsKey(entry.id) && _isLocalOnly(entry)) {
        byId[entry.id] = entry;
      }
    }
    final merged = byId.values.toList()
      ..sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
    await _writeManifest(ownerId, merged);
  });

  Future<List<DailyPhoto>> _readManifest(String ownerId) async {
    final file = await _manifestFile(ownerId);
    if (!await file.exists()) return const [];
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return const [];
      final rawPhotos = decoded['photos'];
      if (rawPhotos is! List) return const [];
      return [
        for (final item in rawPhotos)
          if (item is Map<String, dynamic>)
            ?_photoFromJson(item, fallbackOwnerId: ownerId),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _writeManifest(String ownerId, List<DailyPhoto> photos) async {
    final file = await _manifestFile(ownerId, create: true);
    final payload = jsonEncode({
      'version': 1,
      'photos': [for (final photo in photos) _photoToJson(photo)],
    });
    await file.writeAsString(payload, flush: true);
  }

  Future<T> _withManifestLock<T>(
    String ownerId,
    Future<T> Function() action,
  ) {
    final previous = _manifestLocks[ownerId] ?? Future<void>.value();
    final completer = Completer<void>();
    final current = completer.future;
    _manifestLocks[ownerId] = current;
    return previous
        .catchError((Object _, StackTrace _) {})
        .then((_) => action())
        .whenComplete(() {
          if (identical(_manifestLocks[ownerId], current)) {
            _manifestLocks.remove(ownerId);
          }
          completer.complete();
        });
  }

  Future<void> _download(String source, File target, File marker) async {
    final partial = File('${target.path}.part');
    Object? lastError;
    for (var attempt = 1; attempt <= _maxAttempts; attempt++) {
      final client = _clientFactory();
      try {
        final response = await client
            .send(http.Request('GET', Uri.parse(source)))
            .timeout(AppConstants.transferRequestTimeout);
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw PhotoCacheException(
            'Could not download photo: ${response.statusCode}',
          );
        }
        final sink = partial.openWrite();
        try {
          await response.stream
              .timeout(AppConstants.transferRequestTimeout)
              .pipe(sink);
        } finally {
          await sink.close();
        }
        if (await target.exists()) await target.delete();
        await partial.rename(target.path);
        await marker.writeAsString(source, flush: true);
        return;
      } on TimeoutException catch (error) {
        lastError = error;
      } on SocketException catch (error) {
        lastError = error;
      } on http.ClientException catch (error) {
        lastError = error;
      } finally {
        client.close();
        if (await partial.exists()) await partial.delete();
      }
      if (attempt < _maxAttempts) {
        await Future<void>.delayed(_retryDelay);
      }
    }
    throw PhotoCacheException(
      'Could not cache photo after $_maxAttempts attempts: $lastError',
    );
  }

  static bool _isLocalOnly(DailyPhoto photo) =>
      !photo.imageUrl.startsWith('http') &&
      (photo.storagePath == null || photo.storagePath!.isEmpty);

  static Map<String, dynamic> _photoToJson(DailyPhoto photo) => {
    'id': photo.id,
    'ownerId': photo.ownerId,
    'ownerName': photo.ownerName,
    'ownerAvatarUrl': photo.ownerAvatarUrl,
    'imageUrl': photo.imageUrl,
    'storagePath': photo.storagePath,
    'capturedAt': photo.capturedAt.toUtc().toIso8601String(),
    'isPublic': photo.isPublic,
    'likeCount': photo.likeCount,
    'isLiked': photo.isLiked,
    'isOwned': photo.isOwned,
  };

  static DailyPhoto? _photoFromJson(
    Map<String, dynamic> map, {
    String? fallbackOwnerId,
  }) {
    final id = map['id'];
    final capturedAtRaw = map['capturedAt'];
    if (id is! String || id.isEmpty || capturedAtRaw is! String) return null;
    final capturedAt = DateTime.tryParse(capturedAtRaw)?.toLocal();
    if (capturedAt == null) return null;
    final ownerId = map['ownerId'] as String? ?? fallbackOwnerId ?? '';
    return DailyPhoto(
      id: id,
      ownerId: ownerId,
      ownerName: map['ownerName'] as String? ?? '',
      ownerAvatarUrl: map['ownerAvatarUrl'] as String?,
      imageUrl: map['imageUrl'] as String? ?? '',
      storagePath: map['storagePath'] as String?,
      capturedAt: capturedAt,
      isPublic: map['isPublic'] as bool? ?? AppConstants.defaultPublicPhotos,
      likeCount: (map['likeCount'] as num?)?.toInt() ?? 0,
      isLiked: map['isLiked'] as bool? ?? false,
      isOwned: map['isOwned'] as bool? ?? true,
    );
  }

  static DateTime? _capturedAtFromFileName(String baseName) {
    final match = RegExp(r'_(\d{4})-(\d{2})-(\d{2})$').firstMatch(baseName);
    if (match == null) return null;
    final year = int.tryParse(match.group(1)!);
    final month = int.tryParse(match.group(2)!);
    final day = int.tryParse(match.group(3)!);
    if (year == null || month == null || day == null) return null;
    final date = DateTime(year, month, day);
    return date.year == year && date.month == month && date.day == day
        ? date
        : null;
  }

  static Future<bool> _isUsable(File file) async {
    return await file.exists() && await file.length() > 0;
  }

  static String _safe(String value) =>
      value.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');

  static String _dayKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
