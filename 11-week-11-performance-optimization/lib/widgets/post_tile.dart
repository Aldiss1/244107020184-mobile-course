import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import '../data/remote/post.dart';

/// Item list yang berdiri sendiri:
/// - `const` constructor supaya tidak rebuild saat parent rebuild.
/// - `RepaintBoundary` supaya repaint satu item tidak memicu repaint list.
class PostTile extends StatelessWidget {
  const PostTile({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ListTile(
        leading: _PostThumbnail(url: post.thumbnailUrl),
        title: Text(
          post.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          post.body,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

/// Thumbnail dengan cache disk + decode terbatas (`memCacheWidth/Height`),
/// sehingga gambar full-res tidak pernah didecode ke memori.
class _PostThumbnail extends StatelessWidget {
  const _PostThumbnail({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return ClipOval(
      child: CachedNetworkImage(
        imageUrl: url,
        width: 40,
        height: 40,
        fit: BoxFit.cover,
        memCacheWidth: 120,
        memCacheHeight: 120,
        fadeInDuration: const Duration(milliseconds: 200),
        placeholder: (context, url) => Shimmer.fromColors(
          baseColor: Colors.grey.shade300,
          highlightColor: Colors.grey.shade100,
          child: const ColoredBox(color: Colors.white),
        ),
        errorWidget: (context, url, error) => const Icon(Icons.broken_image),
      ),
    );
  }
}
