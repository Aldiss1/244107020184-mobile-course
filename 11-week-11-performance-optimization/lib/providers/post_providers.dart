import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/remote/post.dart';
import '../data/repositories/post_repository.dart';
import '../data/sync.dart';
import 'offline_providers.dart';

final postRepositoryProvider =
    Provider<PostRepository>((ref) => PostRepository());

/// State daftar post yang mendukung pagination (infinite scroll).
class PostsState {
  const PostsState({
    this.posts = const [],
    this.page = 0,
    this.hasMore = true,
    this.isLoadingMore = false,
    this.isFromCache = false,
    this.lastCachedAt,
  });

  final List<Post> posts;
  final int page;
  final bool hasMore;
  final bool isLoadingMore;
  final bool isFromCache;
  final DateTime? lastCachedAt;

  PostsState copyWith({
    List<Post>? posts,
    int? page,
    bool? hasMore,
    bool? isLoadingMore,
    bool? isFromCache,
    DateTime? lastCachedAt,
  }) {
    return PostsState(
      posts: posts ?? this.posts,
      page: page ?? this.page,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      isFromCache: isFromCache ?? this.isFromCache,
      lastCachedAt: lastCachedAt ?? this.lastCachedAt,
    );
  }
}

final postsProvider =
    AsyncNotifierProvider<PostsNotifier, PostsState>(PostsNotifier.new);

class PostsNotifier extends AsyncNotifier<PostsState> {
  @override
  Future<PostsState> build() async {
    final repo = ref.watch(postRepositoryProvider);
    final offline = ref.watch(forceOfflineProvider);

    // 1. Selalu baca cache lokal terlebih dahulu (stale-while-revalidate).
    final cached = await repo.readCachedPosts();

    if (offline) {
      if (cached.isEmpty) {
        throw const OfflineException(
          'Offline dan belum ada cache. Buka halaman ini sekali saat online.',
        );
      }
      return PostsState(
        posts: cached,
        page: _pageFor(cached.length),
        hasMore: false,
        isFromCache: true,
        lastCachedAt: await repo.lastCachedAt(),
      );
    }

    // 2. Belum ada cache: terpaksa menunggu jaringan (halaman pertama).
    if (cached.isEmpty) {
      final fresh = await repo.fetchPage(1);
      return PostsState(
        posts: fresh,
        page: 1,
        hasMore: fresh.length >= PostRepository.defaultPageSize,
      );
    }

    // 3. Ada cache: tampilkan segera, revalidate di background.
    unawaited(_refreshInBackground(repo));
    return PostsState(
      posts: cached,
      page: _pageFor(cached.length),
      hasMore: true,
      isFromCache: true,
      lastCachedAt: await repo.lastCachedAt(),
    );
  }

  int _pageFor(int cachedCount) {
    if (cachedCount == 0) return 0;
    return (cachedCount / PostRepository.defaultPageSize).ceil();
  }

  Future<void> _refreshInBackground(PostRepository repo) async {
    try {
      final fresh = await repo.refreshFirstPage();
      final current = state.value;
      // Jangan buang halaman lanjutan yang sudah dimuat pengguna.
      final merged = _merge(fresh, current?.posts ?? const []);
      state = AsyncData(
        (current ?? const PostsState()).copyWith(
          posts: merged,
          page: current?.page == 0 ? 1 : current?.page,
          isFromCache: false,
          lastCachedAt: DateTime.now(),
        ),
      );
    } catch (_) {
      // Jaringan gagal: tetap tampilkan cache, jangan ganti UI dengan error.
    }
  }

  List<Post> _merge(List<Post> firstPage, List<Post> existing) {
    final byId = <int, Post>{for (final p in existing) p.id: p};
    for (final p in firstPage) {
      byId[p.id] = p;
    }
    final merged = byId.values.toList()..sort((a, b) => a.id.compareTo(b.id));
    return merged;
  }

  /// Muat halaman berikutnya (dipanggil oleh scroll listener).
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || current.isLoadingMore || !current.hasMore) return;
    if (ref.read(forceOfflineProvider)) return;

    state = AsyncData(current.copyWith(isLoadingMore: true));
    try {
      final nextPage = current.page + 1;
      final fresh = await ref.read(postRepositoryProvider).fetchPage(nextPage);
      state = AsyncData(
        current.copyWith(
          posts: _merge(current.posts, fresh),
          page: nextPage,
          hasMore: fresh.length >= PostRepository.defaultPageSize,
          isLoadingMore: false,
          isFromCache: false,
          lastCachedAt: DateTime.now(),
        ),
      );
    } catch (_) {
      state = AsyncData(current.copyWith(isLoadingMore: false));
    }
  }

  /// Dipanggil oleh pull-to-refresh. Mengembalikan true bila berhasil.
  Future<bool> refresh() async {
    if (ref.read(forceOfflineProvider)) return false;
    final repo = ref.read(postRepositoryProvider);
    try {
      final fresh = await repo.refreshFirstPage();
      final current = state.value;
      state = AsyncData(
        (current ?? const PostsState()).copyWith(
          posts: fresh,
          page: 1,
          hasMore: fresh.length >= PostRepository.defaultPageSize,
          isFromCache: false,
          lastCachedAt: DateTime.now(),
        ),
      );
      return true;
    } catch (_) {
      return false; // data lama (cache) tetap ditampilkan
    }
  }
}
