// lib/core/sync/firebase_sync_service.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:arina_cave/core/database/app_database.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:drift/drift.dart' as drift;
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

enum SyncStrategy { lowBandwidth, offlineFirst, adaptive }

class DeviceProfile {
  final bool isLowRam;
  final int availableStorageMB;
  final String networkType;
  final double batteryLevel;

  DeviceProfile({
    required this.isLowRam,
    required this.availableStorageMB,
    required this.networkType,
    required this.batteryLevel,
  });
}

class ArinaFirebaseSyncService {
  final fs.FirebaseFirestore _firestore = fs.FirebaseFirestore.instance;
  final Connectivity _connectivity = Connectivity();
  final Battery _battery = Battery();
  final DeviceInfoPlugin _deviceInfo = DeviceInfoPlugin();

  final AppDatabase _localDb;
  DateTime? _lastSyncTime;
  late final Future<void> _initFuture;

  ArinaFirebaseSyncService(this._localDb) {
    _initFuture = _loadLastSyncTime();
  }

  static int _safeInt(dynamic val, [int fallback = 0]) {
    if (val is num) return val.toInt();
    if (val is String) return int.tryParse(val) ?? fallback;
    return fallback;
  }

  static DateTime _safeDate(dynamic val) {
    if (val is fs.Timestamp) return val.toDate();
    if (val is DateTime) return val;
    if (val is int) return DateTime.fromMillisecondsSinceEpoch(val);
    if (val is String && val.isNotEmpty) {
      return DateTime.tryParse(val) ?? DateTime.now();
    }
    return DateTime.now();
  }

  dynamic _sanitizeForJson(dynamic value) {
    if (value == null || value is num || value is String || value is bool) {
      return value;
    }
    if (value is fs.Timestamp) {
      return value.toDate().toIso8601String();
    }
    if (value is DateTime) {
      return value.toIso8601String();
    }
    if (value is fs.GeoPoint) {
      return {'latitude': value.latitude, 'longitude': value.longitude};
    }
    if (value is fs.DocumentReference) {
      return value.path;
    }
    if (value is List) {
      return value.map(_sanitizeForJson).toList();
    }
    if (value is Map) {
      return value.map(
        (key, val) => MapEntry(key.toString(), _sanitizeForJson(val)),
      );
    }
    return value.toString();
  }

  Future<void> _loadLastSyncTime() async {
    if (kIsWeb) return;
    try {
      final prefs = await getApplicationDocumentsDirectory();
      final syncFile = File('${prefs.path}/last_sync.txt');
      if (await syncFile.exists()) {
        final content = await syncFile.readAsString();
        _lastSyncTime = DateTime.tryParse(content.trim());
      }
    } catch (_) {}
  }

  Future<void> _saveLastSyncTime() async {
    _lastSyncTime = DateTime.now();
    if (kIsWeb) return;
    try {
      final prefs = await getApplicationDocumentsDirectory();
      final syncFile = File('${prefs.path}/last_sync.txt');
      await syncFile.writeAsString(_lastSyncTime!.toIso8601String());
    } catch (_) {}
  }

  Future<void> syncUserData(
    String userId, {
    SyncStrategy strategy = SyncStrategy.adaptive,
  }) async {
    if (userId.trim().isEmpty) return;
    await _initFuture;

    try {
      final connectivityResult = await _connectivity.checkConnectivity();
      final deviceProfile = await _getDeviceProfile(connectivityResult);

      if (connectivityResult.contains(ConnectivityResult.none)) {
        await _generateOfflineInsights(userId);
        return;
      }

      switch (strategy) {
        case SyncStrategy.lowBandwidth:
          await _syncLowBandwidth(userId, deviceProfile);
          break;
        case SyncStrategy.offlineFirst:
          await _syncOfflineFirst(userId);
          break;
        case SyncStrategy.adaptive:
          await _syncAdaptive(userId, connectivityResult, deviceProfile);
          break;
      }

      await _saveLastSyncTime();
    } catch (e) {
      await _storeFailedSync(userId, e.toString());
    }
  }

