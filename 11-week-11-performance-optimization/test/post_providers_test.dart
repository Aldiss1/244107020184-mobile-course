import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offline_notes/data/remote/post.dart';
import 'package:offline_notes/data/repositories/post_repository.dart';
import 'package:offline_notes/data/sync.dart';
import 'package:offline_notes/providers/offline_providers.dart';
import 'package:offline_notes/providers/post_providers.dart';

Post _post(int id) => Post(id: id, title: 'Post $id', body: 'Body $id');

List<Post> _page(int from, int count) =>
    List.generate(count, (i) => _post(from + i));

class FakePostRepository extends PostRepository {
  FakePostRepository({
    Map<int, List<Post>>? pages,
    List<Post> cached = const [],
    this.refreshGate,
  })  : pages = pages ?? const {},
        cached = List.of(cached),
        super(openDb: () => throw UnimplementedError());

  final Map<int, List<Post>> pages;
  final Completer<List<Post>>? refreshGate;
  List<Post> cached;
  int fetchCalls = 0;

  @override
  Future<List<Post>> readCachedPosts() async => List.of(cached);

  @override
  Future<DateTime?> lastCachedAt() async => null;

  @override
  Future<List<Post>> fetchPage(
    int page, {
    int limit = PostRepository.defaultPageSize,
  }) async {
    fetchCalls++;
    final result = pages[page] ?? const <Post>[];
    if (result.isNotEmpty) cached = [...cached, ...result];
    return result;
  }

  @override
  Future<List<Post>> refreshFirstPage({
    int limit = PostRepository.defaultPageSize,
  }) async {
    if (refreshGate != null) return refreshGate!.future;
    final result = pages[1] ?? const <Post>[];
    cached = List.of(result);
    return result;
  }
}

ProviderContainer _container(FakePostRepository repo) {
  final container = ProviderContainer(
    // Riverpod 3 otomatis me-retry provider yang gagal; dimatikan di test
    // agar error bisa langsung diverifikasi.
    retry: (_, _) => null,
    overrides: [postRepositoryProvider.overrideWithValue(repo)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('Pagination PostsNotifier', () {
    test('cache langsung ditampilkan tanpa menunggu jaringan', () async {
      final gate = Completer<List<Post>>();
      final repo = FakePostRepository(
        pages: {1: _page(1, 20)},
        cached: _page(1, 20),
        refreshGate: gate,
      );
      final container = _container(repo);

      final state = await container.read(postsProvider.future);
      expect(state.posts.length, 20);
      expect(state.page, 1);
      // Cache tampil walau revalidasi jaringan belum selesai.
      expect(state.isFromCache, isTrue);

      gate.complete(_page(1, 20));
      await Future<void>.delayed(Duration.zero);
    });

    test('loadMore menambahkan halaman berikutnya', () async {
      final repo = FakePostRepository(
        pages: {1: _page(1, 20), 2: _page(21, 20)},
      );
      final container = _container(repo);
      await container.read(postsProvider.future);

      await container.read(postsProvider.notifier).loadMore();

      final state = container.read(postsProvider).value!;
      expect(state.posts.length, 40);
      expect(state.page, 2);
      expect(state.hasMore, isTrue);
    });

    test('halaman terakhir menghentikan infinite scroll', () async {
      final repo = FakePostRepository(
        pages: {1: _page(1, 20), 2: _page(21, 5)},
      );
      final container = _container(repo);
      await container.read(postsProvider.future);

      await container.read(postsProvider.notifier).loadMore();

      final state = container.read(postsProvider).value!;
      expect(state.posts.length, 25);
      expect(state.hasMore, isFalse);
    });

    test('refresh mengganti daftar dengan halaman pertama', () async {
      final repo = FakePostRepository(
        pages: {1: _page(1, 20), 2: _page(21, 20)},
      );
      final container = _container(repo);
      await container.read(postsProvider.future);
      await container.read(postsProvider.notifier).loadMore();

      final ok = await container.read(postsProvider.notifier).refresh();

      final state = container.read(postsProvider).value!;
      expect(ok, isTrue);
      expect(state.posts.length, 20);
      expect(state.page, 1);
    });

    test('offline tanpa cache melempar OfflineException', () async {
      final repo = FakePostRepository();
      final container = _container(repo);
      container.read(forceOfflineProvider.notifier).toggle();

      await expectLater(
        container.read(postsProvider.future),
        throwsA(isA<OfflineException>()),
      );
      expect(repo.fetchCalls, 0);
    });
  });
}
