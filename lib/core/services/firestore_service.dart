import 'package:arina_cave/constants/app_constants.dart';
import 'package:arina_cave/core/models/post_model.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class FirestoreService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // Posts
  static Future<List<PostModel>> getPosts({
    required int limit,
    DocumentSnapshot? startAfter,
  }) async {
    try {
      final safeLimit = limit.clamp(1, 100);
      Query<Map<String, dynamic>> query = _firestore
          .collection(AppConstants.postsCollection)
          .orderBy('timestamp', descending: true)
          .limit(safeLimit);

      if (startAfter != null) {
        query = query.startAfterDocument(startAfter);
      }

      final snapshot = await query.get();
      return snapshot.docs.map((doc) => PostModel.fromFirestore(doc)).toList();
    } catch (e) {
      throw Exception('Failed to load posts: $e');
    }
  }

  static Future<void> createPost(PostModel post) async {
    try {
      final collection = _firestore.collection(AppConstants.postsCollection);
      final docRef =
          post.id.trim().isNotEmpty ? collection.doc(post.id) : collection.doc();
      await docRef.set(post.toFirestore());
    } catch (e) {
      throw Exception('Failed to create post: $e');
    }
  }

  static Future<void> deletePost(String postId) async {
    if (postId.trim().isEmpty) {
      throw Exception('Invalid post ID');
    }
    try {
      await _firestore
          .collection(AppConstants.postsCollection)
          .doc(postId)
          .delete();
    } catch (e) {
      throw Exception('Failed to delete post: $e');
    }
  }

  static Future<void> toggleLike({
    required String postId,
    required String userId,
  }) async {
    if (postId.trim().isEmpty || userId.trim().isEmpty) {
      throw Exception('Invalid post or user ID');
    }

    try {
      await _firestore.runTransaction((transaction) async {
        final postRef =
            _firestore.collection(AppConstants.postsCollection).doc(postId);
        final postDoc = await transaction.get(postRef);

        if (!postDoc.exists) {
          throw Exception('Post not found');
        }

        final data = postDoc.data() ?? <String, dynamic>{};
        final rawLikedBy = data['likedBy'];
        final likedBy = rawLikedBy is List
            ? rawLikedBy.map((e) => e.toString()).toList()
            : <String>[];

        int likes = (data['likes'] as num?)?.toInt() ?? 0;

        if (likedBy.contains(userId)) {
          likedBy.remove(userId);
          likes = (likes - 1).clamp(0, 999999999);
        } else {
          likedBy.add(userId);
          likes = likes + 1;
        }

        transaction.update(postRef, {
          'likedBy': likedBy,
          'likes': likes,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
    } catch (e) {
      throw Exception('Failed to toggle like: $e');
    }
  }

  // Users
  static Future<Map<String, dynamic>> getUserData(String userId) async {
    if (userId.trim().isEmpty) return {};
    try {
      final doc = await _firestore
          .collection(AppConstants.usersCollection)
          .doc(userId)
          .get();
      if (doc.exists) {
        return doc.data() ?? {};
      }
      return {};
    } catch (e) {
      throw Exception('Failed to get user data: $e');
    }
  }

  // Comments
  static Future<void> addComment({
    required String postId,
    required CommentModel comment,
  }) async {
    if (postId.trim().isEmpty) {
      throw Exception('Invalid post ID');
    }

    try {
      final postRef =
          _firestore.collection(AppConstants.postsCollection).doc(postId);

      await _firestore.runTransaction((transaction) async {
        final postDoc = await transaction.get(postRef);
        if (!postDoc.exists) throw Exception('Post not found');

        final data = postDoc.data() ?? <String, dynamic>{};
        final rawComments = data['comments'];
        final comments = rawComments is List
            ? rawComments
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
            : <Map<String, dynamic>>[];

        comments.add(comment.toMap());

        transaction.update(postRef, {
          'comments': comments,
          'commentsCount': comments.length,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
    } catch (e) {
      throw Exception('Failed to add comment: $e');
    }
  }
}