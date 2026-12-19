import 'dart:convert';

import 'package:arina_cave/core/database/app_database.dart';
import 'package:cloud_firestore/cloud_firestore.dart'
    show DocumentReference, GeoPoint, Timestamp;
import 'package:drift/drift.dart';

class PostCacheService {
  final AppDatabase _database;

  PostCacheService(this._database);

  dynamic _sanitizeValue(dynamic value) {
    if (value == null || value is num || value is String || value is bool) {
      return value;
    }
    if (value is Timestamp) {
      return value.toDate().toIso8601String();
    }
    if (value is DateTime) {
      return value.toIso8601String();
    }
    if (value is GeoPoint) {
      return {'latitude': value.latitude, 'longitude': value.longitude};
    }
    if (value is DocumentReference) {
      return value.path;
    }
    if (value is List) {
      return value.map(_sanitizeValue).toList();
    }
    if (value is Map) {
      return value.map(
        (key, val) => MapEntry(key.toString(), _sanitizeValue(val)),
      );
    }
    return value.toString();
  }

  Future<List<Map<String, dynamic>>> getCachedPosts({int limit = 20}) async {
    try {
      final safeLimit = limit.clamp(1, 200);
      final query =
          _database.select(_database.cachedPosts)
            ..orderBy([(t) => OrderingTerm.desc(t.lastAccessed)])
            ..limit(safeLimit);

      final cached = await query.get();
      final result = <Map<String, dynamic>>[];

      for (final post in cached) {
        try {
          final decoded = jsonDecode(post.data);
          if (decoded is Map) {
            final data = Map<String, dynamic>.from(decoded);
            result.add({
              'id': post.firestoreId,
              ...data,
              'isCached': true,
              'cachedAt': post.cachedAt.toIso8601String(),
            });
          }
        } catch (_) {
          // Skip corrupted cache entry
        }
      }

      return result;
    } catch (_) {
      return [];
    }
  }

  Future<void> cachePost(Map<String, dynamic> post) async {
    try {
      final postId = (post['id'] as String? ?? '').trim();
      if (postId.isEmpty) return;

      final postData =
          Map<String, dynamic>.from(post)
            ..remove('id')
            ..remove('isCached')
            ..remove('isOffline')
            ..remove('isFresh')
            ..remove('cachedAt');

      final sanitized = _sanitizeValue(postData);
      final now = DateTime.now();

      await _database
          .into(_database.cachedPosts)
          .insert(
            CachedPostsCompanion.insert(
              firestoreId: postId,
              data: jsonEncode(sanitized),
              cachedAt: now,
              lastAccessed: now,
            ),
            mode: InsertMode.insertOrReplace,
          );
    } catch (_) {}
  }

  Future<void> clearCache() async {
    try {
      await _database.delete(_database.cachedPosts).go();
    } catch (_) {}
  }

  Future<void> updateLastAccessed(String postId) async {
    final trimmed = postId.trim();
    if (trimmed.isEmpty) return;

    try {
      await (_database.update(_database.cachedPosts)..where(
        (tbl) => tbl.firestoreId.equals(trimmed),
      )).write(CachedPostsCompanion(lastAccessed: Value(DateTime.now())));
    } catch (_) {}
  }
}
