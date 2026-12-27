import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/offline_providers.dart';
import '../providers/post_providers.dart';
import '../widgets/offline_banner.dart';
import '../widgets/paginated_post_list.dart';

class PostsPage extends ConsumerWidget {
  const PostsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final postsAsync = ref.watch(postsProvider);
    // `select` → banner hanya rebuild saat status offline berubah.
    final offline = ref.watch(forceOfflineProvider.select((value) => value));

    return Scaffold(
      appBar: AppBar(title: const Text('Posts (cache-first)')),
      body: Column(
        children: [
          if (offline) const OfflineBanner(),
          Expanded(
            child: postsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('$e', textAlign: TextAlign.center),
                ),
              ),
              data: (state) => RefreshIndicator(
                onRefresh: () => _refresh(context, ref),
                child: PaginatedPostList(
                  posts: state.posts,
                  hasMore: state.hasMore,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _refresh(BuildContext context, WidgetRef ref) async {
    final ok = await ref.read(postsProvider.notifier).refresh();
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Gagal refresh, menampilkan cache'),
        ),
      );
    }
  }
}
