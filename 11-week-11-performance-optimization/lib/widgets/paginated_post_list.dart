import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/remote/post.dart';
import '../providers/post_providers.dart';
import 'post_tile.dart';

/// Daftar post dengan **infinite scroll**.
///
/// - `ListView.builder` hanya membangun item yang terlihat viewport.
/// - `ScrollController` di-dispose dengan benar (tidak ada memory leak).
/// - Ambang 200 px sebelum bawah memicu `loadMore()`.
class PaginatedPostList extends ConsumerStatefulWidget {
  const PaginatedPostList({super.key, required this.posts, required this.hasMore});

  final List<Post> posts;
  final bool hasMore;

  @override
  ConsumerState<PaginatedPostList> createState() => _PaginatedPostListState();
}

class _PaginatedPostListState extends ConsumerState<PaginatedPostList> {
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 200) {
      ref.read(postsProvider.notifier).loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final showLoader = widget.hasMore;

    return ListView.builder(
      controller: _scrollController,
      itemCount: widget.posts.length + (showLoader ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= widget.posts.length) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        return PostTile(post: widget.posts[index]);
      },
    );
  }
}
