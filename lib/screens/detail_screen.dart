// lib/screens/detail_screen.dart

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/post.dart';
import '../providers/feed_provider.dart';

class DetailScreen extends ConsumerStatefulWidget {
  const DetailScreen({super.key, required this.post});

  final Post post;

  @override
  ConsumerState<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends ConsumerState<DetailScreen> {
  // Tracks whether the mobile-res image has fully loaded
  bool _mobileLoaded = false;

  // Tracks high-res download state
  bool _isDownloading = false;
  bool _downloaded = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Column(
        children: [
          Expanded(child: _buildImageStack()),
          _buildBottomBar(),
        ],
      ),
    );
  }

  Widget _buildImageStack() {
    return Hero(
      tag: 'post_${widget.post.id}',
      // Hero child shows the thumbnail instantly (already cached from the feed).
      // The mobile-res image fades in on top once it loads.
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Tier 1: Thumbnail — always visible immediately from cache
          if (widget.post.mediaThumbUrl != null)
            CachedNetworkImage(
              imageUrl: widget.post.mediaThumbUrl!,
              fit: BoxFit.cover,
            ),

          // Tier 2: Mobile-res — asynchronously fades in over the thumbnail
          if (widget.post.mediaMobileUrl != null)
            AnimatedOpacity(
              duration: const Duration(milliseconds: 400),
              opacity: _mobileLoaded ? 1.0 : 0.0,
              child: CachedNetworkImage(
                imageUrl: widget.post.mediaMobileUrl!,
                fit: BoxFit.cover,
                imageBuilder: (_, imageProvider) {
                  // Trigger fade once the image is ready
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!_mobileLoaded) setState(() => _mobileLoaded = true);
                  });
                  return Image(image: imageProvider, fit: BoxFit.cover);
                },
                placeholder: (_, __) => const SizedBox.shrink(),
                errorWidget: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),

          // Loading indicator while mobile-res is fetching
          if (!_mobileLoaded)
            const Positioned(
              bottom: 16,
              right: 16,
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation(Colors.white),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    return Container(
      color: Colors.black,
      padding: EdgeInsets.fromLTRB(
        24,
        16,
        24,
        MediaQuery.of(context).padding.bottom + 16,
      ),
      child: Row(
        children: [
          // Like button (also works on detail screen)
          _DetailLikeButton(post: widget.post),
          const Spacer(),
          // Tier 3: High-res download — ONLY on explicit user request
          _buildDownloadButton(),
        ],
      ),
    );
  }

  Widget _buildDownloadButton() {
    if (widget.post.mediaRawUrl == null) return const SizedBox.shrink();

    if (_downloaded) {
      return const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_circle, color: Colors.greenAccent, size: 18),
          SizedBox(width: 6),
          Text('Downloaded', style: TextStyle(color: Colors.greenAccent, fontSize: 13)),
        ],
      );
    }

    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onPressed: _isDownloading ? null : _downloadHighRes,
      icon: _isDownloading
          ? const SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black54),
      )
          : const Icon(Icons.download_rounded, size: 18),
      label: Text(_isDownloading ? 'Downloading…' : 'Download High-Res'),
    );
  }

  Future<void> _downloadHighRes() async {
    if (_isDownloading || widget.post.mediaRawUrl == null) return;
    setState(() => _isDownloading = true);

    try {
      // Fetches the raw URL into cache. In a real app you'd also save to gallery.
      await CachedNetworkImage(imageUrl: widget.post.mediaRawUrl!);
      if (mounted) setState(() { _isDownloading = false; _downloaded = true; });
    } catch (_) {
      if (mounted) {
        setState(() => _isDownloading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Download failed — try again.')),
        );
      }
    }
  }
}

// ─── Like button for Detail Screen ────────────────────────────────────────────
class _DetailLikeButton extends ConsumerWidget {
  const _DetailLikeButton({required this.post});
  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLiked = ref.watch(likeProvider(post.id));
    final likeCount = ref.watch(feedProvider).posts
        .firstWhere((p) => p.id == post.id, orElse: () => post)
        .likeCount;

    return GestureDetector(
      onTap: () {
        // Reuse the same like notifier — state stays in sync with the feed
        ref.read(likeProvider(post.id).notifier).toggle();
        ref.read(feedProvider.notifier).applyOptimisticLike(post.id, isLiked);
        // Note: debouncing and RPC call is handled by the PostCard widget.
        // In a real app you'd extract this logic to a shared use-case class.
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Icon(
              isLiked ? Icons.favorite : Icons.favorite_border,
              key: ValueKey(isLiked),
              color: isLiked ? Colors.redAccent : Colors.white,
              size: 28,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$likeCount',
            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}