  Future<DeviceProfile> _getDeviceProfile([
    List<ConnectivityResult>? cachedConnectivity,
  ]) async {
    double batteryLevel = 100.0;
    try {
      batteryLevel = (await _battery.batteryLevel).toDouble();
    } catch (_) {}

    List<ConnectivityResult> connectivityResult = cachedConnectivity ?? [];
    if (connectivityResult.isEmpty) {
      try {
        connectivityResult = await _connectivity.checkConnectivity();
      } catch (_) {}
    }

    bool isLowRam = false;
    if (!kIsWeb) {
      try {
        if (defaultTargetPlatform == TargetPlatform.android) {
          final androidInfo = await _deviceInfo.androidInfo;
          final features = androidInfo.systemFeatures;
          isLowRam =
              features.contains('android.hardware.ram.low') ||
              features.contains('low_ram');
        } else if (defaultTargetPlatform == TargetPlatform.iOS) {
          final iosInfo = await _deviceInfo.iosInfo;
          final model = iosInfo.utsname.machine.toLowerCase();
          isLowRam = model.contains('iphone7') || model.contains('iphone8');
        }
      } catch (_) {
        isLowRam = true;
      }
    }

    return DeviceProfile(
      isLowRam: isLowRam,
      availableStorageMB: 200,
      networkType: connectivityResult.toString(),
      batteryLevel: batteryLevel,
    );
  }

  Future<void> _syncAdaptive(
    String userId,
    List<ConnectivityResult> connectivityResult,
    DeviceProfile profile,
  ) async {
    if (connectivityResult.contains(ConnectivityResult.none)) {
      await _generateOfflineInsights(userId);
      return;
    }

    if (profile.isLowRam || profile.batteryLevel < 20) {
      await _syncInMicroBatches(userId);
    } else if (connectivityResult.contains(ConnectivityResult.mobile)) {
      await _syncCompressed(userId);
    } else {
      await _syncFull(userId);
    }
  }

  Future<void> _syncLowBandwidth(String userId, DeviceProfile profile) async {
    await _syncEssentialData(userId);
    final weekAgo = DateTime.now().subtract(const Duration(days: 7));
    await _syncPostsSince(userId, weekAgo);
  }

  Future<void> _syncOfflineFirst(String userId) async {
    await _uploadLocalChanges(userId);
    await _syncEssentialData(userId);
  }

  Future<void> _syncInMicroBatches(String userId) async {
    const batchSize = 30;

    await _syncCollectionInBatches(
      collectionPath: 'users/$userId/posts',
      batchSize: batchSize,
      processItem: (fs.QueryDocumentSnapshot doc) async {
        final post = (doc.data() as Map<String, dynamic>?) ?? {};
        await _savePostFromFirestore(doc.id, userId, post);
      },
    );

    await _syncCollectionInBatches(
      collectionPath: 'users/$userId/comments',
      batchSize: batchSize,
      processItem: (fs.QueryDocumentSnapshot doc) async {
        final comment = (doc.data() as Map<String, dynamic>?) ?? {};
        await _saveCommentFromFirestore(doc.id, userId, comment);
      },
    );
  }

  Future<void> _syncCollectionInBatches({
    required String collectionPath,
    required int batchSize,
    required Future<void> Function(fs.QueryDocumentSnapshot) processItem,
  }) async {
    try {
      fs.QueryDocumentSnapshot? lastDoc;
      int processed = 0;

      while (true) {
        fs.Query query = _firestore
            .collection(collectionPath)
            .orderBy('createdAt', descending: true)
            .limit(batchSize);

        if (lastDoc != null) {
          query = query.startAfterDocument(lastDoc);
        }

        final snapshot = await query.get();
        if (snapshot.docs.isEmpty) break;

        for (final doc in snapshot.docs) {
          await processItem(doc);
          processed++;

          if (processed % 10 == 0) {
            await Future.delayed(const Duration(milliseconds: 10));
          }
        }

        lastDoc = snapshot.docs.last;

        if (processed % 100 == 0) {
          await _saveSyncProgress(collectionPath, processed);
        }

        if (snapshot.docs.length < batchSize) break;
      }
    } catch (_) {}
  }

