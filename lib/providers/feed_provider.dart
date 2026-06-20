// lib/providers/feed_provider.dart

import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/post.dart';
import '../services/supabase_service.dart';

// ─── Hardcoded test user ───────────────────────────────────────────────────
const kTestUserId = 'user_123';

// ─── Service provider ──────────────────────────────────────────────────────
final supabaseServiceProvider = Provider<SupabaseService>((_) => SupabaseService());

// ─── Feed State ────────────────────────────────────────────────────────────
class FeedState {
  final List<Post> posts;
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasMore;
  final String? error;

  const FeedState({
    this.posts = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.error,
  });

  FeedState copyWith({
    List<Post>? posts,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasMore,
    String? error,
  }) {
    return FeedState(
      posts: posts ?? this.posts,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
      error: error,
    );
  }
}

// ─── Feed Notifier ─────────────────────────────────────────────────────────
class FeedNotifier extends StateNotifier<FeedState> {
  FeedNotifier(this._service) : super(const FeedState()) {
    _load();
  }

  final SupabaseService _service;
  int _page = 0;

  Future<void> _load() async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final posts = await _service.fetchPosts(page: 0);
      _page = 0;
      state = state.copyWith(
        posts: posts,
        isLoading: false,
        hasMore: posts.length == SupabaseService.pageSize,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> refresh() => _load();

  Future<void> loadMore() async {
    if (state.isLoadingMore || !state.hasMore) return;
    state = state.copyWith(isLoadingMore: true);
    try {
      _page++;
      final more = await _service.fetchPosts(page: _page);
      state = state.copyWith(
        posts: [...state.posts, ...more],
        isLoadingMore: false,
        hasMore: more.length == SupabaseService.pageSize,
      );
    } catch (e) {
      _page--;
      state = state.copyWith(isLoadingMore: false, error: e.toString());
    }
  }

  // Update a single post in the list (used after like revert)
  void _updatePost(Post updated) {
    state = state.copyWith(
      posts: state.posts.map((p) => p.id == updated.id ? updated : p).toList(),
    );
  }

  Post? getPost(String id) {
    try {
      return state.posts.firstWhere((p) => p.id == id);
    } catch (_) {
      return null;
    }
  }

  void applyOptimisticLike(String postId, bool isLiked) {
    final post = getPost(postId);
    if (post == null) return;
    final updated = post.copyWith(
      likeCount: isLiked ? post.likeCount - 1 : post.likeCount + 1,
    );
    _updatePost(updated);
  }

  void revertLike(String postId, bool wasLiked, int originalCount) {
    final post = getPost(postId);
    if (post == null) return;
    _updatePost(post.copyWith(likeCount: originalCount));
  }
}

final feedProvider = StateNotifierProvider<FeedNotifier, FeedState>((ref) {
  return FeedNotifier(ref.watch(supabaseServiceProvider));
});

// ─── Per-Post Like State ───────────────────────────────────────────────────
// Tracks whether each post is liked by the current user, locally.
// Starts as false (no server truth yet; for a real app, fetch user_likes on load).
class LikeNotifier extends StateNotifier<bool> {
  LikeNotifier() : super(false);

  /// Debounce timer so spam-clicking only fires ONE network call.
  Timer? _debounce;
  bool _pendingLiked = false; // the last-intent value to sync

  /// Call on every tap. Returns the new optimistic liked value.
  bool toggle() {
    final newVal = !state;
    state = newVal;
    _pendingLiked = newVal;

    // Debounce network call by 800ms — fast taps won't cause desynced DB state
    _debounce?.cancel();
    // The actual RPC is fired by the UI layer after this returns
    return newVal;
  }

  bool get pendingLiked => _pendingLiked;
  Timer? get debounce => _debounce;

  void setDebounce(Timer t) {
    _debounce?.cancel();
    _debounce = t;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}

// Family provider — one LikeNotifier per post ID
final likeProvider =
StateNotifierProvider.family<LikeNotifier, bool, String>((ref, postId) {
  return LikeNotifier();
});