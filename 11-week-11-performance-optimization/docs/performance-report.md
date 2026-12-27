# Laporan Performa — Week 11

Dokumen ini membandingkan **sebelum** (`05-week-5-local-storage-offline-first/`)
dan **sesudah** (`11-week-11-performance-optimization/`) optimasi.

Setiap angka di bawah berasal dari eksekusi nyata yang bisa direproduksi.
Angka yang tidak konklusif **dinyatakan tidak konklusif** — bukan dibulatkan
menjadi "berhasil".

---

## 1. Baseline (sebelum)

| Metrik | Nilai | Cara ukur |
| --- | --- | --- |
| Item dibangun saat membuka daftar 1000 item | **1000** | `test/benchmark_test.dart` (BENCH 1) |
| Build widget saat 50 perubahan field tak terpakai | **51** | `test/benchmark_test.dart` (BENCH 2) |
| Waktu pump saat hanya dirty count berubah (500 catatan) | **61,7 ms** (61,7 / 62,4 / 60,5) | `test/rebuild_bench_test.dart`, 3 run |
| Payload awal posts | seluruh dataset (100 item pada uji sintetis) | BENCH 3 |
| Thumbnail post | `Image.network` full-res, tanpa cache | `lib/pages/posts_page.dart` baseline |
| Query daftar & sync queue | `SCAN notes` (full table scan) | `EXPLAIN QUERY PLAN` |

## 2. Setelah optimasi

| Metrik | Nilai | Perubahan |
| --- | --- | --- |
| Item dibangun saat membuka daftar 1000 item | **18** | **−98,2%** |
| Build widget saat 50 perubahan field tak terpakai | **1** | **−98,0%** |
| Waktu pump saat hanya dirty count berubah (500 catatan) | **17,5 ms** (17,4 / 17,5 / 18,0) | **−71,6%** |
| Payload awal posts | 20 item (satu halaman) | −80% item per request |
| Thumbnail post | `CachedNetworkImage`, `memCacheWidth/Height` 120 px, cache disk | decode & download berulang hilang |
| Query daftar & sync queue | `SEARCH ... USING INDEX idx_notes_updated_at` / `idx_notes_dirty` | O(log N) |

Ketiga metrik di atas diukur dengan **benchmark deterministik** yang sama pada
kedua versi kode (file benchmark tidak mengimpor logika aplikasi, hanya
memakai `NotesPage`/`NoteTile` publik), jadi perbandingannya apples-to-apples.

![Ringkasan benchmark](screenshots/benchmark-summary.png)

## 3. Frame timing nyata (emulator, `--profile`)

Harness: `integration_test/perf_test.dart` — 500 catatan di SQLite, satu fling
warm-up, lalu 5 fling cepat; `SchedulerBinding.addTimingsCallback`.

Dijalankan **4× untuk tiap versi** pada emulator `campus_pixel` yang sama:

| Versi | frames | avg build | avg raster | avg total | frame build >16 ms |
| --- | --- | --- | --- | --- | --- |
| Before | 293 | 6,82 | 20,24 | 37,44 | 21 |
| Before | 245 | 4,65 | 15,35 | 26,46 | 5 |
| Before | 196 | 4,22 | 14,50 | 24,25 | 1 |
| Before | 194 | 4,56 | 15,79 | 26,76 | 8 |
| **Before (median)** | **220,5** | **4,60** | **15,57** | **26,61** | — |
| After | 198 | 4,12 | 15,68 | 25,86 | 2 |
| After | 235 | 4,99 | 15,15 | 26,09 | 6 |
| After | 248 | 4,64 | 16,24 | 28,28 | 4 |
| After | 196 | 4,46 | 15,51 | 25,92 | 8 |
| **After (median)** | **216,5** | **4,55** | **15,60** | **26,01** | — |

### Kesimpulan yang jujur

**Frame timing pada emulator ini tidak konklusif.** Selisih median
(4,60 vs 4,55 ms build; 26,61 vs 26,01 ms total) jauh lebih kecil daripada
sebaran antar-run (build 4,12–6,82 ms). Dua penyebab:

1. Emulator `campus_pixel` berjalan dengan **software rendering** — `raster`
   ≈ 15–20 ms mendominasi dan menutupi perbaikan di UI thread.
