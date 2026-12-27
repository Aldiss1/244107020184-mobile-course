import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../local/db.dart';
import '../remote/post.dart';

/// Repository Posts dengan dua optimasi jaringan:
/// 1. **Pagination** (`_page`/`_limit`) supaya payload tidak besar sekaligus.
/// 2. **Cache lokal (stale-while-revalidate)** supaya data bisa tampil instan
///    dari SQLite dan tetap tersedia saat offline.
class PostRepository {
  PostRepository({Dio? dio, Future<Database> Function()? openDb})
      : _dio = dio ??
            Dio(BaseOptions(
              baseUrl: 'https://jsonplaceholder.typicode.com',
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 5),
              // Kompresi payload di level HTTP. Browser melarang header ini
              // di-set manual (ditangani otomatis), jadi hanya untuk native.
              headers: kIsWeb ? null : const {'Accept-Encoding': 'gzip, br'},
            )),
        _openDb = openDb ?? openNotesDb;

  final Dio _dio;
  final Future<Database> Function() _openDb;

  static const defaultPageSize = 20;

  /// Baca seluruh cache dari tabel cached_posts (tanpa jaringan).
  Future<List<Post>> readCachedPosts() async {
    final db = await _openDb();
    final rows = await db.query('cached_posts', orderBy: 'id ASC');
    return rows
        .map((r) => Post.fromJson(
              jsonDecode(r['payload'] as String) as Map<String, dynamic>,
            ))
        .toList();
  }

  /// Waktu cache terakhir diperbarui (untuk indikator stale di UI).
  Future<DateTime?> lastCachedAt() async {
    final db = await _openDb();
    final rows = await db.rawQuery(
      'SELECT MAX(cached_at) AS c FROM cached_posts',
    );
    final raw = rows.first['c'] as String?;
    return raw == null ? null : DateTime.tryParse(raw);
  }

  /// Ambil satu halaman dari jaringan, lalu simpan ke cache (upsert).
  Future<List<Post>> fetchPage(
    int page, {
    int limit = defaultPageSize,
  }) async {
    final res = await _dio.get<List<dynamic>>(
      '/posts',
      queryParameters: {'_page': page, '_limit': limit},
    );
    final posts = (res.data ?? const [])
        .map((e) => Post.fromJson(e as Map<String, dynamic>))
        .toList();

    if (posts.isNotEmpty) {
      await _cachePosts(posts);
    }
    return posts;
  }

  /// Ambil halaman pertama lalu ganti seluruh cache (dipakai pull-to-refresh).
  Future<List<Post>> refreshFirstPage({int limit = defaultPageSize}) async {
    final res = await _dio.get<List<dynamic>>(
      '/posts',
      queryParameters: {'_page': 1, '_limit': limit},
    );
    final posts = (res.data ?? const [])
        .map((e) => Post.fromJson(e as Map<String, dynamic>))
        .toList();

    final db = await _openDb();
    await db.transaction((txn) async {
      await txn.delete('cached_posts');
      await _insertAll(txn, posts);
    });
    return posts;
  }

  Future<void> _cachePosts(List<Post> posts) async {
    final db = await _openDb();
    await db.transaction((txn) async {
      await _insertAll(txn, posts);
    });
  }

  Future<void> _insertAll(Transaction txn, List<Post> posts) async {
    final now = DateTime.now().toIso8601String();
    final batch = txn.batch();
    for (final post in posts) {
      batch.insert(
        'cached_posts',
        {
          'id': post.id,
          'payload': jsonEncode(post.toJson()),
          'cached_at': now,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }
}
