// lib/services/supabase_service.dart

import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/post.dart';

class SupabaseService {
  static const int pageSize = 10;
  final _client = Supabase.instance.client;

  /// Fetch a page of posts using cursor-based pagination.
  Future<List<Post>> fetchPosts({int page = 0}) async {
    final from = page * pageSize;
    final to = from + pageSize - 1;

    final response = await _client
        .from('posts')
        .select()
        .order('created_at', ascending: false)
        .range(from, to);

    return (response as List).map((json) => Post.fromJson(json)).toList();
  }

  /// Call the race-condition-safe RPC to toggle a like.
  Future<void> toggleLike({
    required String postId,
    required String userId,
  }) async {
    await _client.rpc('toggle_like', params: {
      'p_post_id': postId,
      'p_user_id': userId,
    });
  }
}