  Future<void> _syncCompressed(String userId) async {
    await _syncEssentialData(userId);

    try {
      final since = _lastSyncTime ?? DateTime(2024);
      final postsSnapshot =
          await _firestore
              .collection('users/$userId/posts')
              .where('createdAt', isGreaterThan: fs.Timestamp.fromDate(since))
              .get();

      for (final doc in postsSnapshot.docs) {
        await _savePostFromFirestore(doc.id, userId, doc.data());
      }
    } catch (_) {}
  }

  Future<void> _syncFull(String userId) async {
    await _syncUserProfile(userId);
    await _syncAllPosts(userId);
    await _syncAllComments(userId);
    await _syncAllNotifications(userId);
    await _syncAnalytics(userId);
  }

  Future<void> _syncEssentialData(String userId) async {
    await _syncUserProfile(userId);

    try {
      final postsSnapshot =
          await _firestore
              .collection('users/$userId/posts')
              .orderBy('createdAt', descending: true)
              .limit(50)
              .get();

      for (final doc in postsSnapshot.docs) {
        await _savePostFromFirestore(doc.id, userId, doc.data());
      }
    } catch (_) {}

    await _syncUnreadNotifications(userId);
  }

  Future<void> _syncUserProfile(String userId) async {
    try {
      final doc = await _firestore.collection('users').doc(userId).get();
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        final username =
            data['username']?.toString() ??
            data['userName']?.toString() ??
            data['fullName']?.toString() ??
            '';
        final email =
            data['email']?.toString() ?? data['userEmail']?.toString() ?? '';
        final profileImage =
            data['profileImage']?.toString() ??
            data['profilePictureUrl']?.toString();
        final isVerified =
            data['isVerified'] == true || data['emailVerified'] == true;

        await _localDb
            .into(_localDb.appUsers)
            .insertOnConflictUpdate(
              AppUsersCompanion(
                id: drift.Value(userId),
                username: drift.Value(username),
                email: drift.Value(email),
                profileImage: drift.Value(profileImage),
                isVerified: drift.Value(isVerified),
                createdAt: drift.Value(_safeDate(data['createdAt'])),
              ),
            );
      }
    } catch (_) {}
  }

  Future<void> _syncAllPosts(String userId) async {
    await _syncCollectionInBatches(
      collectionPath: 'users/$userId/posts',
      batchSize: 100,
      processItem:
          (doc) => _savePostFromFirestore(
            doc.id,
            userId,
            (doc.data() as Map<String, dynamic>?) ?? {},
          ),
    );
  }

  Future<void> _savePostFromFirestore(
    String firestoreId,
    String userId,
    Map<String, dynamic> data,
  ) async {
    try {
      await _localDb
          .into(_localDb.posts)
          .insertOnConflictUpdate(
            PostsCompanion(
              userId: drift.Value(userId),
              content: drift.Value(data['content']?.toString() ?? ''),
              likes: drift.Value(_safeInt(data['likes'])),
              commentsCount: drift.Value(_safeInt(data['commentsCount'])),
              shares: drift.Value(_safeInt(data['shares'])),
              imageUrl: drift.Value(data['imageUrl']?.toString()),
              videoUrl: drift.Value(data['videoUrl']?.toString()),
              location: drift.Value(data['location']?.toString()),
              isEdited: drift.Value(data['isEdited'] == true),
              createdAt: drift.Value(
                _safeDate(data['createdAt'] ?? data['timestamp']),
              ),
            ),
          );

      final sanitized = _sanitizeForJson(data);
      final now = DateTime.now();

      await _localDb
          .into(_localDb.cachedPosts)
          .insertOnConflictUpdate(
            CachedPostsCompanion(
              firestoreId: drift.Value(firestoreId),
              data: drift.Value(json.encode(sanitized)),
              cachedAt: drift.Value(now),
              lastAccessed: drift.Value(now),
            ),
          );
    } catch (_) {}
  }

  Future<void> _saveCommentFromFirestore(
    String firestoreId,
    String userId,
    Map<String, dynamic> data,
  ) async {
    try {
      await _localDb
          .into(_localDb.comments)
          .insertOnConflictUpdate(
            CommentsCompanion(
              postId: drift.Value(data['postId']?.toString() ?? ''),
              userId: drift.Value(userId),
              content: drift.Value(data['content']?.toString() ?? ''),
              likes: drift.Value(_safeInt(data['likes'])),
              isEdited: drift.Value(data['isEdited'] == true),
              createdAt: drift.Value(
                _safeDate(data['createdAt'] ?? data['timestamp']),
              ),
            ),
          );
    } catch (_) {}
  }

  Future<void> _syncAllComments(String userId) async {
    await _syncCollectionInBatches(
      collectionPath: 'users/$userId/comments',
      batchSize: 100,
      processItem: (doc) async {
        final data = (doc.data() as Map<String, dynamic>?) ?? {};
        await _saveCommentFromFirestore(doc.id, userId, data);
      },
    );
  }

  Future<void> _syncAllNotifications(String userId) async {
    await _syncCollectionInBatches(
      collectionPath: 'users/$userId/notifications',
      batchSize: 50,
      processItem: (doc) async {
        try {
          final data = (doc.data() as Map<String, dynamic>?) ?? {};
          await _localDb
              .into(_localDb.notifications)
              .insertOnConflictUpdate(
                NotificationsCompanion(
                  userId: drift.Value(userId),
                  type: drift.Value(data['type']?.toString() ?? ''),
                  content: drift.Value(data['content']?.toString() ?? ''),
                  referenceId: drift.Value(data['referenceId']?.toString()),
                  isRead: drift.Value(data['isRead'] == true),
                  createdAt: drift.Value(
                    _safeDate(data['createdAt'] ?? data['timestamp']),
                  ),
                ),
              );
        } catch (_) {}
      },
    );
  }

  Future<void> _syncUnreadNotifications(String userId) async {
    try {
      final snapshot =
          await _firestore
              .collection('users/$userId/notifications')
              .where('isRead', isEqualTo: false)
              .orderBy('createdAt', descending: true)
              .limit(20)
              .get();

      for (final doc in snapshot.docs) {
        final data = doc.data();
        await _localDb
            .into(_localDb.notifications)
            .insertOnConflictUpdate(
              NotificationsCompanion(
                userId: drift.Value(userId),
                type: drift.Value(data['type']?.toString() ?? ''),
                content: drift.Value(data['content']?.toString() ?? ''),
                referenceId: drift.Value(data['referenceId']?.toString()),
                isRead: drift.Value(data['isRead'] == true),
                createdAt: drift.Value(
                  _safeDate(data['createdAt'] ?? data['timestamp']),
                ),
              ),
            );
      }
    } catch (_) {}
  }

  Future<void> _syncPostsSince(String userId, DateTime since) async {
    try {
      final snapshot =
          await _firestore
              .collection('users/$userId/posts')
              .where('createdAt', isGreaterThan: fs.Timestamp.fromDate(since))
              .orderBy('createdAt', descending: true)
              .get();

      for (final doc in snapshot.docs) {
        await _savePostFromFirestore(doc.id, userId, doc.data());
      }
    } catch (_) {}
  }

  Future<void> _syncAnalytics(String userId) async {
    try {
      final since = _lastSyncTime ?? DateTime(2024);
      final snapshot =
          await _firestore
              .collection('user_analytics')
              .where('userId', isEqualTo: userId)
              .where('timestamp', isGreaterThan: fs.Timestamp.fromDate(since))
              .get();

      for (final doc in snapshot.docs) {
        final data = doc.data();
        await _localDb
            .into(_localDb.analytics)
            .insertOnConflictUpdate(
              AnalyticsCompanion(
                event: drift.Value(data['event']?.toString() ?? ''),
                data: drift.Value(data['data']?.toString()),
                timestamp: drift.Value(_safeDate(data['timestamp'])),
              ),
            );
      }
    } catch (_) {}
  }

  Future<void> _uploadLocalChanges(String userId) async {
    try {
      final localPosts =
          await (_localDb.select(_localDb.posts)
                ..where((p) => p.userId.equals(userId))
                ..where(
                  (p) =>
                      p.createdAt.isNull() |
                      p.createdAt.isBiggerThanValue(
                        DateTime.now().subtract(const Duration(days: 7)),
                      ),
                )
                ..orderBy([
                  (t) => drift.OrderingTerm(
                    expression: t.createdAt,
                    mode: drift.OrderingMode.desc,
                  ),
                ])
                ..limit(50))
              .get();

      for (final post in localPosts) {
        final existingCached =
            await (_localDb.select(_localDb.cachedPosts)
              ..where((cp) => cp.firestoreId.equals(post.id.toString()))).get();

        if (existingCached.isEmpty) {
          await _uploadSinglePost(userId, post);
        }
      }
    } catch (_) {}
  }

  Future<void> _uploadSinglePost(String userId, Post post) async {
    try {
      final firestoreId = post.id.toString();
      final docRef = _firestore
          .collection('users/$userId/posts')
          .doc(firestoreId);

      await docRef.set({
        'content': post.content,
        'userId': userId,
        'likes': post.likes,
        'commentsCount': post.commentsCount,
        'shares': post.shares,
        'imageUrl': post.imageUrl,
        'videoUrl': post.videoUrl,
        'location': post.location,
        'isEdited': post.isEdited,
        'createdAt': fs.FieldValue.serverTimestamp(),
        'updatedAt': fs.FieldValue.serverTimestamp(),
      }, fs.SetOptions(merge: true));

      final now = DateTime.now();
      await _localDb
          .into(_localDb.cachedPosts)
          .insertOnConflictUpdate(
            CachedPostsCompanion(
              firestoreId: drift.Value(firestoreId),
              data: drift.Value(
                json.encode({
                  'content': post.content,
                  'userId': userId,
                  'likes': post.likes,
                  'commentsCount': post.commentsCount,
                  'shares': post.shares,
                  'imageUrl': post.imageUrl,
                  'videoUrl': post.videoUrl,
                  'location': post.location,
                  'isEdited': post.isEdited,
                  'createdAt': post.createdAt.toIso8601String(),
                }),
              ),
              cachedAt: drift.Value(now),
              lastAccessed: drift.Value(now),
            ),
          );
    } catch (_) {}
  }

  Future<Map<String, dynamic>> _generateOfflineInsights(String userId) async {
    try {
      final recentPosts =
          await (_localDb.select(_localDb.posts)
                ..where((p) => p.userId.equals(userId))
                ..orderBy([
                  (t) => drift.OrderingTerm(
                    expression: t.createdAt,
                    mode: drift.OrderingMode.desc,
                  ),
                ])
                ..limit(20))
              .get();

      final totalLikes = recentPosts.fold<int>(
        0,
        (acc, post) => acc + post.likes,
      );
      final totalComments = recentPosts.fold<int>(
        0,
        (acc, post) => acc + post.commentsCount,
      );
      final totalShares = recentPosts.fold<int>(
        0,
        (acc, post) => acc + post.shares,
      );

      return {
        'userId': userId,
        'totalPosts': recentPosts.length,
        'totalLikes': totalLikes,
        'totalComments': totalComments,
        'totalShares': totalShares,
        'avgEngagement':
            recentPosts.isNotEmpty
                ? (totalLikes + totalComments) / recentPosts.length
                : 0,
        'lastSync': _lastSyncTime?.toIso8601String(),
        'isOffline': true,
      };
    } catch (e) {
      return {'userId': userId, 'error': e.toString(), 'isOffline': true};
    }
  }

  Future<void> _storeFailedSync(String userId, String error) async {
    if (kIsWeb) return;
    try {
      final prefs = await getApplicationDocumentsDirectory();
      final errorFile = File('${prefs.path}/sync_errors.json');

      List<Map<String, dynamic>> errors = [];
      if (await errorFile.exists()) {
        final content = await errorFile.readAsString();
        try {
          final decoded = json.decode(content);
          if (decoded is List) {
            errors =
                decoded
                    .whereType<Map>()
                    .map((e) => Map<String, dynamic>.from(e))
                    .toList();
          }
        } catch (_) {}
      }

      errors.add({
        'userId': userId,
        'error': error,
        'timestamp': DateTime.now().toIso8601String(),
      });

      if (errors.length > 50) {
        errors = errors.sublist(errors.length - 50);
      }

      await errorFile.writeAsString(json.encode(errors));
    } catch (_) {}
  }

  Future<void> _saveSyncProgress(String collection, int processed) async {
    if (kIsWeb) return;
    try {
      final prefs = await getApplicationDocumentsDirectory();
      final progressFile = File('${prefs.path}/sync_progress.json');

      Map<String, dynamic> progress = {};
      if (await progressFile.exists()) {
        final content = await progressFile.readAsString();
        try {
          final decoded = json.decode(content);
          if (decoded is Map) {
            progress = Map<String, dynamic>.from(decoded);
          }
        } catch (_) {}
      }

      progress[collection] = {
        'processed': processed,
        'timestamp': DateTime.now().toIso8601String(),
      };

      await progressFile.writeAsString(json.encode(progress));
    } catch (_) {}
  }

  Future<Map<String, dynamic>> getOfflineInsights(String userId) async {
    if (userId.trim().isEmpty) {
      return {'userId': '', 'totalPosts': 0, 'isOffline': true};
    }
    return _generateOfflineInsights(userId);
  }

  Future<Map<String, dynamic>> getSyncStatus(String userId) async {
    await _initFuture;
    final connectivity = await _connectivity.checkConnectivity();
    final deviceProfile = await _getDeviceProfile(connectivity);

    final bool isOnline = !connectivity.contains(ConnectivityResult.none);
    final bool canSync = isOnline && deviceProfile.batteryLevel > 15;

    return {
      'userId': userId,
      'isOnline': isOnline,
      'connectivity': connectivity.toString(),
      'lastSync': _lastSyncTime?.toIso8601String(),
      'deviceProfile': {
        'isLowRam': deviceProfile.isLowRam,
        'availableStorageMB': deviceProfile.availableStorageMB,
        'batteryLevel': deviceProfile.batteryLevel,
      },
      'canSync': canSync,
    };
  }

  Future<void> forceSync(String userId) async {
    if (userId.trim().isEmpty) return;
    await _initFuture;

    final connectivity = await _connectivity.checkConnectivity();
    if (connectivity.contains(ConnectivityResult.none)) return;

    await _syncFull(userId);
    await _saveLastSyncTime();
  }

  Future<void> clearLocalData(String userId) async {
    if (userId.trim().isEmpty) return;

    await (_localDb.delete(_localDb.posts)
      ..where((p) => p.userId.equals(userId))).go();
    await (_localDb.delete(_localDb.comments)
      ..where((c) => c.userId.equals(userId))).go();
    await (_localDb.delete(_localDb.notifications)
      ..where((n) => n.userId.equals(userId))).go();
    await (_localDb.delete(_localDb.appUsers)
      ..where((u) => u.id.equals(userId))).go();

    final cachedPosts = await _localDb.select(_localDb.cachedPosts).get();
    for (final cachedPost in cachedPosts) {
      try {
        final decoded = json.decode(cachedPost.data);
        if (decoded is Map && decoded['userId'] == userId) {
          await (_localDb.delete(
            _localDb.cachedPosts,
          )..where((cp) => cp.firestoreId.equals(cachedPost.firestoreId))).go();
        }
      } catch (_) {}
    }

    _lastSyncTime = null;
    if (!kIsWeb) {
      try {
        final prefs = await getApplicationDocumentsDirectory();
        final syncFile = File('${prefs.path}/last_sync.txt');
        if (await syncFile.exists()) {
          await syncFile.delete();
        }
      } catch (_) {}
    }
  }

  Future<bool> userExistsLocally(String userId) async {
    if (userId.trim().isEmpty) return false;
    final user =
        await (_localDb.select(_localDb.appUsers)
          ..where((u) => u.id.equals(userId))).getSingleOrNull();
    return user != null;
  }

  Future<AppUser?> getUserProfile(String userId) async {
    if (userId.trim().isEmpty) return null;
    return (_localDb.select(_localDb.appUsers)
      ..where((u) => u.id.equals(userId))).getSingleOrNull();
  }

  Future<List<Post>> getUserPosts(String userId, {int limit = 50}) async {
    if (userId.trim().isEmpty) return [];
    final safeLimit = limit.clamp(1, 200);
    return (_localDb.select(_localDb.posts)
          ..where((p) => p.userId.equals(userId))
          ..orderBy([
            (t) => drift.OrderingTerm(
              expression: t.createdAt,
              mode: drift.OrderingMode.desc,
            ),
          ])
          ..limit(safeLimit))
        .get();
  }

  Future<List<Notification>> getUserNotifications(
    String userId, {
    bool unreadOnly = false,
    int limit = 20,
  }) async {
    if (userId.trim().isEmpty) return [];
    final safeLimit = limit.clamp(1, 200);
    final query =
        _localDb.select(_localDb.notifications)
          ..where((n) => n.userId.equals(userId))
          ..orderBy([
            (t) => drift.OrderingTerm(
              expression: t.createdAt,
              mode: drift.OrderingMode.desc,
            ),
          ])
          ..limit(safeLimit);

    if (unreadOnly) {
      query.where((n) => n.isRead.equals(false));
    }

    return query.get();
  }

  Future<void> markNotificationAsRead(int notificationId) async {
    await (_localDb.update(_localDb.notifications)..where(
      (n) => n.id.equals(notificationId),
    )).write(const NotificationsCompanion(isRead: drift.Value(true)));
  }

  Future<void> addAnalyticsEvent(
    String event, {
    Map<String, dynamic>? data,
  }) async {
    await _localDb
        .into(_localDb.analytics)
        .insert(
          AnalyticsCompanion(
            event: drift.Value(event),
            data: drift.Value(data?.toString()),
            timestamp: drift.Value(DateTime.now()),
          ),
        );
  }

  Future<void> clearOldCache({int daysOld = 7}) async {
    final cutoff = DateTime.now().subtract(Duration(days: daysOld));
    await (_localDb.delete(_localDb.cache)
      ..where((c) => c.lastAccessed.isSmallerThanValue(cutoff))).go();
    await (_localDb.delete(_localDb.cachedPosts)
      ..where((cp) => cp.lastAccessed.isSmallerThanValue(cutoff))).go();
  }

  Future<Map<String, dynamic>> getSyncStats(String userId) async {
    if (userId.trim().isEmpty) {
      return {
        'userId': '',
        'localPosts': 0,
        'localComments': 0,
        'localNotifications': 0,
        'lastSync': null,
        'hasUserProfile': false,
      };
    }

    final userPosts =
        await (_localDb.select(_localDb.posts)
          ..where((p) => p.userId.equals(userId))).get();
    final userComments =
        await (_localDb.select(_localDb.comments)
          ..where((c) => c.userId.equals(userId))).get();
    final userNotifications =
        await (_localDb.select(_localDb.notifications)
          ..where((n) => n.userId.equals(userId))).get();

    return {
      'userId': userId,
      'localPosts': userPosts.length,
      'localComments': userComments.length,
      'localNotifications': userNotifications.length,
      'lastSync': _lastSyncTime?.toIso8601String(),
      'hasUserProfile': await userExistsLocally(userId),
    };
  }
}
