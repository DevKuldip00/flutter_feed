// lib/widgets/post_card.dart

import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/post.dart';
import '../providers/feed_provider.dart';
import '../screens/detail_screen.dart';

class PostCard extends ConsumerWidget {
  const PostCard({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // RepaintBoundary isolates this card's GPU layer.
    // Flutter will NOT recalculate the heavy BoxShadow during fast scrolling
    // because this subtree has its own raster cache.
    return RepaintBoundary(
      child: _PostCardContent(post: post),
    );
  }
}

class _PostCardContent extends ConsumerWidget {
  const _PostCardContent({required this.post});

  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLiked = ref.watch(likeProvider(post.id));
    final screenWidth = MediaQuery.of(context).size.width;
    // memCacheWidth: decoded bitmap in RAM = UI display size, not full resolution
    final cacheWidth = (screenWidth * MediaQuery.of(context).devicePixelRatio).toInt();

    return GestureDetector(
      onTap: () => _openDetail(context),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          // Heavy BoxShadow — isolated by RepaintBoundary above
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.18),
              blurRadius: 40,
              spreadRadius: 2,
              offset: const Offset(0, 12),
            ),
            BoxShadow(
              color: Colors.deepPurple.withOpacity(0.08),
              blurRadius: 24,
              spreadRadius: 0,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildImage(cacheWidth),
              _buildFooter(context, ref, isLiked),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImage(int cacheWidth) {
    final url = post.mediaThumbUrl;
    if (url == null) {
      return Container(
        height: 260,
        color: Colors.grey.shade200,
        child: const Center(child: Icon(Icons.image_not_supported, size: 48, color: Colors.grey)),
      );
    }

    return Hero(
      tag: 'post_${post.id}',
      child: CachedNetworkImage(
        imageUrl: url,
        // RAM protection: decoded size matches display size exactly
        memCacheWidth: cacheWidth,
        height: 260,
        width: double.infinity,
        fit: BoxFit.cover,
        placeholder: (_, __) => Container(
          height: 260,
          color: Colors.grey.shade100,
          child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        ),
        errorWidget: (_, __, ___) => Container(
          height: 260,
          color: Colors.grey.shade200,
          child: const Center(child: Icon(Icons.broken_image, color: Colors.grey)),
        ),
      ),
    );
  }

  Widget _buildFooter(BuildContext context, WidgetRef ref, bool isLiked) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          // Date label
          Expanded(
            child: Text(
              _formatDate(post.createdAt),
              style: const TextStyle(
                fontSize: 13,
                color: Colors.grey,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          // Like button
          _LikeButton(post: post),
        ],
      ),
    );
  }

  void _openDetail(BuildContext context) {
    Navigator.of(context).push(
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => DetailScreen(post: post),
        transitionDuration: const Duration(milliseconds: 400),
      ),
    );
  }

  String _formatDate(DateTime dt) {
    return '${dt.day}/${dt.month}/${dt.year}';
  }
}

// ─── Like Button (handles spam-click debouncing) ───────────────────────────
class _LikeButton extends ConsumerStatefulWidget {
  const _LikeButton({required this.post});
  final Post post;

  @override
  ConsumerState<_LikeButton> createState() => _LikeButtonState();
}

class _LikeButtonState extends ConsumerState<_LikeButton>
    with SingleTickerProviderStateMixin {
  late AnimationController _anim;
  late Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
      lowerBound: 0.8,
      upperBound: 1.0,
      value: 1.0,
    );
    _scale = _anim;
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  void _onTap() {
    // 1. Animate immediately
    _anim.reverse().then((_) => _anim.forward());

    final likeNotifier = ref.read(likeProvider(widget.post.id).notifier);
    final feedNotifier = ref.read(feedProvider.notifier);

    // 2. Capture current state before mutation
    final wasLiked = ref.read(likeProvider(widget.post.id));
    final originalCount = ref.read(feedProvider).posts
        .firstWhere((p) => p.id == widget.post.id, orElse: () => widget.post)
        .likeCount;

    // 3. Optimistic UI update
    likeNotifier.toggle();
    feedNotifier.applyOptimisticLike(widget.post.id, wasLiked);

    // 4. Debounce the ACTUAL network call — solves the "spam clicker" case.
    // If the user taps 15 times in 2 seconds, the UI responds every tap,
    // but only ONE RPC fires 800ms after the LAST tap, with the final intent.
    likeNotifier.setDebounce(
      Timer(const Duration(milliseconds: 800), () async {
        try {
          await ref
              .read(supabaseServiceProvider)
              .toggleLike(postId: widget.post.id, userId: kTestUserId);
        } catch (e) {
          // Offline / network error → revert UI state
          if (mounted) {
            ref.read(likeProvider(widget.post.id).notifier).toggle(); // revert
            feedNotifier.revertLike(widget.post.id, wasLiked, originalCount);
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Could not sync like — check your connection.'),
                backgroundColor: Colors.redAccent,
              ),
            );
          }
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLiked = ref.watch(likeProvider(widget.post.id));
    final likeCount = ref.watch(feedProvider).posts
        .firstWhere((p) => p.id == widget.post.id, orElse: () => widget.post)
        .likeCount;

    return GestureDetector(
      onTap: _onTap,
      child: ScaleTransition(
        scale: _scale,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Icon(
                isLiked ? Icons.favorite : Icons.favorite_border,
                key: ValueKey(isLiked),
                color: isLiked ? Colors.redAccent : Colors.grey,
                size: 22,
              ),
            ),
            const SizedBox(width: 4),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 150),
              child: Text(
                '$likeCount',
                key: ValueKey(likeCount),
                style: TextStyle(
                  color: isLiked ? Colors.redAccent : Colors.grey,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}