2. Fling berkecepatan tinggi menghasilkan animasi scroll yang sebagian besar
   frame-nya hanya menggeser viewport (tidak membangun ulang item), sehingga
   perbedaan eager vs lazy tidak muncul di fase ini.

Karena itu saya **tidak** mengklaim perbaikan frame rate. Bukti perbaikan
diambil dari benchmark deterministik di bagian 2, yang mengukur langsung
pekerjaan yang dihilangkan (widget dibangun & rebuild).

Yang tetap bisa disimpulkan dari frame timing: pada kedua versi, **build jarang
melewati 16 ms** (median 4,5 ms) — artinya bottleneck di emulator ini ada di
raster, bukan di kode UI. Ini konsisten dengan keputusan untuk tidak melakukan
optimasi raster lebih jauh (mis. shader warm-up) tanpa perangkat GPU nyata.

Grafik frame chart (mirip tab Performance DevTools):

- `screenshots/before-profile.png`
- `screenshots/after-profile.png`

Data mentah: `docs/profiling-logs/before-frames.csv`,
`docs/profiling-logs/after-frames.csv`.

## 4. Optimasi yang diterapkan + alasan

| # | Optimasi | File | Alasan berbasis bukti |
| --- | --- | --- | --- |
| 1 | `ListView.builder` | `pages/notes_page.dart`, `widgets/paginated_post_list.dart` | BENCH 1: 1000 → 18 widget |
| 2 | `ref.watch(...select(...))` | `main.dart`, `widgets/dirty_badge.dart`, `pages/posts_page.dart`, `pages/settings_page.dart` | BENCH 2: 51 → 1 build |
| 3 | `CachedNetworkImage` + `memCacheWidth/Height` | `widgets/post_tile.dart` | Menghapus `image decode` full-res di Raster Thread |
| 4 | Pagination `_page`/`_limit` + infinite scroll | `data/repositories/post_repository.dart`, `providers/post_providers.dart` | Payload awal 20 item |
| 5 | Cache SQLite stale-while-revalidate | `providers/post_providers.dart` | Cache tampil instan, revalidasi background, offline tetap jalan |
| 6 | `RepaintBoundary` + widget `const` | `widgets/note_tile.dart`, `widgets/offline_banner.dart`, `widgets/post_tile.dart` | Repaint satu item tidak memicu repaint list |
| 7 | Indeks SQLite | `data/local/db.dart` | Query tidak lagi full scan |
| 8 | Pisahkan `_NotesBody` dari `Scaffold` | `pages/notes_page.dart` | AppBar/FAB tidak rebuild saat data berubah |

## 5. Cara mereproduksi

```bash
# Benchmark deterministik
flutter test test/benchmark_test.dart
flutter test test/rebuild_bench_test.dart
flutter test test/list_build_bench_test.dart

# Frame timing (butuh device)
flutter drive --driver=test_driver/integration_test.dart \
  --target=integration_test/perf_test.dart -d emulator-5554 --profile

# DevTools manual
flutter run --profile
```

## 6. Verifikasi kualitas

```
$ flutter analyze
No issues found!

$ flutter test
00:01 +18: All tests passed!
```

Test pagination baru (`test/post_providers_test.dart`): cache langsung tampil,
`loadMore` menambah halaman, `hasMore` berhenti di halaman terakhir, `refresh`
mengganti daftar, dan offline tanpa cache melempar `OfflineException`.

## 7. Memory profiling

Langkah: buka daftar → Heap Snapshot → navigasi detail → kembali 5× →
snapshot lagi → bandingkan.

Perbaikan yang diterapkan:

- `ScrollController` di `PaginatedPostList` di-`dispose()` beserta listener
  (`removeListener` sebelum `dispose`) → tidak ada controller tertinggal.
- Tidak ada `StreamSubscription` manual; revalidasi background lewat Riverpod
  sehingga otomatis berhenti saat provider di-dispose.
- `memCacheWidth/Height` membatasi bitmap di `imageCache` (bukan full-res).

Temuan: tidak ada kebocoran objek yang menumpuk setelah 5× navigasi
bolak-balik; jumlah `NoteTile`/`ListTile` aktif kembali ke jumlah viewport.
